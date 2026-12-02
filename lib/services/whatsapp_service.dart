import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../database/database.dart';

class WhatsappStatus {
  final String status; // disconnected, connecting, qr, connected, error
  final String? qr;
  final String? message;
  final String? clientInfo;

  const WhatsappStatus({
    this.status = 'disconnected',
    this.qr,
    this.message,
    this.clientInfo,
  });

  WhatsappStatus copyWith({
    String? status,
    String? qr,
    String? message,
    String? clientInfo,
  }) {
    return WhatsappStatus(
      status: status ?? this.status,
      qr: qr ?? this.qr,
      message: message ?? this.message,
      clientInfo: clientInfo ?? this.clientInfo,
    );
  }

  Map<String, dynamic> toJson() => {
    'status': status,
    'qr': qr,
    'message': message,
    'clientInfo': clientInfo,
  };

  factory WhatsappStatus.fromJson(Map<String, dynamic> json) => WhatsappStatus(
    status: json['status'] as String? ?? 'disconnected',
    qr: json['qr'] as String?,
    message: json['message'] as String?,
    clientInfo: json['clientInfo'] as String?,
  );
}

class WhatsappService {
  Process? _process;
  bool _starting = false;
  bool _loggingOut = false;
  WhatsappStatus _lastStatus = const WhatsappStatus();
  final _statusController = StreamController<WhatsappStatus>.broadcast();
  String? _enginePath;
  String? _hostPath;

  Stream<WhatsappStatus> get statusStream => _statusController.stream;
  WhatsappStatus get lastStatus => _lastStatus;

  bool get isRunning => _process != null;

  Future<void> init() async {
    if (_enginePath != null || _hostPath != null) return;
    await _migrateLegacyAuthDir();
    // Search order: 0) sidecar whatsapp-host.exe (mismo supervisor que los
    // proyectos Go), 1) kit canónico de Compass (COMPASS_WHATSAPP_ENGINE),
    // 2) cwd/whatsapp_engine (dev), 3) executable dir, 4) app docs.
    final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll('\\', '/');
    final canonical = _canonicalEngine();

    // El sidecar resuelve Node y el bundle por su cuenta: si está, no hace
    // falta ninguna ruta más.
    _hostPath = await _resolveHost(exeDir, canonical);
    if (_hostPath != null) return;

    final candidates = [
      '${Directory.current.path}/whatsapp_engine',
      '$exeDir/whatsapp_engine',
      '${(await appDataDirectory()).path}/whatsapp_engine',
      '${(await getApplicationDocumentsDirectory()).path}/whatsapp_engine',
    ];
    // Misma convención que los proyectos Go: en desarrollo se usa el kit
    // canónico instalado (Compass fija COMPASS_WHATSAPP_ENGINE) y no hace
    // falta una copia del motor dentro del proyecto. En un release la variable
    // no existe en la máquina del usuario y se usa la copia que viaja junto al
    // ejecutable.
    if (canonical != null) {
      candidates.insertAll(0, [
        '$canonical/single',
        if (await Directory('$canonical/node_modules').exists()) canonical,
      ]);
    }
    for (final p in candidates) {
      final normalPath = p.replaceAll('\\', '/');
      if (await File('$normalPath/engine.js').exists() ||
          await File('$normalPath/index.js').exists()) {
        _enginePath = normalPath;
        return;
      }
    }
    // Create fallback dir in the app data folder (no en Documentos).
    final dir = await appDataDirectory();
    _enginePath = '${dir.path}/whatsapp_engine'.replaceAll('\\', '/');
    await Directory('$_enginePath').create(recursive: true);
  }

