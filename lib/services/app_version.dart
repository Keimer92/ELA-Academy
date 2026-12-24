import 'package:flutter/services.dart';

/// Versión instalada, leída del `pubspec.yaml` que se empaqueta como asset
/// (`version: 1.2.3` → nombre `1.2.3`; el build se deriva como
/// `major*10000+minor*100+patch`, o se toma del `+N` si un pubspec antiguo
/// lo trae).
///
/// Fuente única de la versión: cambiar `version:` en pubspec.yaml actualiza
/// este badge, el `versionName`/`versionCode` de Android, la versión del
/// instalador y el manifiesto `build/release/latest.json`. No hay versiones
/// escritas a mano en la UI.
///
/// El build es el `versionCode` que usa Android, así que sirve para comparar
/// contra el manifiesto de actualizaciones sin dependencias nativas.
class AppVersion {
  static String? _cachedName;
  static int? _cachedBuild;

  static Future<String> load() async {
    await _read();
    return _cachedName!;
  }

  static Future<int> loadBuild() async {
    await _read();
    return _cachedBuild!;
  }

  /// Versión ya leída, o `null` si todavía no se cargó.
  static String? get cachedName => _cachedName;
  static int? get cachedBuild => _cachedBuild;

  /// `1.2.3 (45)` — para mostrar en la UI.
  static Future<String> loadLabel() async {
    final name = await load();
    final build = await loadBuild();
    return '$name ($build)';
  }

  static Future<void> _read() async {
    if (_cachedName != null && _cachedBuild != null) return;
    var name = '1.0.0';
    var build = 1;
    try {
      final raw = await rootBundle.loadString('pubspec.yaml');
      for (final line in raw.split('\n')) {
        if (!line.startsWith('version:')) continue;
        final value = line.substring('version:'.length).trim();
        final parts = value.split('+');
        final base = parts.first.trim();
        if (base.isNotEmpty) name = base;
        if (parts.length > 1) {
          build = int.tryParse(parts[1].trim()) ?? build;
        } else {
          final nums = base.split('.').map((p) => int.tryParse(p) ?? 0).toList();
          while (nums.length < 3) {
            nums.add(0);
          }
          final derived = nums[0] * 10000 + nums[1] * 100 + nums[2];
          if (derived > 0) build = derived;
        }
        break;
      }
    } catch (_) {}
    _cachedName = name;
    _cachedBuild = build;
  }
}
