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

  String _formatDate(String iso) {
    if (iso.isEmpty) return '—';
    final parts = iso.split('-');
    if (parts.length < 3) return iso;
    final y = parts[0], m = parts[1], d = parts[2];
    final monthIdx = int.tryParse(m);
    final monthName = (monthIdx != null && monthIdx >= 1 && monthIdx <= 12)
        ? _months[monthIdx - 1]
        : m;
    return '$d/$monthName/$y';
  }

  List<String> _schoolNameParts(String name) {
    if (name.contains('/')) {
      return name.split('/').map((s) => s.trim()).toList();
    }
    return [name];
  }

  double get _total => payment.amount - payment.discount + payment.fine;
  bool get _hasDiscount => payment.discount > 0;
  bool get _hasFine => payment.fine > 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 460,
      padding: const EdgeInsets.all(36),
      color: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          const SizedBox(height: 16),
          _DashedLine(color: Colors.grey.shade300),
          const SizedBox(height: 16),
          _buildBody(),
          const SizedBox(height: 16),
          _DashedLine(color: Colors.grey.shade300),
          const SizedBox(height: 16),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final parts = _schoolNameParts(schoolName);
    return Column(
      children: [
        if (logoBase64 != null && logoBase64!.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.memory(
              base64Decode(logoBase64!.contains('base64,')
                  ? logoBase64!.split('base64,').last
                  : logoBase64!),
              width: 120,
              height: 80,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => const SizedBox(
                width: 120,
                height: 80,
                child: Center(child: Text('\u{1F393}', style: TextStyle(fontSize: 48))),
              ),
            ),
          )
        else
          const Text('\u{1F393}', style: TextStyle(fontSize: 48)),
        const SizedBox(height: 8),
        Text(
          parts.isNotEmpty ? parts[0] : 'ELA Academy',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1e293b),
          ),
        ),
        if (parts.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(parts[1],
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748b))),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Recibo de Pago',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748b))),
        ),
      ],
    );
  }

  Widget _buildBody() {
    return Column(
      children: [
        _row('Recibo #', payment.id.toString().padLeft(5, '0')),
        const SizedBox(height: 4),
        _row('Estudiante', payment.studentName),
        const SizedBox(height: 4),
        _row('Fecha', _formatDate(payment.paymentDate)),
        const SizedBox(height: 4),
        _row('Concepto', 'Pago ${payment.month ?? ''} ${payment.year ?? ''}'),
        if (_hasDiscount) ...[
          const SizedBox(height: 4),
          _row('Descuento', '-C\$${payment.discount.toStringAsFixed(2)}'),
        ],
        if (_hasFine) ...[
          const SizedBox(height: 4),
          _row('Multa', '+C\$${payment.fine.toStringAsFixed(2)}',
              valueColor: const Color(0xFFdc2626)),
        ],
        const SizedBox(height: 8),
        _DashedLine(color: Colors.grey.shade300),
        const SizedBox(height: 8),
        _row('Total', 'C\$${_total.toStringAsFixed(2)}',
            labelStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1e293b)),
            valueStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Color(0xFF059669))),
      ],
    );
  }

  Widget _buildFooter() {
    return Column(
      children: [
        _row('Recib\u00ED Conforme', receivedBy,
            labelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748b)),
            valueStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1e293b))),
        const SizedBox(height: 8),
        const Text('\u00A1Gracias por su pago!',
            style: TextStyle(fontSize: 12, color: Color(0xFF94a3b8))),
      ],
    );
  }

  Widget _row(String label, String value,
      {Color? valueColor, TextStyle? labelStyle, TextStyle? valueStyle}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: labelStyle ??
                const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748b))),
        Text(value,
            style: (valueStyle ??
                    const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1e293b)))
                .copyWith(color: valueColor ?? (valueStyle?.color ?? const Color(0xFF1e293b)))),
      ],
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

