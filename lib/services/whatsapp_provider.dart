import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import '../ui/components/receipt_template.dart';
import '../utils/date_format.dart';
import 'whatsapp_service.dart';

final whatsAppServiceProvider = Provider<WhatsappService>((ref) {
  final service = WhatsappService();
  ref.onDispose(() => service.dispose());
  return service;
});

final whatsAppStateProvider =
    StateNotifierProvider<WhatsAppStateNotifier, WhatsappStatus>((ref) {
  final service = ref.watch(whatsAppServiceProvider);
  final notifier = WhatsAppStateNotifier(service);
  notifier.init().then((_) {
    if (service.supported) notifier.start();
  });
  return notifier;
});

class _QueueItem {
  final List<int> paymentIds;
  final String number;
  final String? text;
  final String? imagePath;
  final String? caption;
  final String? studentName;
  _QueueItem({
    required this.paymentIds,
    required this.number,
    this.text,
    this.imagePath,
    this.caption,
    this.studentName,
  });
}

class WhatsAppStateNotifier extends StateNotifier<WhatsappStatus> {
  final WhatsappService _service;
  StreamSubscription<WhatsappStatus>? _sub;
  final List<_QueueItem> _queue = [];
  Timer? _processTimer;
  final _receiptSentController = StreamController<String>.broadcast();

  /// Emite el nombre del estudiante cada vez que un recibo se envía con éxito,
  /// para que la UI muestre una notificación (toast).
  Stream<String> get receiptSentStream => _receiptSentController.stream;

  // Rate limit state
  int _burstCount = 0;
  DateTime? _burstStartedAt;
  int _warmupCount = 0;
  bool _dailyLimitLoaded = false;
  int _dailyCount = 0;
  bool _configLoaded = false;
  int _dailyLimit = 100;
  int _hourStart = 8;
  int _hourEnd = 20;
  bool _imageReceipts = true;

  // Plantillas de mensaje para variación
  static const _templates = [
    '\u{1F4CC} *{school}*\n\n\u{2705} *Pago registrado*\n\n'
        'Estudiante: {student}\nMonto: C\${amount}\n'
        'Descuento: C\${discount}\nRecargo: C\${fine}\n'
        'Total: C\${total}\nMes: {month}\nFecha: {date}\n\nGracias.',
    '\u{1F4B3} *{school}*\n\nSu pago ha sido registrado con \u00e9xito\n\n'
        'Alumno: {student}\nImporte: C\${amount}\n'
        'Dcto: C\${discount}\nRecargo: C\${fine}\n'
        'Total: C\${total}\nPeriodo: {month}\nFecha: {date}\n\n\u00a1Gracias!',
    '*{school}*\n\n\u2705 Recibo de pago\n'
        '{student}\nMonto: C\${amount} | Total: C\${total}\n'
        '{month} - {date}\n\nSaludos.',
  ];

  WhatsAppStateNotifier(this._service) : super(const WhatsappStatus());

  Future<void> init() async {
    await _service.init();
    if (!_service.supported) return;
    _sub = _service.statusStream.listen((s) {
      if (mounted) {
        final prev = state.status;
        state = s;
        if (prev != 'connected' && s.status == 'connected') {
          _onConnected();
        }
      }
    });
    state = _service.lastStatus;
  }

  Future<void> start() async {
    state = const WhatsappStatus(status: 'connecting', message: 'Iniciando...');
    await _service.start();
  }

  // ── Queue pública ──

  Future<void> sendMessage(String number, String text) async {
    _queue.add(_QueueItem(
      paymentIds: [],
      number: number,
      text: text,
    ));
    _ensureProcessing();
  }

  Future<void> sendImage(
    String number,
    String imagePath,
    String caption,
  ) async {
    _queue.add(_QueueItem(
      paymentIds: [],
      number: number,
      imagePath: imagePath,
      caption: caption,
    ));
    _ensureProcessing();
  }

  Future<void> sendPairingCode(String phoneNumber) async {
    await _service.sendPairingCode(phoneNumber);
  }

  Future<void> logout() async {
    _queue.clear();
    _processTimer?.cancel();
    _processTimer = null;
    await _service.logout();
  }

