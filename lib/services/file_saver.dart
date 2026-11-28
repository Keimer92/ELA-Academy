import 'dart:io';

import 'package:flutter/services.dart';

class FileSaver {
  static const _channel = MethodChannel('ela_academy/files');

  static Future<String> savePdfToDownloads(String fileName, List<int> bytes) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('savePdfToDownloads solo está disponible en Android');
    }
    final path = await _channel.invokeMethod<String>('saveToDownloads', {
      'fileName': fileName,
      'bytes': Uint8List.fromList(bytes),
    });
    return path ?? fileName;
  }
}
