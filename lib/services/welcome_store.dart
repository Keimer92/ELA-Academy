import 'package:shared_preferences/shared_preferences.dart';

/// Recuerda si la pantalla de bienvenida ya se mostró en este dispositivo.
///
/// La bienvenida solo debe aparecer la primera vez (o tras restaurar a cero):
/// después, sin sesión guardada, el arranque va directo al login. El valor se
/// carga antes de crear el router para que la redirección sea inmediata y no
/// haya un parpadeo de la bienvenida.
class WelcomeStore {
  static const _key = 'school_tracker_welcome_seen';

  static bool _seen = false;

  static bool get seen => _seen;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _seen = prefs.getBool(_key) ?? false;
  }

  static Future<void> markSeen() async {
    if (_seen) return;
    _seen = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
  }

  static Future<void> reset() async {
    _seen = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
