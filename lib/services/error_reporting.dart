import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app_version.dart';

/// DSN del proyecto de Sentry (`keimer-labs / ela-academy`). Se puede
/// sobreescribir en compilación con `--dart-define=SENTRY_DSN=...`.
const String _kSentryDsnDefault =
    'https://5bdb89e58c297408074c68da8e795d74@o4512609734164480.ingest.de.sentry.io/4512666813595728';
const String _kSentryDsnEnv = String.fromEnvironment('SENTRY_DSN');

/// Reporte de errores y crashes a Sentry.
///
/// Captura automáticamente errores de Flutter (`FlutterError.onError`),
/// errores asíncronos no controlados (`PlatformDispatcher.onError`) y crashes
/// nativos en Android mediante las integraciones de `sentry_flutter`.
class ErrorReporting {
  ErrorReporting._();

  static bool _initialized = false;

  /// `true` cuando Sentry quedó inicializado con un DSN válido.
  static bool get isEnabled => _initialized;

  /// Inicializa Sentry y arranca la app. Si Sentry falla o no hay DSN, la app
  /// arranca igual (nunca se bloquea el inicio por el reporte de errores).
  static Future<void> init({
    required FutureOr<void> Function() appRunner,
  }) async {
    final envDsn = _kSentryDsnEnv.trim();
    final dsn = (envDsn.isNotEmpty ? envDsn : _kSentryDsnDefault).trim();
    if (dsn.isEmpty) {
      await appRunner();
      return;
    }
    final version = await AppVersion.load();
    final build = await AppVersion.loadBuild();
    try {
      await SentryFlutter.init(
        (options) {
          options.dsn = dsn;
          options.release = 'ela_academy@$version+$build';
          options.dist = '$build';
          options.environment = kReleaseMode ? 'production' : 'development';
          // Sin datos personales automáticos (IP, email, etc.).
          options.sendDefaultPii = false;
          options.attachStacktrace = true;
          // Solo errores: no gastar cuota gratuita en trazas de rendimiento.
          options.tracesSampleRate = 0.0;
          options.beforeSend = (event, hint) {
            // Aunque el usuario del scope sea mínimo, nunca enviar email/IP.
            final user = event.user;
            if (user != null) {
              user.email = null;
              user.ipAddress = null;
              user.name = null;
            }
            return event;
          };
        },
        appRunner: appRunner,
      );
      _initialized = true;
    } catch (_) {
      await appRunner();
    }
  }

  /// Asocia el usuario activo a los errores (solo id, nombre de usuario y rol).
  /// Llamar con `id: null` al cerrar sesión.
  static void setUser({int? id, String? username, String? role}) {
    if (!_initialized) return;
    Sentry.configureScope((scope) {
      if (id == null) {
        scope.setUser(null);
      } else {
        scope.setUser(
          SentryUser(
            id: '$id',
            username: username,
            data: {
              'role': ?role,
            },
          ),
        );
      }
    });
  }

  /// Envía manualmente una excepción capturada (por ejemplo, errores que la
  /// app maneja y muestra en pantalla pero que conviene diagnosticar).
  static Future<void> capture(Object error, StackTrace? stackTrace) async {
    if (!_initialized) return;
    await Sentry.captureException(error, stackTrace: stackTrace);
  }
}
