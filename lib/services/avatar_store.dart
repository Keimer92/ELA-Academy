import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../database/database.dart';

class AvatarStore {
  static const _prefix = 'avatar_';
  static const _dir = 'assets/avatars/';
  static const _formalDir = 'assets/avatars_formal/';

  /// Prefijo de las imágenes subidas desde el dispositivo. Se guardan como
  /// data URI base64 en `settings` para que viajen por la sincronización.
  static const _dataPrefix = 'data:image/';

  static final Map<String, String> _cache = {};
  static final Map<String, Uint8List> _decoded = {};
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static Timer? _debounce;
  static bool _bound = false;

  static String? of(String? username) {
    if (username == null || username.trim().isEmpty) return null;
    final v = _cache[username.trim().toLowerCase()];
    return (v == null || v.isEmpty) ? null : v;
  }

  /// Bytes decodificados de un avatar base64, memorizados para no decodificar
  /// en cada rebuild (y para que `MemoryImage` reutilice su caché).
  static Uint8List? bytesFor(String value) {
    if (!value.startsWith(_dataPrefix)) return null;
    final cached = _decoded[value];
    if (cached != null) return cached;
    final comma = value.indexOf(',');
    if (comma == -1) return null;
    try {
      final bytes = base64Decode(value.substring(comma + 1));
      _decoded[value] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> load() async {
    if (!_bound) {
      _bound = true;
      dataChangeCallbacks.add(() {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 800), load);
      });
    }
    final d = await getDb();
    final rows = d.select("SELECT key, value FROM settings WHERE key LIKE 'avatar%'");
    _cache.clear();
    _decoded.clear();
    for (final r in rows) {
      final k = (r['key'] as String?) ?? '';
      var v = (r['value'] as String?) ?? '';
      if (!k.startsWith(_prefix) || v.isEmpty) continue;
      // Los avatares formales se empaquetan como WebP; los valores guardados
      // antes con extensión .png se redirigen al archivo nuevo.
      if (v.startsWith(_formalDir) && v.toLowerCase().endsWith('.png')) {
        v = '${v.substring(0, v.length - 4)}.webp';
      }
      _cache[k.substring(_prefix.length)] = v;
    }
    revision.value++;
  }

  static Future<void> set(String username, String? asset) async {
    final k = username.trim().toLowerCase();
    if (k.isEmpty) return;
    await setSetting('$_prefix$k', asset ?? '');
    _cache[k] = asset ?? '';
    revision.value++;
  }

  static Future<List<String>> available() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final list = manifest
        .listAssets()
        .where((p) => p.startsWith(_dir) && p.toLowerCase().endsWith('.jpg'))
        .toList();
    list.sort();
    return list;
  }

  /// Avatares empaquetados agrupados por categoría:
  /// - `formal`: retratos ilustrados (DiceBear, licencia abierta).
  /// - `anime`: galería existente de `assets/avatars/`.
  static Future<Map<String, List<String>>> availableGrouped() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final formal = <String>[];
    final anime = <String>[];
    for (final p in manifest.listAssets()) {
      final lower = p.toLowerCase();
      final isImage = lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp');
      if (!isImage) continue;
      if (p.startsWith(_formalDir)) {
        formal.add(p);
      } else if (p.startsWith(_dir)) {
        anime.add(p);
      }
    }
    formal.sort();
    anime.sort();
    return {'formal': formal, 'anime': anime};
  }

  /// Abre el selector del sistema (PC o Android), comprime la imagen elegida y
  /// la devuelve como data URI base64. Así el avatar se sincroniza entre
  /// dispositivos, a diferencia de una ruta de archivo local.
  static Future<String?> pickFromDevice() async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: false,
    );
    return _encodeFromPath(result?.files.single.path);
  }

  static const _channel = MethodChannel('ela_academy/files');

  /// Abre la cámara del dispositivo (Android) para tomar un selfie que se usa
  /// como avatar. Devuelve la imagen comprimida como data URI base64.
  static Future<String?> captureSelfie() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final path = await _channel.invokeMethod<String>('captureSelfie');
      if (path == null || path.isEmpty) return null;
      final encoded = await _encodeFromPath(path);
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      return encoded;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _encodeFromPath(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final raw = await File(path).readAsBytes();
      return await encodeAvatarBytes(raw);
    } catch (_) {
      return null;
    }
  }

  /// Comprime unos bytes de imagen y los devuelve como data URI base64.
  /// Si [mirror] es true, invierte la imagen horizontalmente (para selfies
  /// capturados con cámaras que guardan la imagen en modo espejo).
  static Future<String?> encodeAvatarBytes(
    Uint8List raw, {
    bool mirror = false,
  }) async {
    try {
      final compressed = await compute(_compressAvatar, (raw, mirror));
      if (compressed == null) return null;
      return '$_dataPrefix${'jpeg'};base64,${base64Encode(compressed)}';
    } catch (_) {
      return null;
    }
  }
}

/// Recorta la imagen a un cuadrado centrado y la reduce a 256 px en JPEG.
/// Corre en un isolate aparte vía [compute] para no bloquear la UI.
Uint8List? _compressAvatar((Uint8List, bool) args) {
  try {
    final (bytes, mirror) = args;
    var decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    if (mirror) decoded = img.flipHorizontal(decoded);
    final side = decoded.width < decoded.height ? decoded.width : decoded.height;
    final x = (decoded.width - side) ~/ 2;
    final y = (decoded.height - side) ~/ 2;
    final cropped = img.copyCrop(decoded, x: x, y: y, width: side, height: side);
    final resized = img.copyResize(
      cropped,
      width: 256,
      height: 256,
      interpolation: img.Interpolation.average,
    );
    return img.encodeJpg(resized, quality: 82);
  } catch (_) {
    return null;
  }
}
