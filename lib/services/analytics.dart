import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import 'app_version.dart';

/// Project API Key de PostHog (`phc_...`). Se puede sobreescribir en
/// compilación con `--dart-define=POSTHOG_API_KEY=...`.
const String _kPosthogApiKeyDefault =
    'phc_xC5Z8SF5UrnSshns3VoB8m26pRdmwADvdT3mLRsaTkG7';
const String _kPosthogApiKeyEnv = String.fromEnvironment('POSTHOG_API_KEY');
const String _kPosthogHostEnv = String.fromEnvironment('POSTHOG_HOST');

/// Analítica de uso con PostHog (eventos, pantallas y usuarios).
///
/// La inicialización es opcional: sin API key la app arranca igual y todas
/// las llamadas quedan como no-op.
class Analytics {
  Analytics._();

  static bool _initialized = false;
  static String? _version;
  static int? _build;
  static String? _lastUserKey;

  static const String _kDistinctIdPrefix = 'ela_academy_user_';

  /// `true` cuando PostHog quedó inicializado con una API key válida.
  static bool get isEnabled => _initialized;

  static Future<void> init() async {
    final envKey = _kPosthogApiKeyEnv.trim();
    final apiKey = (envKey.isNotEmpty ? envKey : _kPosthogApiKeyDefault).trim();
    if (apiKey.isEmpty) return;
    try {
      _version = await AppVersion.load();
      _build = await AppVersion.loadBuild();
      final config = PostHogConfig(apiKey);
      final host = _kPosthogHostEnv.trim();
      if (host.isNotEmpty) config.host = host;
      config.debug = kDebugMode;
      config.captureApplicationLifecycleEvents = true;
      config.preloadFeatureFlags = false;
      config.surveys = false;
      config.personProfiles = PostHogPersonProfiles.identifiedOnly;
      // Autocaptura de errores no controlados.
      config.errorTrackingConfig.captureFlutterErrors = true;
      config.errorTrackingConfig.capturePlatformDispatcherErrors = true;
      config.errorTrackingConfig.captureIsolateErrors = true;
      config.errorTrackingConfig.captureNativeExceptions = true;
      // PostHog Logs: solo se envía lo que pase por [log]. El SDK no las
      // soporta todavía en Windows ni Linux (allí se descartan).
      config.logsConfig.serviceName = 'ela-academy';
      config.logsConfig.environment =
          kReleaseMode ? 'production' : 'development';
      config.logsConfig.serviceVersion = _version;
      await Posthog().setup(config);
      await _registerCommon();
      _initialized = true;
      log('analytics initialized');
    } catch (_) {
      // La analítica nunca debe bloquear el arranque de la app.
    }
  }

  static Future<void> _registerCommon() async {
    await Posthog().register('app', 'ela_academy');
    if (_version != null) await Posthog().register('app_version', _version!);
    if (_build != null) await Posthog().register('app_build', _build!);
    await Posthog().register('platform', Platform.operatingSystem);
  }

  /// Captura un evento personalizado.
  static Future<void> capture(
    String event, [
    Map<String, Object>? properties,
  ]) async {
    if (!_initialized) return;
    try {
      await Posthog().capture(eventName: event, properties: properties);
    } catch (_) {}
  }

  /// Envía una línea a PostHog Logs sin esperar la entrega. No incluir datos
  /// personales, secretos ni mensajes de excepción.
  static Future<void> log(
    String message, {
    PostHogLogSeverity level = PostHogLogSeverity.info,
    Map<String, Object>? attributes,
  }) async {
    if (!_initialized) return;
    try {
      await Posthog().captureLog(
        body: message,
        level: level,
        attributes: attributes,
      );
    } catch (_) {}
  }

  /// Identifica al usuario activo (o limpia la sesión si `id` es null).
  ///
  /// El distinct id usa `users.sync_id`, que es el mismo en todos los equipos;
  /// el `id` local solo sirve de respaldo para filas antiguas sin `sync_id`.
  static Future<void> setUser({
    int? id,
    String? syncId,
    String? username,
    String? role,
  }) async {
    if (!_initialized) return;
    final stableId = (syncId != null && syncId.isNotEmpty) ? syncId : '$id';
    final distinctId = id == null ? null : '$_kDistinctIdPrefix$stableId';
    final userKey = distinctId == null ? '' : '$distinctId|$username|$role';
    if (_lastUserKey == userKey) return;
    _lastUserKey = userKey;
    try {
      // El SDK conserva la identidad entre arranques: si era de otra persona
      // (o ya no hay sesión), se reinicia antes de seguir.
      final current = await Posthog().getDistinctId();
      if (current.startsWith(_kDistinctIdPrefix) && current != distinctId) {
        await Posthog().reset();
        await _registerCommon();
      }
      if (distinctId == null) return;
      final properties = <String, Object>{};
      if (username != null && username.isNotEmpty) {
        properties['username'] = username;
      }
      if (role != null) properties['role'] = role;
      await Posthog().identify(
        userId: distinctId,
        userProperties: properties,
      );
      if (role != null) await Posthog().register('role', role);
    } catch (_) {}
  }
}
