import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../database/database.dart';
import 'app_version.dart';
import 'backup_service.dart';

/// URL del manifiesto de actualizaciones.
///
/// Se puede sobreescribir en compilación con
/// `--dart-define=UPDATE_MANIFEST_URL=https://.../latest.json`.
const String kUpdateManifestUrl = String.fromEnvironment(
  'UPDATE_MANIFEST_URL',
  defaultValue: 'https://github.com/Keimer92/ELA-Academy/releases/latest/download/latest.json',
);

/// Cada cuánto se comprueba sola la existencia de una versión nueva.
const Duration kUpdateCheckInterval = Duration(hours: 6);

/// Archivo que trae una plataforma concreta.
class UpdatePackage {
  const UpdatePackage({
    required this.url,
    required this.sha256,
    required this.size,
  });

  final String url;
  final String sha256;
  final int size;

  static UpdatePackage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final url = (raw['url'] as String?)?.trim() ?? '';
    if (url.isEmpty) return null;
    return UpdatePackage(
      url: url,
      sha256: (raw['sha256'] as String?)?.trim().toLowerCase() ?? '',
      size: (raw['size'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Contenido de `latest.json`.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.build,
    this.minSupported,
    this.releasedAt,
    this.notes = const [],
    this.windows,
    this.android,
    this.linux,
  });

  final String version;
  final int build;
  final String? minSupported;
  final String? releasedAt;
  final List<String> notes;
  final UpdatePackage? windows;
  final UpdatePackage? android;
  final UpdatePackage? linux;

  /// Identificador único de la versión (`1.2.0+7`).
  String get id => '$version+$build';

  /// Paquete que corresponde a la plataforma actual.
  UpdatePackage? get packageForPlatform {
    if (Platform.isWindows) return windows;
    if (Platform.isAndroid) return android;
    if (Platform.isLinux) return linux;
    return null;
  }

  /// `1.2.0 (7)` — para mostrar en la UI.
  String get label => '$version ($build)';

  static UpdateInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final version = (raw['version'] as String?)?.trim() ?? '';
    if (version.isEmpty) return null;
    final notesRaw = raw['notes'];
    final notes = notesRaw is List
        ? notesRaw.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
        : <String>[];
    return UpdateInfo(
      version: version,
      build: (raw['build'] as num?)?.toInt() ?? 0,
      minSupported: (raw['min_supported'] as String?)?.trim(),
      releasedAt: (raw['released_at'] as String?)?.trim(),
      notes: notes,
      windows: UpdatePackage.tryParse(raw['windows']),
      android: UpdatePackage.tryParse(raw['android']),
      linux: UpdatePackage.tryParse(raw['linux']),
    );
  }
}

enum UpdateStatus { upToDate, available, skipped, error }

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    this.latest,
    this.currentVersion,
    this.currentBuild,
    this.error,
    this.mandatory = false,
  });

  final UpdateStatus status;
  final UpdateInfo? latest;
  final String? currentVersion;
  final int? currentBuild;
  final String? error;

  /// La versión instalada es menor que `min_supported`: no se puede posponer.
  final bool mandatory;

  bool get hasUpdate => status == UpdateStatus.available;

  UpdateInfo? get info => hasUpdate ? latest : null;
}

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Comprobación, descarga y aplicación de actualizaciones.
///
/// - Manifiesto: `latest.json` en el Worker (ver `kUpdateManifestUrl`).
/// - Windows: descarga el instalador de Inno Setup y lo ejecuta en silencio.
/// - Android: descarga el APK y abre el instalador del sistema.
/// - Linux: descarga el bundle `.tar.gz`, lo extrae y lo intercambia al cerrar.
class UpdateService {
  static const _keyLastCheck = 'update_last_check';
  static const _keyEtag = 'update_etag';
  static const _keyCache = 'update_cache';
  static const _keySkipped = 'update_skipped_version';

