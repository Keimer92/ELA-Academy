import 'package:shared_preferences/shared_preferences.dart';

import '../database/database.dart';

/// Recuerda si la pantalla de bienvenida ya se mostró en este dispositivo.
///
/// La bienvenida solo debe aparecer la primera vez (o tras restaurar a cero):
/// después, sin sesión guardada, el arranque va directo al login. El valor se
/// guarda en la base local (setting `welcome_seen`, local-only) y no en
/// `SharedPreferences`: en Windows la carpeta de preferencias depende del
/// nombre del producto y una instalación vieja puede arrancar con otra carpeta,
/// repitiendo la bienvenida en cada inicio.
class WelcomeStore {
  static const _key = 'welcome_seen';
  static const _legacyKey = 'school_tracker_welcome_seen';

  static bool _seen = false;

  static bool get seen => _seen;

  static Future<void> load() async {
    try {
      final raw = await getSetting(_key);
      if (raw != null) {
        _seen = raw == '1';
        return;
      }
    } catch (_) {}

    // Migración desde SharedPreferences (versiones anteriores).
    try {
      final prefs = await SharedPreferences.getInstance();
      _seen = prefs.getBool(_legacyKey) ?? false;
      if (_seen) await _persist(true);
    } catch (_) {
      _seen = false;
    }
  }

  static Future<void> markSeen() async {
    if (_seen) return;
    _seen = true;
    await _persist(true);
  }

  static Future<void> reset() async {
    _seen = false;
    await _persist(false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyKey);
    } catch (_) {}
  }

  static Future<void> _persist(bool value) async {
    try {
      final d = await getDb();
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [_key, value ? '1' : '0', now()],
      );
    } catch (_) {}
    // Se conserva la copia en SharedPreferences por compatibilidad.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_legacyKey, value);
    } catch (_) {}
  }
}
