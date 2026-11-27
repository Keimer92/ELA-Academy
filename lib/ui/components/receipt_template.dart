import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../database/database.dart';

const _months = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

const _navy = Color(0xFF1B2F7A);
const _navyTint = Color(0xFFE9EDF7);
const _noticeRed = Color(0xFFE60000);

const _schoolFont = TextStyle(
  fontFamily: 'Papyrus',
  fontFamilyFallback: ['Segoe Script', 'Bradley Hand', 'Georgia'],
  color: Colors.black87,
  height: 1.05,
);

String _moneyShort(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

(String, String, String) _dateParts(String iso) {
  final p = iso.split('-');
  if (p.length < 3) return ('', '', '');
  return (p[2], p[1], p[0]);
}

List<String> _schoolParts(String name) {
  if (name.contains('/')) {
    return name.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  return [name];
}

class ReceiptTemplate extends StatelessWidget {
  final PaymentWithStudent payment;
  final String? logoBase64;
  final String schoolName;
  final String receivedBy;

  const ReceiptTemplate({
    super.key,
    required this.payment,
    this.logoBase64,
    this.schoolName = 'ELA Academy',
    this.receivedBy = 'Alder Sandoval',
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
      logoBase64: logoBase64,
    );
  }

  // ─── POS Thermal Print (80mm) ─────────────────────────

  static const int _lineWidth = 42;

  static Future<bool> printReceipt({
    required PaymentWithStudent payment,
    String? logoBase64,
    String schoolName = 'ELA Academy',
    String receivedBy = 'Alder Sandoval',
  }) async {
    final receipt = _buildTextReceipt(
      payment: payment,
      logoBase64: logoBase64,
      schoolName: schoolName,
      receivedBy: receivedBy,
    );
    return await _printText(receipt);
  }

  static String _buildTextReceipt({
    required PaymentWithStudent payment,
    String? logoBase64,
    String schoolName = 'ELA Academy',
    String receivedBy = 'Alder Sandoval',
  }) {
    final buf = StringBuffer();
    final line = ''.padLeft(_lineWidth, '-');

    String formatDate(String iso) {
      if (iso.isEmpty) return '---';
      final p = iso.split('-');
      if (p.length < 3) return iso;
      final y = p[0], m = p[1], d = p[2];
      final mi = int.tryParse(m);
      final mn = (mi != null && mi >= 1 && mi <= 12) ? _months[mi - 1] : m;
      return '$d/$mn/$y';
    }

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
    addLine('Fecha:', formatDate(payment.paymentDate));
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
      '${Directory.systemTemp.path}\\receipt_${DateTime.now().millisecondsSinceEpoch}.txt',
    );
    debugPrint('[POS_PRINT] tempFile: ${tempFile.path}');
    debugPrint('[POS_PRINT] text length: ${text.length} chars');
    await tempFile.writeAsString(text, encoding: utf8);
    debugPrint('[POS_PRINT] file written, exists: ${await tempFile.exists()}');

    bool printed = false;

    try {
      if (printerName != null && printerName.trim().isNotEmpty) {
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
  final String? logoBase64;
  final String schoolName;
  final String receivedBy;

  const ReceiptTemplateMulti({
    super.key,
    required this.payments,
    this.logoBase64,
    this.schoolName = 'ELA Academy',
    this.receivedBy = 'Alder Sandoval',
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
      logoBase64: logoBase64,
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
  final String? logoBase64;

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
    this.logoBase64,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: cardWidth,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.black, width: 3),
          borderRadius: BorderRadius.circular(18),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            const SizedBox(height: 12),
            _buildField('Recibí de:', student),
            const SizedBox(height: 12),
            _buildAmountField(),
            const SizedBox(height: 12),
            _buildField('Por concepto de:', concept),
            const SizedBox(height: 28),
            _buildSignatures(),
            const SizedBox(height: 16),
            _buildNotice(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 172,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RECIBO',
                style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: -1.6,
                  height: 1,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 6),
              _buildDateBox(),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              children: [
                Text(schoolName,
                    textAlign: TextAlign.center,
                    style: _schoolFont.copyWith(fontSize: 21)),
                if (city.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(city,
                        textAlign: TextAlign.center,
                        style: _schoolFont.copyWith(fontSize: 16)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(width: 70, child: _buildLogo()),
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
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 0.4,
                    color: _navy,
                  ),
                ),
              ),
              SizedBox(
                height: 22,
                child: Center(
                  child: Text(value,
                      style: const TextStyle(fontSize: 11, color: Colors.black87)),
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
    if (logoBase64 != null && logoBase64!.isNotEmpty) {
      final raw = logoBase64!.contains('base64,')
          ? logoBase64!.split('base64,').last
          : logoBase64!;
      try {
        return Image.memory(
          base64Decode(raw),
          width: 64,
          height: 64,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              const Icon(Icons.school, size: 40, color: _navy),
        );
      } catch (_) {
        return const Icon(Icons.school, size: 40, color: _navy);
      }
    }
    return const Icon(Icons.school, size: 44, color: _navy);
  }

  Widget _buildField(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 19, fontStyle: FontStyle.italic, height: 1)),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 2),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black87, width: 1.4)),
            ),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, height: 1.3),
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
            style: TextStyle(fontSize: 19, fontStyle: FontStyle.italic, height: 1)),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 2),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black87, width: 1.4)),
            ),
            child: Text(
              'C\$ ${_moneyShort(amount)} córdobas.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 19, fontWeight: FontWeight.w700, height: 1.3),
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
            Container(height: 1.4, color: Colors.black87),
            const SizedBox(height: 4),
            Text(
              who,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 8, fontStyle: FontStyle.italic, color: Colors.black54),
            ),
            const SizedBox(height: 1),
            Text(role,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: _navy)),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Row(
        children: [
          signature(receivedBy, 'Recibí conforme'),
          const SizedBox(width: 56),
          signature(deliveredBy, 'Entregué conforme'),
        ],
      ),
    );
  }

  Widget _buildNotice() {
    return const Text(
      '“AVISO: Estimado Padre de familia, el primer Sábado de cada mes deberá '
      'cancelar la mensualidad de su hijo/a, se les extenderá un plazo de 2 '
      'Sábados más para que realicen su cancelación, si no cumple, se le '
      'aplicará una multa de C\$50 córdobas por cada Sábado de retraso.”',
      textAlign: TextAlign.justify,
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: _noticeRed,
        height: 1.35,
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
    String? logoBase64,
    String schoolName = 'ELA Academy',
    String receivedBy = 'Alder Sandoval',
  }) async {
    if (_overlay == null) throw Exception('ReceiptRenderer no inicializado');
    final key = GlobalKey();
    final completer = Completer<Uint8List>();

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
              logoBase64: logoBase64,
              schoolName: schoolName,
              receivedBy: receivedBy,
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