// ─── Dashed line helpers ────────────────────────────────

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

  double get totalAmount => payments.fold(0.0, (s, p) => s + p.amount);
  double get totalDiscount => payments.fold(0.0, (s, p) => s + p.discount);
  double get totalFine => payments.fold(0.0, (s, p) => s + p.fine);
  double get totalNet => totalAmount - totalDiscount + totalFine;

  String _formatDate(String iso) {
    if (iso.isEmpty) return '---';
    final parts = iso.split('-');
    if (parts.length < 3) return iso;
    final y = parts[0], m = parts[1], d = parts[2];
    final monthIdx = int.tryParse(m);
    final monthName = (monthIdx != null && monthIdx >= 1 && monthIdx <= 12)
        ? _months[monthIdx - 1]
        : m;
    return '$d/$monthName/$y';
  }

  List<String> _schoolNameParts(String name) {
    if (name.contains('/')) {
      return name.split('/').map((s) => s.trim()).toList();
    }
    return [name];
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 460,
      padding: const EdgeInsets.all(36),
      color: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          const SizedBox(height: 16),
          _DashedLine(color: Colors.grey.shade300),
          const SizedBox(height: 16),
          _buildBody(),
          const SizedBox(height: 16),
          _DashedLine(color: Colors.grey.shade300),
          const SizedBox(height: 16),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final parts = _schoolNameParts(schoolName);
    return Column(
      children: [
        if (logoBase64 != null && logoBase64!.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.memory(
              base64Decode(logoBase64!.contains('base64,')
                  ? logoBase64!.split('base64,').last
                  : logoBase64!),
              width: 120, height: 80, fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox(
                width: 120, height: 80,
                child: Center(child: Text('\u{1F393}', style: TextStyle(fontSize: 48))),
              ),
            ),
          )
        else
          const Text('\u{1F393}', style: TextStyle(fontSize: 48)),
        const SizedBox(height: 8),
        Text(
          parts.isNotEmpty ? parts[0] : 'ELA Academy',
          style: const TextStyle(
            fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1e293b),
          ),
        ),
        if (parts.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(parts[1],
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748b))),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Recibo de Pago',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748b))),
        ),
      ],
    );
  }

  Widget _buildBody() {
    final firstPayment = payments.first;
    return Column(
      children: [
        _row('Recibo #', firstPayment.id.toString().padLeft(5, '0')),
        const SizedBox(height: 4),
        _row('Estudiante', firstPayment.studentName),
        const SizedBox(height: 4),
        _row('Fecha', _formatDate(firstPayment.paymentDate)),
        const SizedBox(height: 8),
        _DashedLine(color: Colors.grey.shade200),
        const SizedBox(height: 8),
        const Text('Meses cancelados:',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF64748b))),
        const SizedBox(height: 4),
        ...payments.map((p) => Padding(
          padding: const EdgeInsets.only(left: 8, top: 2),
          child: _row(
            '${p.month ?? ''} ${p.year ?? ''}',
            'C\$${p.amount.toStringAsFixed(2)}',
            labelStyle: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
          ),
        )),
        if (totalDiscount > 0) ...[
          const SizedBox(height: 4),
          _row('Descuento total', '-C\$${totalDiscount.toStringAsFixed(2)}',
              valueColor: const Color(0xFF059669)),
        ],
        if (totalFine > 0) ...[
          const SizedBox(height: 4),
          _row('Multa total', '+C\$${totalFine.toStringAsFixed(2)}',
              valueColor: const Color(0xFFdc2626)),
        ],
        const SizedBox(height: 8),
        _DashedLine(color: Colors.grey.shade300),
        const SizedBox(height: 8),
        _row('Total', 'C\$${totalNet.toStringAsFixed(2)}',
            labelStyle: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1e293b)),
            valueStyle: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF059669))),
      ],
    );
  }

  Widget _buildFooter() {
    return Column(
      children: [
        _row('Recib\u00ED Conforme', receivedBy,
            labelStyle: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF64748b)),
            valueStyle: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1e293b))),
        const SizedBox(height: 8),
        const Text('\u00A1Gracias por su pago!',
            style: TextStyle(fontSize: 12, color: Color(0xFF94a3b8))),
      ],
    );
  }

  Widget _row(String label, String value,
      {Color? valueColor, TextStyle? labelStyle, TextStyle? valueStyle}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: labelStyle ??
                const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF64748b))),
        Text(value,
            style: (valueStyle ??
                    const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1e293b)))
                .copyWith(color: valueColor ?? (valueStyle?.color ?? const Color(0xFF1e293b)))),
      ],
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
          width: 460,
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

// ─── Dashed line helpers ────────────────────────────────

class _DashedLine extends StatelessWidget {
  final Color color;
  const _DashedLine({required this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(double.infinity, 1),
      painter: _DashedLinePainter(color: color),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  final Color color;
  _DashedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dashWidth = 6.0;
    const dashGap = 4.0;
    double startX = 0;
    while (startX < size.width) {
      final endX = (startX + dashWidth).clamp(0.0, size.width);
      canvas.drawLine(
          Offset(startX, 0), Offset(endX, 0), paint);
      startX += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
