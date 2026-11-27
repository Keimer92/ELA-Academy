import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ela_academy/database/database.dart';
import 'package:ela_academy/ui/components/receipt_template.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadFont(String family, String path) async {
  final data = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(data.buffer)));
  await loader.load();
}

void main() {
  testWidgets('render receipt on dark theme', (tester) async {
    await _loadFont('Roboto', 'C:/Windows/Fonts/segoeui.ttf');

    tester.view.physicalSize = const Size(760, 620);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    final payment = PaymentWithStudent(
      id: 12,
      studentId: 3,
      amount: 460,
      paymentDate: '2026-11-26',
      month: 'Noviembre',
      year: 2026,
      studentName: 'María Fernanda López Gutiérrez',
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: const Color(0xFF202020),
        body: Center(
          child: RepaintBoundary(
            key: key,
            child: ReceiptTemplate(
              payment: payment,
              schoolName: 'ELA Academy',
              receivedBy: 'Alder Sandoval',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('C:/Users/Admin/AppData/Local/Temp/ela_widget_receipt.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