  /// Evita dos comprobaciones simultáneas (arranque + botón manual).
  static Future<UpdateCheckResult>? _inFlight;

  static Future<UpdateCheckResult> check({bool force = false}) {
    final running = _inFlight;
    if (running != null) return running;
    final future = _check(force: force).whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  static Future<UpdateCheckResult> _check({required bool force}) async {
    final currentVersion = await AppVersion.load();
    final currentBuild = await AppVersion.loadBuild();

    final cachedBody = await getSetting(_keyCache);
    final etag = await getSetting(_keyEtag);
    final lastCheck = DateTime.tryParse(await getSetting(_keyLastCheck) ?? '');

    final fresh = lastCheck != null &&
        DateTime.now().difference(lastCheck) < kUpdateCheckInterval;

    if (!force && fresh && cachedBody != null && cachedBody.isNotEmpty) {
      return _evaluate(cachedBody, currentVersion, currentBuild);
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse(kUpdateManifestUrl));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (!force && etag != null && etag.isNotEmpty) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      }
      final response = await request.close().timeout(const Duration(seconds: 20));

      if (response.statusCode == HttpStatus.notModified &&
          cachedBody != null &&
          cachedBody.isNotEmpty) {
        await setSetting(_keyLastCheck, DateTime.now().toIso8601String());
        return await _evaluate(cachedBody, currentVersion, currentBuild);
      }
      // 404 = todavía no hay ningún release/manifiesto publicado: no es un
      // error de red, simplemente no hay actualización disponible.
      if (response.statusCode == HttpStatus.notFound) {
        return UpdateCheckResult(
          status: UpdateStatus.upToDate,
          currentVersion: currentVersion,
          currentBuild: currentBuild,
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        return UpdateCheckResult(
          status: UpdateStatus.error,
          error: 'El servidor respondió ${response.statusCode}.',
          currentVersion: currentVersion,
          currentBuild: currentBuild,
        );
      }

      final body = await response.transform(utf8.decoder).join();
      final newEtag = response.headers.value(HttpHeaders.etagHeader);
      await setSetting(_keyCache, body);
      if (newEtag != null && newEtag.isNotEmpty) {
        await setSetting(_keyEtag, newEtag);
      }
      await setSetting(_keyLastCheck, DateTime.now().toIso8601String());

      return await _evaluate(body, currentVersion, currentBuild);
    } on TimeoutException {
      return UpdateCheckResult(
        status: UpdateStatus.error,
        error: 'La comprobación tardó demasiado. Revisa tu conexión.',
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateStatus.error,
        error: 'No se pudo comprobar la actualización: $e',
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<UpdateCheckResult> _evaluate(
    String body,
    String currentVersion,
    int currentBuild,
  ) async {
    UpdateInfo? latest;
    try {
      latest = UpdateInfo.tryParse(jsonDecode(body));
    } catch (_) {
      latest = null;
    }
    if (latest == null) {
      return UpdateCheckResult(
        status: UpdateStatus.error,
        error: 'El manifiesto de actualizaciones no es válido.',
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      );
    }

    // Plataforma sin paquete publicado (p. ej. Linux): no hay nada que
    // descargar, así que no se ofrece la actualización.
    if (latest.packageForPlatform == null) {
      return UpdateCheckResult(
        status: UpdateStatus.upToDate,
        latest: latest,
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      );
    }

    final newer = _isNewer(latest, currentVersion, currentBuild);
    if (!newer) {
      return UpdateCheckResult(
        status: UpdateStatus.upToDate,
        latest: latest,
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      );
    }

    final mandatory = latest.minSupported != null &&
        _compareVersions(currentVersion, latest.minSupported!) < 0;

    if (!mandatory) {
      final skipped = await getSetting(_keySkipped);
      if (skipped == latest.id) {
        return UpdateCheckResult(
          status: UpdateStatus.skipped,
          latest: latest,
          currentVersion: currentVersion,
          currentBuild: currentBuild,
        );
      }
    }

    return UpdateCheckResult(
      status: UpdateStatus.available,
      latest: latest,
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      mandatory: mandatory,
    );
  }

  /// Marca una versión como omitida para no volver a ofrecerla.
  static Future<void> skip(UpdateInfo info) => setSetting(_keySkipped, info.id);

  /// Última comprobación guardada (para diagnóstico en la UI).
  static Future<DateTime?> lastCheck() async =>
      DateTime.tryParse(await getSetting(_keyLastCheck) ?? '');

  /// Lee el manifiesto publicado sin evaluarlo ni guardarlo. Sirve para mostrar
  /// la versión remota junto a la instalada en la página de información.
  static Future<UpdateInfo?> fetchLatest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse(kUpdateManifestUrl));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != HttpStatus.ok) return null;
      final body = await response.transform(utf8.decoder).join();
      return UpdateInfo.tryParse(jsonDecode(body));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Descarga el paquete de la plataforma actual y verifica su SHA-256.
  static Future<File> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final package = info.packageForPlatform;
    if (package == null) {
      throw UpdateException('No hay un paquete de actualización para esta plataforma.');
    }

    final dir = Directory(p.join((await appDataDirectory()).path, 'updates'));
    if (!await dir.exists()) await dir.create(recursive: true);

    final fileName = _fileName(package.url, info.version);
    final partial = File(p.join(dir.path, '$fileName.part'));
    final target = File(p.join(dir.path, fileName));

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse(package.url));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateException('La descarga falló (${response.statusCode}).');
      }

      final total = response.contentLength > 0 ? response.contentLength : package.size;
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
        }
      } finally {
        await sink.close();
      }

      if (package.sha256.isNotEmpty) {
        final digest = await sha256.bind(partial.openRead()).first;
        if (digest.toString().toLowerCase() != package.sha256) {
          await partial.delete();
          throw UpdateException('El archivo descargado está dañado (hash no coincide).');
        }
      }

      if (await target.exists()) await target.delete();
      return await partial.rename(target.path);
    } finally {
      client.close(force: true);
    }
  }

  /// Aplica la actualización. En Windows cierra la app y ejecuta el instalador;
  /// en Android abre el instalador del sistema; en Linux reemplaza el bundle
  /// del ejecutable y reinicia.
  static Future<void> apply(File file) async {
    if (Platform.isWindows) {
      await _backupBeforeUpdate();
      await Process.start(
        file.path,
        const [
          '/SILENT',
          '/SUPPRESSMSGBOXES',
          '/CLOSEAPPLICATIONS',
          '/FORCECLOSEAPPLICATIONS',
          '/NORESTART',
        ],
        mode: ProcessStartMode.detached,
      );
      // Inno Setup (CloseApplications) cierra la app; salimos para no bloquear
      // los archivos que va a reemplazar.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      exit(0);
    }
    if (Platform.isAndroid) {
      await const MethodChannel('ela_academy/updater')
          .invokeMethod<void>('installApk', {'path': file.path});
      return;
    }
    if (Platform.isLinux) {
      await _applyLinux(file);
      return;
    }
    throw UpdateException('Las actualizaciones no están disponibles en esta plataforma.');
  }

  /// En Linux el release es un bundle de Flutter empaquetado en `.tar.gz`. Se
  /// extrae junto al bundle actual (mismo sistema de archivos, para que el
  /// cambio sea atómico) y un script espera a que la app cierre, reemplaza la
  /// carpeta y la relanza.
  static Future<void> _applyLinux(File archive) async {
    await _backupBeforeUpdate();

    final exe = File(Platform.resolvedExecutable);
    final bundleDir = exe.parent;
    final exeName = exe.uri.pathSegments.last;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final staging = Directory('${bundleDir.parent.path}/.ela_update_$stamp');
    await staging.create(recursive: true);

    String newExeName = exeName;
    try {
      final result =
          await Process.run('tar', ['-xzf', archive.path, '-C', staging.path]);
      if (result.exitCode != 0) {
        throw UpdateException('No se pudo extraer la actualización: ${result.stderr}');
      }
      newExeName = _resolveStagedExecutable(staging, exeName);
    } catch (_) {
      try { await staging.delete(recursive: true); } catch (_) {}
      rethrow;
    }

    final script = File('${bundleDir.parent.path}/.ela_update_$stamp.sh');
    await script.writeAsString('''
#!/bin/sh
pid="\$1"; target="\$2"; staging="\$3"; exe="\$4"
while kill -0 "\$pid" 2>/dev/null; do
  if [ -r "/proc/\$pid/stat" ]; then
    state=\$(awk '{print \$3}' "/proc/\$pid/stat" 2>/dev/null)
    [ "\$state" = "Z" ] && break
  fi
  sleep 0.5
done
backup="\$target.old"
rm -rf "\$backup"
if mv "\$target" "\$backup"; then
  if mv "\$staging" "\$target"; then
    rm -rf "\$backup"
    rm -f "\$0"
    exec "\$target/\$exe"
  fi
  mv "\$backup" "\$target"
fi
rm -f "\$0"
exit 1
''');

    await Process.start(
      '/bin/sh',
      [script.path, pid.toString(), bundleDir.path, staging.path, newExeName],
      mode: ProcessStartMode.detached,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(0);
  }

  /// El release oficial de Linux trae el binario con el nombre de la app
  /// (`ela_academy`), pero un build local de Compass puede haberlo renombrado
  /// con la versión (`ELA Academy v1.5.1 Linux x64`). Se acepta el nombre
  /// actual o, si no está, el único ejecutable de la raíz del bundle.
  static String _resolveStagedExecutable(Directory staging, String currentExe) {
    if (File('${staging.path}/$currentExe').existsSync()) return currentExe;
    final executables = <String>[];
    for (final entity in staging.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final mode = entity.statSync().mode;
      if (mode & 0x49 == 0) continue; // ejecutable (owner/grupo/otros)
      executables.add(name);
    }
    if (executables.contains('ela_academy')) return 'ela_academy';
    if (executables.length == 1) return executables.single;
    if (executables.isEmpty) {
      throw UpdateException('El paquete de actualización no contiene un ejecutable.');
    }
    throw UpdateException(
      'El paquete de actualización trae varios ejecutables (${executables.join(', ')}).',
    );
  }

  /// Copia de seguridad de la base antes de reemplazar los binarios: si la
  /// versión nueva trae migraciones, siempre hay un punto de retorno.
  static Future<void> _backupBeforeUpdate() async {
    try {
      await BackupService.exportBackup();
    } catch (_) {
      // No bloquear la actualización por un fallo de respaldo.
    }
  }

  static String _fileName(String url, String version) {
    final segments = Uri.parse(url).pathSegments;
    final last = segments.isEmpty ? '' : segments.last;
    if (last.isNotEmpty) return last;
    return Platform.isWindows
        ? 'ELA-Academy-$version-setup.exe'
        : Platform.isLinux
            ? 'ELA-Academy-$version-linux-x64.tar.gz'
            : 'ELA-Academy-$version.apk';
  }

  static bool _isNewer(UpdateInfo info, String currentVersion, int currentBuild) {
    final cmp = _compareVersions(info.version, currentVersion);
    if (cmp != 0) return cmp > 0;
    return info.build > currentBuild;
  }

  /// Compara versiones `x.y.z` (tolera sufijos como `1.2.0-beta`).
  static int _compareVersions(String a, String b) {
    List<int> parts(String v) => v
        .split(RegExp(r'[.+-]'))
        .take(3)
        .map((s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();

    final pa = parts(a);
    final pb = parts(b);
    for (var i = 0; i < 3; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}
