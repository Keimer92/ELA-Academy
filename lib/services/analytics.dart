import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database.dart' show getDb;
import 'auth_service.dart' show AuthUser;

/// Token público del proyecto de PostHog. Va embebido para que los builds de
/// release envíen datos; se puede sobreescribir en compilación con
/// `--dart-define-from-file=.env`.
const String _kPostHogTokenDefault =
    'phc_xC5Z8SF5UrnSshns3VoB8m26pRdmwADvdT3mLRsaTkG7';
const String _kPostHogTokenEnv = String.fromEnvironment(
  'POSTHOG_PROJECT_TOKEN',
);

/// Vacío = host por defecto del SDK (PostHog US Cloud).
const String _kPostHogHostEnv = String.fromEnvironment('POSTHOG_HOST');

const String _kIdentifiedIdKey = 'posthog_identified_id';

/// Configura PostHog una sola vez. El resto de la app usa `Posthog()`.
class Analytics {
  Analytics._();

  static bool _initialized = false;

  /// `true` cuando PostHog quedó configurado correctamente.
  static bool get isEnabled => _initialized;

  /// Si PostHog falla, la app arranca igual.
  static Future<void> init() async {
    final envToken = _kPostHogTokenEnv.trim();
    final config = PostHogConfig(
      envToken.isNotEmpty ? envToken : _kPostHogTokenDefault,
    );
    final host = _kPostHogHostEnv.trim();
    if (host.isNotEmpty) config.host = host;
    config.debug = kDebugMode;
    config.errorTrackingConfig.captureFlutterErrors = true;
    config.errorTrackingConfig.capturePlatformDispatcherErrors = true;
    config.logsConfig.serviceName = 'ela-academy';
    config.logsConfig.environment =
        kReleaseMode ? 'production' : 'development';
    try {
      await Posthog().setup(config);
      _initialized = true;
      log('app started');
    } catch (error, stackTrace) {
      debugPrint('PostHog setup failed: $error\n$stackTrace');
    }
  }

  /// Único punto que envía logs a PostHog. Sin nombres, teléfonos ni textos de
  /// error en los atributos. No se espera: nunca frena la app.
  static Future<void> log(
    String message, {
    PostHogLogSeverity level = PostHogLogSeverity.info,
    Map<String, Object>? attributes,
  }) async {
    try {
      await Posthog().captureLog(
        body: message,
        level: level,
        attributes: attributes,
      );
    } catch (error) {
      debugPrint('PostHog log failed: $error');
    }
  }

  static Future<void> _identityQueue = Future<void>.value();

  /// Asocia eventos y errores al usuario activo; `null` indica que no hay
  /// sesión. Las llamadas se aplican en orden.
  static Future<void> setUser(AuthUser? user) {
    return _identityQueue = _identityQueue.then((_) => _applyUser(user));
  }

  /// Para eventos emitidos justo al cambiar de sesión: espera a que se aplique
  /// el `setUser` pendiente antes de capturar.
  static void captureAfterIdentify(
    String eventName, {
    Map<String, Object>? properties,
  }) {
    _identityQueue = _identityQueue.then((_) async {
      try {
        await Posthog().capture(
          eventName: eventName,
          properties: properties,
        );
      } catch (error, stackTrace) {
        debugPrint('PostHog capture failed: $error\n$stackTrace');
      }
    });
  }

  static Future<void> _applyUser(AuthUser? user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final previousId = prefs.getString(_kIdentifiedIdKey);
      final id = user == null ? null : await _distinctIdFor(user);
      // Se recuerda el id para reiniciar también si la sesión anterior no se
      // guardó, sin cambiar el id anónimo en cada arranque sin sesión.
      if (previousId != null && previousId != id) {
        await Posthog().reset();
        await prefs.remove(_kIdentifiedIdKey);
      }
      if (user == null || id == null) return;
      await Posthog().identify(
        userId: id,
        userProperties: {
          'username': user.username,
          'role': user.role,
          'is_teacher': user.isTeacher,
        },
      );
      await prefs.setString(_kIdentifiedIdKey, id);
    } catch (error, stackTrace) {
      debugPrint('PostHog identify failed: $error\n$stackTrace');
    }
  }

  /// `users.sync_id` es igual en todos los equipos; `users.id` no.
  static Future<String?> _distinctIdFor(AuthUser user) async {
    final db = await getDb();
    final rows = db.select('SELECT sync_id FROM users WHERE id = ?', [user.id]);
    if (rows.isEmpty) return null;
    final syncId = (rows.first['sync_id'] as String?)?.trim();
    return (syncId == null || syncId.isEmpty) ? null : syncId;
  }
}