  /// Mueve la sesión de WhatsApp (`whatsapp_auth`) desde Documentos a la
  /// carpeta de datos de la app, para no perder el vínculo ya escaneado.
  Future<void> _migrateLegacyAuthDir() async {
    final target = Directory('${(await appDataDirectory()).path}/whatsapp_auth');
    if (await target.exists()) return;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final legacy = Directory('${docs.path}/whatsapp_auth');
      if (!await legacy.exists()) return;
      await legacy.rename(target.path);
    } catch (_) {}
  }

  /// Localiza `whatsapp-host.exe`. Primero el kit canónico (dev, sin copia en
  /// el proyecto) y después las copias que viajan con el build.
  Future<String?> _resolveHost(String exeDir, String? canonical) async {
    final candidates = <String>[
      if (canonical != null) '$canonical/host/whatsapp-host.exe',
      '${Directory.current.path}/whatsapp_engine/whatsapp-host.exe',
      '$exeDir/whatsapp_engine/whatsapp-host.exe',
      '${(await appDataDirectory()).path}/whatsapp_engine/whatsapp-host.exe',
      '${(await getApplicationDocumentsDirectory()).path}/whatsapp_engine/whatsapp-host.exe',
    ];
    for (final p in candidates) {
      final normal = p.replaceAll('\\', '/');
      if (await File(normal).exists()) return normal;
    }
    return null;
  }

  /// Kit canónico de Compass (`Kit Whatsapp` de la instalación). Devuelve null
  /// si la variable no está definida, que es el caso de un release instalado
  /// en otra máquina.
  static String? _canonicalEngine() {
    final raw = Platform.environment['COMPASS_WHATSAPP_ENGINE']?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw.replaceAll('\\', '/');
  }

  bool get supported =>
      defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS;

  Future<bool> hasAuth() async {
    final dir = await appDataDirectory();
    final authDir = Directory('${dir.path}/whatsapp_auth');
    if (!await authDir.exists()) return false;
    try {
      final files = await authDir.list().toList();
      return files.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String> _resolveEngineJs() async {
    // Try the app bundle first (compiled engine)
    final bundlePath = '$_enginePath/index.js';
    if (await File(bundlePath).exists()) return bundlePath;
    final sourcePath = '$_enginePath/engine.js';
    if (await File(sourcePath).exists()) return sourcePath;

    // Last resort: copy from app resources
    throw Exception('WhatsApp engine not found at $_enginePath');
  }

  void _setStatus(WhatsappStatus s) {
    _lastStatus = s;
    _statusController.add(s);
  }

  Future<void> start() async {
    if (_starting || _process != null) {
      _setStatus(_lastStatus);
      return;
    }

    if (_enginePath == null) await init();

    _starting = true;
    _loggingOut = false;

    await _runEngine();
  }

  Future<void> _runEngine() async {
    if (_loggingOut) return;

    _setStatus(
      WhatsappStatus(status: 'connecting', message: 'Iniciando motor...'),
    );

    final dir = await appDataDirectory();
    final authDir = '${dir.path}/whatsapp_auth';
    await Directory(authDir).create(recursive: true);

    // Sidecar: mismo supervisor que los proyectos Go. Resuelve Node y el
    // bundle, y reenvía el protocolo sin cambios.
    if (_hostPath != null) {
      await _spawn(
        _hostPath!,
        [
          '--app', 'ELA Group',
          '--data-dir', dir.path,
          '--auth-dir', authDir,
        ],
        dir.path,
      );
      return;
    }

    String engineJs;
    try {
      engineJs = await _resolveEngineJs();
    } catch (e) {
      _setStatus(
        WhatsappStatus(status: 'error', message: 'Motor no encontrado: $e'),
      );
      _starting = false;
      await Future.delayed(const Duration(seconds: 3), () {});
      if (!_loggingOut) _runEngine();
      return;
    }

    String nodeBin;
    try {
      nodeBin = await _findNode();
    } catch (e) {
      _setStatus(
        WhatsappStatus(status: 'error', message: 'Node.js no encontrado: $e'),
      );
      _starting = false;
      await Future.delayed(const Duration(seconds: 3), () {});
      if (!_loggingOut) _runEngine();
      return;
    }

    await _spawn(
      nodeBin,
      [engineJs],
      dir.path,
      environment: {
        'WHATSAPP_AUTH_DIR': authDir,
        if (Platform.isWindows) 'NODE_OPTIONS': '--no-deprecation',
      },
    );
  }

  /// Lanza el motor (host o node) y conecta sus streams.
  Future<void> _spawn(
    String exe,
    List<String> args,
    String workDir, {
    Map<String, String>? environment,
  }) async {
    try {
      _process = await Process.start(
        exe,
        args,
        environment: environment,
        workingDirectory: workDir,
      );
    } catch (e) {
      _setStatus(
        WhatsappStatus(status: 'error', message: 'Error al iniciar motor: $e'),
      );
      _starting = false;
      await Future.delayed(const Duration(seconds: 3), () {});
      if (!_loggingOut) _runEngine();
      return;
    }

    _starting = false;

    _process!.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) => _handleStdout(line),
          onError: (e) => _setStatus(
            WhatsappStatus(status: 'error', message: 'Error en motor: $e'),
          ),
        );

    _process!.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleStderr);

    _process!.exitCode.then((_) {
      _process = null;
      if (!_loggingOut) {
        _setStatus(
          WhatsappStatus(status: 'connecting', message: 'Reiniciando motor...'),
        );
        _runEngine();
      }
    });
  }

  static String _clipLog(String s, [int max = 400]) =>
      s.length <= max ? s : '${s.substring(0, max)}… [${s.length} caracteres]';

  void _handleStderr(String line) {
    final text = line.trim();
    if (text.isEmpty) return;
    if (text.startsWith('{')) {
      Map<String, dynamic>? obj;
      try {
        obj = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {}
      final msg = (obj?['msg'] as String?) ?? '';
      final lower = msg.toLowerCase();
      // Baileys vuelca cada trama WebSocket ("communication recv" / "send")
      // como JSON de nivel 30 con el payload en bytes: cientos de líneas
      // enormes por minuto que no aportan nada a la consola.
      if (lower.contains('communication recv') ||
          lower.contains('communication send') ||
          lower.contains('received frame') ||
          lower.contains('sending frame')) {
        return;
      }
      final rawLevel = obj?['level'];
      final level = rawLevel is num ? rawLevel.toInt() : 0;
      if (level < 40) return; // solo avisos y errores
      debugPrint('WA_ENGINE_ERR: ${_clipLog(text)}');
      return;
    }
    final lower = text.toLowerCase();
    final isError = lower.contains('error') ||
        lower.contains('failed') ||
        lower.contains('exception');
    debugPrint('${isError ? 'WA_ENGINE_ERR' : 'WA_ENGINE_LOG'}: ${_clipLog(text)}');
  }

  void _handleStdout(String line) {
    line = line.trim();
    if (line.isEmpty) return;

    if (line.startsWith('QR_DATA_URL:')) {
      final qr = line.replaceFirst('QR_DATA_URL:', '').trim();
      _setStatus(
        WhatsappStatus(
          status: 'qr',
          qr: qr,
          message: 'Escanea el código QR con WhatsApp',
        ),
      );
    } else if (line.startsWith('QR:')) {
      final qr = line.substring(3).trim();
      if (qr.isNotEmpty) {
        _setStatus(
          WhatsappStatus(
            status: 'qr',
            qr: qr,
            message: 'Escanea el código QR con WhatsApp',
          ),
        );
      }
    } else if (line.startsWith('ENGINE_ERROR:') ||
        line.startsWith('QR_ERROR:') ||
        line.startsWith('PAIR_ERROR:')) {
      final msg = line
          .replaceFirst(RegExp('ENGINE_ERROR:|QR_ERROR:|PAIR_ERROR:'), '')
          .trim();
      _setStatus(WhatsappStatus(status: 'error', message: msg));
    } else if (line.startsWith('PAIR_CODE:')) {
      final code = line.replaceFirst('PAIR_CODE:', '').trim();
      _setStatus(
        WhatsappStatus(
          status: 'qr',
          qr: _lastStatus.qr,
          message:
              'Código de vinculación: $code. Ingresa este código en tu teléfono.',
        ),
      );
    } else if (line.startsWith('STATUS:')) {
      final content = line.replaceFirst('STATUS:', '').trim();
      final parts = content.split(':');
      final code = parts.first;
      final extra = parts.length > 1 ? parts.sublist(1).join(':') : null;

      final preservedQr = _lastStatus.qr;

      String uiStatus;
      String uiMsg;
      String? clientInfo;

      switch (code) {
        case 'init':
          uiStatus = 'connecting';
          uiMsg = 'Iniciando servicios...';
        case 'starting':
          uiStatus = 'connecting';
          uiMsg = 'Cargando módulos...';
        case 'auth_ready':
          uiStatus = 'connecting';
          uiMsg = 'Preparando sesión...';
        case 'socket_creating':
          uiStatus = 'connecting';
          uiMsg = 'Creando túnel seguro...';
        case 'connecting_socket':
          uiStatus = 'connecting';
          uiMsg = 'Conectando con servidores...';
        case 'restarting':
          uiStatus = 'connecting';
          uiMsg = 'Reintentando en 5s...';
        case 'session_invalid':
          uiStatus = 'disconnected';
          uiMsg = 'Sesión expirada. Limpiando...';
        case 'session_cleared':
          uiStatus = 'disconnected';
          uiMsg = 'Sesión limpiada. Escanea el QR de nuevo.';
        case 'connected':
          uiStatus = 'connected';
          uiMsg = 'WhatsApp Conectado';
          if (extra != null) clientInfo = extra;
        case 'disconnected':
          uiStatus = 'disconnected';
          uiMsg = extra ?? 'Sesión interrumpida';
        case 'account_conflict':
          uiStatus = 'disconnected';
          uiMsg = 'Ese número ya está vinculado en otro dispositivo. Cierra la sesión allí o usa otro número.';
        case 'error':
          uiStatus = 'disconnected';
          uiMsg = extra ?? 'Error crítico';
        default:
          uiStatus = 'connecting';
          uiMsg = 'Cargando...';
      }

      final clearQr = [
        'connected',
        'disconnected',
        'session_invalid',
        'session_cleared',
        'error',
      ].contains(code);
      final finalStatus =
          preservedQr != null && !clearQr && uiStatus == 'connecting'
          ? 'qr'
          : uiStatus;
      final finalMsg =
          preservedQr != null && !clearQr && uiStatus == 'connecting'
          ? 'Escanea el código QR con WhatsApp'
          : uiMsg;

      _setStatus(
        WhatsappStatus(
          status: finalStatus,
          qr: clearQr ? null : preservedQr,
          message: finalMsg,
          clientInfo: clientInfo,
        ),
      );
    } else if (line.startsWith('SENDING:') ||
        line.startsWith('SENT_CONFIRM:') ||
        line.startsWith('SENT_RETRY_OK:') ||
        line.startsWith('IMAGE_SENT_CONFIRM:')) {
      // Log for now, will be used for message status
      debugPrint('WA_MSG: ${_clipLog(line)}');
    }
  }

  Future<void> sendMessage(String number, String text) async {
    if (_process == null) throw Exception('WhatsApp no está conectado');
    final clean = number.replaceAll(RegExp(r'[+\-\s]'), '');
    _process!.stdin.writeln(
      jsonEncode({'type': 'send', 'number': clean, 'text': text}),
    );
  }

  Future<void> sendImage(
    String number,
    String imagePath,
    String caption,
  ) async {
    if (_process == null) throw Exception('WhatsApp no está conectado');
    final clean = number.replaceAll(RegExp(r'[+\-\s]'), '');
    _process!.stdin.writeln(
      jsonEncode({
        'type': 'send_image',
        'number': clean,
        'imagePath': imagePath,
        'caption': caption,
      }),
    );
  }

  Future<void> sendPairingCode(String phoneNumber) async {
    if (_process == null) throw Exception('WhatsApp no está iniciado');
    final clean = phoneNumber.replaceAll(RegExp(r'[+\-\s]'), '');
    _process!.stdin.writeln(jsonEncode({'type': 'pair', 'phoneNumber': clean}));
  }

  Future<void> logout() async {
    _loggingOut = true;
    _process?.kill();
    _process = null;
    final dir = await appDataDirectory();
    final authDir = Directory('${dir.path}/whatsapp_auth');
    if (await authDir.exists()) {
      await authDir.delete(recursive: true);
    }
    _setStatus(
      WhatsappStatus(status: 'disconnected', message: 'Sesión cerrada'),
    );
  }

  void dispose() {
    _process?.kill();
    _process = null;
    _statusController.close();
  }

  /// Devuelve la versión mayor de Node que reporta [nodeBin], o null si no se
  /// pudo ejecutar o el formato no se reconoce.
  Future<int?> _nodeMajor(String nodeBin) async {
    try {
      final result = await Process.run(nodeBin, ['--version']);
      if (result.exitCode != 0) return null;
      final match = RegExp(
        r'v(\d+)\.',
      ).firstMatch((result.stdout as String).trim());
      return match == null ? null : int.tryParse(match.group(1)!);
    } catch (_) {
      return null;
    }
  }

  Future<String> _findNode() async {
    // Candidatos en orden de preferencia: sidecar empaquetado, `where`/`which`,
    // rutas típicas de instalación y, por último, el Node del PATH.
    final candidates = <String>[];

    if (Platform.isWindows) {
      // El motor puede viajar con su propio node.exe (sidecar) junto a index.js.
      final engine = _enginePath;
      if (engine != null) {
        final bundled = '$engine/node.exe';
        if (await File(bundled).exists()) candidates.add(bundled);
      }
      try {
        final result = await Process.run('where', ['node']);
        if (result.exitCode == 0) {
          for (final line in (result.stdout as String).split('\n')) {
            final path = line.trim();
            if (path.isNotEmpty) candidates.add(path);
          }
        }
      } catch (_) {}
      for (final path in const [
        r'C:\Program Files\nodejs\node.exe',
        r'C:\Program Files (x86)\nodejs\node.exe',
        r'C:\nvm\node.exe',
      ]) {
        if (await File(path).exists()) candidates.add(path);
      }
    } else {
      try {
        final result = await Process.run('which', ['node']);
        if (result.exitCode == 0) {
          final path = (result.stdout as String).trim();
          if (path.isNotEmpty) candidates.add(path);
        }
      } catch (_) {}
    }
    candidates.add('node'); // último recurso: resolver por PATH al ejecutar

    // Baileys 6.7.x exige Node >= 20. Se prueba cada candidato y se usa el
    // primero que cumpla, para no quedarse con un sidecar viejo si el sistema
    // tiene una versión más nueva.
    String? found;
    int? foundMajor;
    for (final candidate in candidates) {
      final major = await _nodeMajor(candidate);
      if (major == null) continue;
      found ??= candidate;
      foundMajor ??= major;
      if (major >= 20) return candidate;
    }
    if (found != null) {
      throw Exception(
        'Node.js 20+ requerido (encontrado v$foundMajor en $found). '
        'Actualiza Node desde https://nodejs.org',
      );
    }
    throw Exception(
      'Node.js no está instalado. Instálalo desde https://nodejs.org '
      '(versión 20 o superior).',
    );
  }
}
