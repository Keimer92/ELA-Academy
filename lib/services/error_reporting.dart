import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry/sentry.dart';

import 'app_version.dart';

/// DSN del proyecto de Sentry (`keimer-labs / ela-academy`). Se puede
/// sobreescribir en compilación con `--dart-define=SENTRY_DSN=...`.
const String _kSentryDsnDefault =
    'https://5bdb89e58c297408074c68da8e795d74@o4512609734164480.ingest.de.sentry.io/4512666813595728';
const String _kSentryDsnEnv = String.fromEnvironment('SENTRY_DSN');

/// Reporte de errores a Sentry usando el SDK Dart puro (`sentry`).
///
/// Se evita `sentry_flutter` a propósito: su plugin nativo de Linux compila
/// sentry-native y falla cuando la ruta del proyecto contiene espacios.
/// Aquí se instalan a mano los capturadores de Flutter:
/// - `FlutterError.onError` (errores de widgets/build)
/// - `PlatformDispatcher.instance.onError` (errores asíncronos no capturados)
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
      await Sentry.init(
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
      );
      // Sin `appRunner` en `Sentry.init` a propósito: Sentry lo ejecutaría
      // dentro de un `runZonedGuarded` hijo, distinto de la zona donde
      // `main()` inicializó los bindings, y Flutter lanza "Zone mismatch" en
      // `runApp`. Los errores async ya se capturan con PlatformDispatcher.
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        Sentry.captureException(
          details.exception,
          stackTrace: details.stack,
        );
        previousOnError?.call(details);
      };
      // Se encadena el manejador previo (autocaptura de PostHog).
      final previousPlatformOnError = PlatformDispatcher.instance.onError;
      PlatformDispatcher.instance.onError = (error, stack) {
        Sentry.captureException(error, stackTrace: stack);
        previousPlatformOnError?.call(error, stack);
        return true;
      };
      _initialized = true;
      await appRunner();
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
