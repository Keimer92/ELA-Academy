import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../database/database.dart';
import '../../utils/date_format.dart';
import '../design/app_icons.dart';


const _navy = Color(0xFF1B2F7A);
const _navyTint = Color(0xFFE9EDF7);
const _noticeRed = Color(0xFFE60000);

/// Tipografía del nombre de la academia en el recibo: serif elegante
/// empaquetada en `assets/fonts` para que se vea igual en Windows, Linux y
/// Android (Papyrus no existe en todas las plataformas).
const _schoolFont = TextStyle(
  fontFamily: 'PlayfairDisplay',
  fontFamilyFallback: ['Georgia', 'serif'],
  fontWeight: FontWeight.w900,
  color: Colors.black,
  height: 1.05,
);

String _moneyShort(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

(String, String, String) _dateParts(String iso) {
  final p = iso.split('-');
  if (p.length < 3) return ('', '', '');
  final month = int.tryParse(p[1]);
  return (
    int.tryParse(p[2])?.toString() ?? p[2],
    (month != null && month >= 1 && month <= 12) ? kShortMonths[month - 1] : p[1],
    p[0],
  );
}

List<String> _schoolParts(String name) {
  if (name.contains('/')) {
    return name.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  return [name];
}

class ReceiptTemplate extends StatelessWidget {
  final PaymentWithStudent payment;
  final String schoolName;
  final String receivedBy;
  final double? fineAmount;

  /// Logo personalizado (data URI) para los recibos. Si está vacío se usa el
  /// escudo por defecto (`assets/receipt/ela_emblem.png`).
  final String? logoDataUrl;

  const ReceiptTemplate({
    super.key,
    required this.payment,
    this.schoolName = 'ELA Academy',
    this.receivedBy = '',
    this.fineAmount,
    this.logoDataUrl,
  });

  double get _total => payment.amount - payment.discount + payment.fine;

  String get _concept {
    final month = (payment.month ?? '').trim();
    final year = payment.year?.toString() ?? '';
    final label = 'Mensualidad $month $year'.trim();
    return label == 'Mensualidad' ? 'Pago de mensualidad' : label;
  }

  @override
  Widget build(BuildContext context) {
    final parts = _schoolParts(schoolName);
    final date = _dateParts(payment.paymentDate);
    return _ReceiptCard(
      schoolName: parts.isNotEmpty ? parts.first : 'English Learning Academy',
      city: parts.length > 1 ? parts[1] : '',
      day: date.$1,
      month: date.$2,
      year: date.$3,
      student: payment.studentName,
      amount: _total,
      concept: _concept,
      receivedBy: receivedBy,
      deliveredBy: payment.studentName,
      fineAmount: fineAmount,
      logoDataUrl: logoDataUrl,
    );
  }

  // ─── POS Thermal Print (80mm) ─────────────────────────

  static const int _lineWidth = 42;

  static List<String> _wrap(String text, int width) {
    final words = text.split(' ');
    final out = <String>[];
    var cur = '';
    for (final w in words) {
      if (cur.isEmpty) {
        cur = w;
      } else if (cur.length + 1 + w.length <= width) {
        cur = '$cur $w';
      } else {
        out.add(cur);
        cur = w;
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  static Future<bool> printReceipt({
    required PaymentWithStudent payment,
    String schoolName = 'ELA Academy',
    String receivedBy = '',
    double? fineAmount,
  }) async {
    final receipt = _buildTextReceipt(
      payment: payment,
      schoolName: schoolName,
      receivedBy: receivedBy,
      fineAmount: fineAmount,
    );
    return await _printText(receipt);
  }

  static String _buildTextReceipt({
    required PaymentWithStudent payment,
    String schoolName = 'ELA Academy',
    String receivedBy = '',
    double? fineAmount,
  }) {
    final buf = StringBuffer();
    final line = ''.padLeft(_lineWidth, '-');

    String center(String text) {
      final t = text.trim();
      if (t.length >= _lineWidth) return t;
      final left = (_lineWidth - t.length) ~/ 2;
      return ' ' * left + t;
    }

    void addLine(String label, String value) {
      final padded = label.padRight(18);
      final content = '$padded$value';
      buf.writeln(content.length > _lineWidth
          ? content.substring(0, _lineWidth)
          : content);
    }

    // ── Header ──
    buf.writeln(line);
    buf.writeln('');
    final parts = schoolName.contains('/')
        ? schoolName.split('/').map((s) => s.trim()).toList()
        : [schoolName];
    for (final p in parts) {
      buf.writeln(center(p));
    }
    buf.writeln(center('RECIBO DE PAGO'));
    buf.writeln('');
    buf.writeln(line);
    buf.writeln('');

    // ── Body ──
    final total = payment.amount - payment.discount + payment.fine;

    addLine('Recibo #:', payment.id.toString().padLeft(5, '0'));
    addLine('Estudiante:', payment.studentName);
    addLine('Fecha:', payment.paymentDate.isEmpty ? '---' : formatDate(payment.paymentDate));
    addLine('Concepto:', 'Pago ${payment.month ?? ''} ${payment.year ?? ''}');

    if (payment.discount > 0) {
      addLine('Descuento:', '-C\$${payment.discount.toStringAsFixed(2)}');
    }
    if (payment.fine > 0) {
      addLine('Multa:', '+C\$${payment.fine.toStringAsFixed(2)}');
    }

    buf.writeln('');
    buf.writeln(line);
    buf.writeln('');

    addLine('TOTAL:', 'C\$${total.toStringAsFixed(2)}');

    buf.writeln('');
    buf.writeln(line);
    buf.writeln('');

    // ── Footer ──
    addLine('Recibi Conforme:', receivedBy);
    buf.writeln('');
    if (fineAmount != null && fineAmount > 0) {
      final fineTxt =
          'Aviso: multa de C\$${fineAmount.toStringAsFixed(2)} por cada Sabado de retraso.';
      for (final chunk in _wrap(fineTxt, _lineWidth)) {
        buf.writeln(chunk);
      }
      buf.writeln('');
    }
    buf.writeln(center('!Gracias por su pago!'));
    buf.writeln('');

    buf.writeln(line);
    buf.writeln('');
    buf.writeln('');
    buf.writeln('');

    return buf.toString();
  }

  static Future<bool> _printText(String text) async {
    final printerName = await getSetting('pos_printer_name');
    debugPrint('[POS_PRINT] printerName from settings: "$printerName"');

    final tempFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}receipt_${DateTime.now().millisecondsSinceEpoch}.txt',
    );
    debugPrint('[POS_PRINT] tempFile: ${tempFile.path}');
    debugPrint('[POS_PRINT] text length: ${text.length} chars');
    await tempFile.writeAsString(text, encoding: utf8);
    debugPrint('[POS_PRINT] file written, exists: ${await tempFile.exists()}');

    bool printed = false;

    try {
      if (!Platform.isWindows) {
        // Linux/macOS: cola de impresión de CUPS.
        try {
          final args = <String>[
            if (printerName != null && printerName.trim().isNotEmpty) ...[
              '-d', printerName.trim(),
            ],
            tempFile.path,
          ];
          final result = await Process.run('lp', args);
          debugPrint('[POS_PRINT] lp exitCode: ${result.exitCode}');
          debugPrint('[POS_PRINT] lp stderr: ${result.stderr}');
          printed = result.exitCode == 0;
        } catch (e) {
          debugPrint('[POS_PRINT] lp failed: $e');
        }
      } else if (printerName != null && printerName.trim().isNotEmpty) {
        try {
          final printerPath = '\\\\localhost\\${printerName.trim()}';
          debugPrint('[POS_PRINT] trying direct write to: $printerPath');
          await File(printerPath).writeAsString(text, encoding: utf8);
          debugPrint('[POS_PRINT] direct write OK');
          printed = true;
        } catch (e) {
          debugPrint('[POS_PRINT] direct write failed: $e');
        }

        if (!printed) {
          try {
            debugPrint('[POS_PRINT] trying powershell Out-Printer');
            final psResult = await Process.run('powershell', [
              '-NoProfile',
              '-Command',
              'Get-Content -Encoding UTF8 "${tempFile.path}" | Out-Printer -Name "${printerName.trim()}"',
            ]);
            debugPrint('[POS_PRINT] powershell exitCode: ${psResult.exitCode}');
            debugPrint('[POS_PRINT] powershell stderr: ${psResult.stderr}');
            if (psResult.exitCode == 0) printed = true;
          } catch (e) {
            debugPrint('[POS_PRINT] powershell failed: $e');
          }
        }

        if (!printed) {
          try {
            debugPrint('[POS_PRINT] trying cmd print');
            final cmdResult = await Process.run('cmd', [
              '/c',
              'print',
              '/D:"${printerName.trim()}"',
              tempFile.path,
            ]);
            debugPrint('[POS_PRINT] cmd print exitCode: ${cmdResult.exitCode}');
            debugPrint('[POS_PRINT] cmd print stderr: ${cmdResult.stderr}');
            if (cmdResult.exitCode == 0) printed = true;
          } catch (e) {
            debugPrint('[POS_PRINT] cmd print failed: $e');
          }
        }
      } else {
        try {
          debugPrint('[POS_PRINT] trying powershell default printer');
          final psResult = await Process.run('powershell', [
            '-NoProfile',
            '-Command',
            'Get-Content -Encoding UTF8 "${tempFile.path}" | Out-Printer',
          ]);
          if (psResult.exitCode == 0) printed = true;
        } catch (e) {
          debugPrint('[POS_PRINT] powershell default failed: $e');
        }
      }

      debugPrint('[POS_PRINT] printed: $printed');
    } finally {
      try {
        await tempFile.delete();
        debugPrint('[POS_PRINT] temp file deleted');
      } catch (e) {
        debugPrint('[POS_PRINT] error deleting temp file: $e');
      }
    }

    return printed;
  }
}

// ─── Multi-month receipt widget ────────────────────────

class ReceiptTemplateMulti extends StatelessWidget {
  final List<PaymentWithStudent> payments;
  final String schoolName;
  final String receivedBy;
  final double? fineAmount;
  final String? logoDataUrl;

  const ReceiptTemplateMulti({
    super.key,
    required this.payments,
    this.schoolName = 'ELA Academy',
    this.receivedBy = '',
    this.fineAmount,
    this.logoDataUrl,
  });

  double get totalNet => payments.fold(0.0, (s, p) => s + p.amount - p.discount + p.fine);

  String get _concept {
    final months = payments
        .map((p) => (p.month ?? '').trim())
        .where((m) => m.isNotEmpty)
        .toList();
    final years = payments
        .map((p) => p.year?.toString() ?? '')
        .where((y) => y.isNotEmpty)
        .toSet();
    final base = months.isEmpty ? 'Pago de mensualidad' : 'Mensualidad ${months.join(', ')}';
    return years.length == 1 ? '$base ${years.first}' : base;
  }

  @override
  Widget build(BuildContext context) {
    final parts = _schoolParts(schoolName);
    final first = payments.first;
    final date = _dateParts(first.paymentDate);
    return _ReceiptCard(
      schoolName: parts.isNotEmpty ? parts.first : 'English Learning Academy',
      city: parts.length > 1 ? parts[1] : '',
      day: date.$1,
      month: date.$2,
      year: date.$3,
      student: first.studentName,
      amount: totalNet,
      concept: _concept,
      receivedBy: receivedBy,
      deliveredBy: first.studentName,
      fineAmount: fineAmount,
      logoDataUrl: logoDataUrl,
    );
  }
}

// ─── Tarjeta de recibo (diseño ELA) ────────────────────

class _ReceiptCard extends StatelessWidget {
  static const double cardWidth = 700;

  final String schoolName;
  final String city;
  final String day;
  final String month;
  final String year;
  final String student;
  final double amount;
  final String concept;
  final String receivedBy;
  final String deliveredBy;
  final double? fineAmount;
  final String? logoDataUrl;

  const _ReceiptCard({
    required this.schoolName,
    required this.city,
    required this.day,
    required this.month,
    required this.year,
    required this.student,
    required this.amount,
    required this.concept,
    required this.receivedBy,
    required this.deliveredBy,
    this.fineAmount,
    this.logoDataUrl,
  });

  @override
  Widget build(BuildContext context) {
    // DefaultTextStyle explícito: el recibo también se renderiza en un
    // OverlayEntry aislado (para el PNG de WhatsApp), donde el estilo de
    // respaldo de Flutter pinta subrayado amarillo doble en los textos.
    return DefaultTextStyle(
      style: const TextStyle(
        color: Colors.black,
        decoration: TextDecoration.none,
      ),
      child: SizedBox(
        width: cardWidth,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Colors.black, width: 3),
            borderRadius: BorderRadius.circular(18),
          ),
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 14),
              _buildField('Recibí de:', student),
              const SizedBox(height: 14),
              _buildAmountField(),
              const SizedBox(height: 14),
              _buildField('Por concepto de:', concept),
              const SizedBox(height: 32),
              _buildSignatures(),
              const SizedBox(height: 18),
              _buildNotice(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 210,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RECIBO',
                style: TextStyle(
                  fontSize: 50,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: -2,
                  height: 1,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 8),
              _buildDateBox(),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              children: [
                Text(schoolName,
                    textAlign: TextAlign.center,
                    style: _schoolFont.copyWith(fontSize: 34)),
                if (city.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(city,
                        textAlign: TextAlign.center,
                        style: _schoolFont.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        )),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(width: 108, child: _buildLogo()),
      ],
    );
  }

  Widget _buildDateBox() {
    Widget cell(String label, String value, {bool last = false}) {
      return Expanded(
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              right: last
                  ? BorderSide.none
                  : const BorderSide(color: _navy, width: 0.8),
            ),
          ),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: const BoxDecoration(
                  color: _navyTint,
                  border: Border(bottom: BorderSide(color: _navy, width: 0.8)),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 0.5,
                    color: _navy,
                  ),
                ),
              ),
              SizedBox(
                height: 30,
                child: Center(
                  child: Text(value,
                      style: const TextStyle(fontSize: 15, color: Colors.black87)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: _navy, width: 0.9),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          cell('DÍA', day),
          cell('MES', month),
          cell('AÑO', year, last: true),
        ],
      ),
    );
  }

  Widget _buildLogo() {
    Uint8List? custom;
    final raw = logoDataUrl?.trim() ?? '';
    if (raw.isNotEmpty) {
      final comma = raw.indexOf(',');
      if (comma != -1) {
        try {
          custom = base64Decode(raw.substring(comma + 1));
        } catch (_) {
          custom = null;
        }
      }
    }
    final fallback = Image.asset(
      'assets/receipt/ela_emblem.png',
      width: 108,
      height: 108,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const AppIcon(Icons.school, size: 64, color: _navy),
    );
    if (custom == null) return fallback;
    return Image.memory(
      custom,
      width: 108,
      height: 108,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _buildField(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 25,
                fontStyle: FontStyle.italic,
                height: 1,
                color: Colors.black87)),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.only(left: 6, right: 6, bottom: 3),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black87, width: 1.8)),
            ),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: Colors.black87),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAmountField() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Text('La suma de:',
            style: TextStyle(
                fontSize: 25,
                fontStyle: FontStyle.italic,
                height: 1,
                color: Colors.black87)),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.only(left: 6, right: 6, bottom: 3),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black87, width: 1.8)),
            ),
            child: Text(
              'C\$ ${_moneyShort(amount)} córdobas.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  color: Colors.black87),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSignatures() {
    Widget signature(String who, String role) {
      return Expanded(
        child: Column(
          children: [
            Text(
              who,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.black,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Container(height: 2, color: Colors.black87),
            const SizedBox(height: 6),
            Text(role,
                style: const TextStyle(
                    fontSize: 25, fontWeight: FontWeight.w800, color: Colors.black)),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Row(
        children: [
          signature(receivedBy, 'Recibí conforme'),
          const SizedBox(width: 70),
          signature(deliveredBy, 'Entregué conforme'),
        ],
      ),
    );
  }

  Widget _buildNotice() {
    final fine = fineAmount;
    final fineText = (fine != null && fine > 0)
        ? 'una multa de C\$${_moneyShort(fine)} córdobas'
        : 'una multa';
    return Text(
      '“AVISO: Estimado Padre de familia, el primer Sábado de cada mes deberá '
      'cancelar la mensualidad de su hijo/a, se les extenderá un plazo de 2 '
      'Sábados más para que realicen su cancelación, si no cumple, se le '
      'aplicará $fineText por cada Sábado de retraso.”',
      textAlign: TextAlign.justify,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: _noticeRed,
        height: 1.38,
      ),
    );
  }
}

// ─── ReceiptRenderer: widget → PNG ────────────────────

class ReceiptRenderer {
  ReceiptRenderer._();

  static OverlayState? _overlay;

  static void init(OverlayState overlay) {
    _overlay = overlay;
  }

  static Future<Uint8List> renderToPng({
    required List<PaymentWithStudent> payments,
    String schoolName = 'ELA Academy',
    String receivedBy = '',
    double? fineAmount,
  }) async {
    if (_overlay == null) throw Exception('ReceiptRenderer no inicializado');
    final overlay = _overlay!;
    final overlayContext = overlay.context;
    final key = GlobalKey();
    final completer = Completer<Uint8List>();

    try {
      await precacheImage(
        const AssetImage('assets/receipt/ela_emblem.png'),
        overlayContext,
      );
    } catch (_) {}

    String? receiptLogo;
    try {
      receiptLogo = await getSetting('receipt_logo');
    } catch (_) {}

    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -5000,
        top: -5000,
        child: SizedBox(
          width: _ReceiptCard.cardWidth,
          child: RepaintBoundary(
            key: key,
            child: ReceiptTemplateMulti(
              payments: payments,
              schoolName: schoolName,
              receivedBy: receivedBy,
              fineAmount: fineAmount,
              logoDataUrl: receiptLogo,
            ),
          ),
        ),
      ),
    );

    _overlay!.insert(entry);

    await Future.delayed(const Duration(milliseconds: 150));

    try {
      final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('No se pudo renderizar el recibo');
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('No se pudieron codificar los bytes PNG');
      completer.complete(byteData.buffer.asUint8List());
    } catch (e) {
      completer.completeError(e);
    } finally {
      entry.remove();
    }

    return completer.future;
  }
}