  /// Aviso tras registrar pagos: si el envío automático está activo y hay
  /// sesión conectada, encola los recibos pendientes sin esperar a reconectar.
  Future<void> notifyPaymentsCreated(List<int> paymentIds) async {
    if (!_service.supported) return;
    try {
      final auto = await getSetting('whatsapp_auto_send');
      if (auto == 'false') {
        if (paymentIds.isNotEmpty) {
          await markWhatsappSentBatch(paymentIds);
        }
        return;
      }
    } catch (_) {}
    if (state.status != 'connected') return;
    await _processPendingPayments();
    _ensureProcessing();
  }

  bool get supported => _service.supported;

  // ── Al conectar ──

  Future<void> _onConnected() async {
    await _loadConfig();
    // Warm-up: esperar 10s antes del primer envio
    await Future.delayed(const Duration(seconds: 10));
    await _processPendingPayments();
    _ensureProcessing();
  }

  Future<void> _loadConfig() async {
    if (_configLoaded) return;
    try {
      final limit = await getSetting('whatsapp_daily_limit');
      if (limit != null) _dailyLimit = int.tryParse(limit) ?? 100;
      final hStart = await getSetting('whatsapp_hour_start');
      if (hStart != null) _hourStart = int.tryParse(hStart) ?? 8;
      final hEnd = await getSetting('whatsapp_hour_end');
      if (hEnd != null) _hourEnd = int.tryParse(hEnd) ?? 20;
      final img = await getSetting('whatsapp_image_receipts');
      _imageReceipts = img != 'false';
      _configLoaded = true;
    } catch (_) {}
  }

  Future<void> _loadDailyCount() async {
    if (_dailyLimitLoaded) return;
    try {
      final v = await getSetting('whatsapp_daily_count');
      final date = await getSetting('whatsapp_daily_date');
      final today = DateTime.now().toIso8601String().split('T').first;
      if (date == today && v != null) {
        _dailyCount = int.tryParse(v) ?? 0;
      } else {
        _dailyCount = 0;
        await setSetting('whatsapp_daily_date', today);
        await setSetting('whatsapp_daily_count', '0');
      }
      _dailyLimitLoaded = true;
    } catch (_) {}
  }

  Future<void> _saveDailyCount() async {
    try {
      await setSetting('whatsapp_daily_count', _dailyCount.toString());
    } catch (_) {}
  }

  // ── Queue processing ──

