import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../database/database.dart';

class AvatarStore {
  static const _prefix = 'avatar_';
  static const _dir = 'assets/avatars/';

  static final Map<String, String> _cache = {};
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static Timer? _debounce;
  static bool _bound = false;

  static String? of(String? username) {
    if (username == null || username.trim().isEmpty) return null;
    final v = _cache[username.trim().toLowerCase()];
    return (v == null || v.isEmpty) ? null : v;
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
    for (final r in rows) {
      final k = (r['key'] as String?) ?? '';
      final v = (r['value'] as String?) ?? '';
      if (!k.startsWith(_prefix) || v.isEmpty) continue;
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
}
