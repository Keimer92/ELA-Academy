import 'package:flutter/services.dart';

class AppVersion {
  static String? _cached;

  static Future<String> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    var name = '1.0.0';
    try {
      final raw = await rootBundle.loadString('pubspec.yaml');
      for (final line in raw.split('\n')) {
        if (!line.startsWith('version:')) continue;
        final value = line.substring('version:'.length).trim();
        final base = value.split('+').first.trim();
        if (base.isNotEmpty) name = base;
        break;
      }
    } catch (_) {}
    _cached = name;
    return name;
  }
}
