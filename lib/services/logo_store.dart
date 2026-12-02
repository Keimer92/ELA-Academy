import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../database/database.dart';

/// Logo de la academia guardado desde Configuración (`settings['logo']`).
///
/// Es un data URI base64 que se sincroniza como el resto de `settings`. El
/// sidebar y cualquier marca de la app lo leen de aquí para que un cambio en
/// Configuración se refleje al instante.
class LogoStore {
  static final ValueNotifier<String?> value = ValueNotifier<String?>(null);
  static Timer? _debounce;
  static bool _bound = false;

  static Future<void> load() async {
    if (!_bound) {
      _bound = true;
      dataChangeCallbacks.add(() {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 500), load);
      });
    }
    final raw = await getSetting('logo');
    final v = raw?.trim() ?? '';
    value.value = v.isEmpty ? null : v;
  }

  static Future<void> set(String? dataUrl) async {
    final v = dataUrl?.trim() ?? '';
    await setSetting('logo', v);
    value.value = v.isEmpty ? null : v;
  }

  /// Bytes del data URI, o `null` si está vacío o mal formado.
  static Uint8List? bytesOf(String? dataUrl) {
    final v = dataUrl?.trim() ?? '';
    final comma = v.indexOf(',');
    if (comma == -1) return null;
    try {
      return base64Decode(v.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }
}