  void _ensureProcessing() {
    if (_processTimer != null && _processTimer!.isActive) return;
    _processTimer?.cancel();
    _processTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _processNext();
    });
  }

  Future<void> _processNext() async {
    if (_queue.isEmpty) {
      _processTimer?.cancel();
      _processTimer = null;
      return;
    }
    if (state.status != 'connected') return;

    await _loadDailyCount();

    // Ventana horaria
    final now = DateTime.now();
    if (now.hour < _hourStart || now.hour >= _hourEnd) return;

    // Limite diario
    if (_dailyCount >= _dailyLimit) return;

    // Burst control: max 5, luego cooldown 30s
    if (_burstCount >= 5) {
      if (_burstStartedAt != null &&
          DateTime.now().difference(_burstStartedAt!).inSeconds < 30) {
        return;
      }
      _burstCount = 0;
      _burstStartedAt = null;
    }

    final item = _queue.removeAt(0);

    // Delay aleatorio: warm-up 8-15s, normal 3-8s
    final rng = Random();
    final delay = _warmupCount < 10
        ? Duration(milliseconds: 8000 + rng.nextInt(7000))
        : Duration(milliseconds: 3000 + rng.nextInt(5000));
    await Future.delayed(delay);

    try {
      if (item.imagePath != null) {
        await _service.sendImage(item.number, item.imagePath!, item.caption ?? '');
      } else {
        await _service.sendMessage(item.number, item.text!);
      }

      _burstCount++;
      if (_burstCount == 1) _burstStartedAt = DateTime.now();
      _dailyCount++;
      _warmupCount = (_warmupCount + 1).clamp(0, 100);
      await _saveDailyCount();

      if (item.paymentIds.isNotEmpty) {
        await markWhatsappSentBatch(item.paymentIds);
        final name = item.studentName?.trim() ?? '';
        if (!_receiptSentController.isClosed) {
          _receiptSentController.add(name.isEmpty ? 'el estudiante' : name);
        }
      }
    } catch (e) {
      debugPrint('[WA_QUEUE] Error enviando: $e');
      // Re-encolar al final con reintento limitado
      _queue.add(item);
    }
  }

  // ── Cargar pagos pendientes ──

  bool _loadingPending = false;

  Future<void> _processPendingPayments() async {
    if (_loadingPending) return;
    _loadingPending = true;
    try {
      final auto = await getSetting('whatsapp_auto_send');
      if (auto == 'false') return;
      final groups = await getPendingWhatsappPaymentsGrouped();
      if (groups.isEmpty) return;
      final schoolName = (await getSetting('school_name')) ?? 'ELA Academy';
      final receivedBy = (await getSetting('received_by')) ?? '';
      final fineAmount =
          double.tryParse(((await getSetting('fine_per_week')) ?? '').trim()) ?? 0;

      for (final group in groups) {
        final first = group.first;
        final phone = first.studentPhone;
        if (phone == null || phone.trim().isEmpty) continue;

        final ids = group.map((p) => p.id).toList();

        if (group.length >= 2) {
          // Varios meses: un solo recibo (imagen o un único texto). Nunca se
          // manda un mensaje por mes para no saturar WhatsApp.
          var sent = false;
          if (_imageReceipts) {
            try {
              final pngBytes = await ReceiptRenderer.renderToPng(
                payments: group,
                schoolName: schoolName,
                receivedBy: receivedBy,
                fineAmount: fineAmount,
              );
              final tempDir = Directory.systemTemp;
              final tempFile = File(
                '${tempDir.path}${Platform.pathSeparator}receipt_wa_${DateTime.now().millisecondsSinceEpoch}.png',
              );
              await tempFile.writeAsBytes(pngBytes);
              _queue.add(_QueueItem(
                paymentIds: ids,
                number: phone,
                imagePath: tempFile.path,
                caption: 'Recibo de pago - $schoolName',
                studentName: first.studentName,
              ));
              sent = true;
            } catch (e) {
              debugPrint('[WA_IMAGE] Error generando imagen: $e');
            }
          }
          if (!sent) {
            _queue.add(_QueueItem(
              paymentIds: ids,
              number: phone,
              text: _buildMultiText(group, schoolName),
              studentName: first.studentName,
            ));
          }
        } else {
          // Un solo mes: texto
          for (final p in group) {
            _queue.add(_QueueItem(
              paymentIds: [p.id],
              number: phone,
              text: _buildText(p, schoolName, _warmupCount),
              studentName: p.studentName,
            ));
          }
        }
      }
    } catch (_) {
    } finally {
      _loadingPending = false;
    }
  }

  /// Un solo mensaje para el pago de varios meses.
  String _buildMultiText(List<PaymentWithStudent> group, String schoolName) {
    final first = group.first;
    final months = group
        .map((p) => '${p.month ?? ''} ${p.year ?? ''}'.trim())
        .where((m) => m.isNotEmpty)
        .join(', ');
    final amount = group.fold<double>(0, (s, p) => s + p.amount);
    final discount = group.fold<double>(0, (s, p) => s + p.discount);
    final fine = group.fold<double>(0, (s, p) => s + p.fine);
    final total = amount - discount + fine;

    final buffer = StringBuffer()
      ..writeln('📌 *$schoolName*')
      ..writeln()
      ..writeln('✅ *Pago registrado*')
      ..writeln()
      ..writeln('Estudiante: ${first.studentName}')
      ..writeln('Meses: $months')
      ..writeln('Monto: C\$${amount.toStringAsFixed(2)}');
    if (discount > 0) {
      buffer.writeln('Descuento: C\$${discount.toStringAsFixed(2)}');
    }
    if (fine > 0) {
      buffer.writeln('Recargo: C\$${fine.toStringAsFixed(2)}');
    }
    buffer
      ..writeln('Total: C\$${total.toStringAsFixed(2)}')
      ..writeln('Fecha: ${formatDate(first.paymentDate)}')
      ..writeln()
      ..write('Gracias.');
    return buffer.toString();
  }

  String _buildText(PaymentWithStudent p, String schoolName, int seed) {
    final total = p.amount - p.discount + p.fine;
    final template = _templates[seed % _templates.length];
    return template
        .replaceAll('{school}', schoolName)
        .replaceAll('{student}', p.studentName)
        .replaceAll('{amount}', p.amount.toStringAsFixed(2))
        .replaceAll('{discount}', p.discount.toStringAsFixed(2))
        .replaceAll('{fine}', p.fine.toStringAsFixed(2))
        .replaceAll('{total}', total.toStringAsFixed(2))
        .replaceAll('{month}', '${p.month ?? ''} ${p.year ?? ''}')
        .replaceAll('{date}', formatDate(p.paymentDate));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _processTimer?.cancel();
    _receiptSentController.close();
    super.dispose();
  }
}
