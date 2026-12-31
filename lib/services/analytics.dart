import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import 'app_version.dart';

/// Project API Key de PostHog (`phc_...`). Se puede sobreescribir en
/// compilación con `--dart-define=POSTHOG_API_KEY=...`.
const String _kPosthogApiKeyDefault = '';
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
  static int? _lastUserId;
  static bool _hasSetUser = false;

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
      await Posthog().setup(config);
      await _registerCommon();
      _initialized = true;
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

  /// Identifica al usuario activo (o limpia la sesión si `id` es null).
  static Future<void> setUser({
    int? id,
    String? username,
    String? role,
  }) async {
    if (!_initialized) return;
    final hadUser = _hasSetUser;
    if (_hasSetUser && _lastUserId == id) return;
    _hasSetUser = true;
    _lastUserId = id;
    try {
      if (id == null) {
        if (!hadUser) return;
        await Posthog().reset();
        await _registerCommon();
        return;
      }
      final properties = <String, Object>{};
      if (username != null && username.isNotEmpty) {
        properties['username'] = username;
      }
      if (role != null) properties['role'] = role;
      await Posthog().identify(
        userId: 'ela_academy_user_$id',
        userProperties: properties,
      );
      if (role != null) await Posthog().register('role', role);
    } catch (_) {}
  }
}
