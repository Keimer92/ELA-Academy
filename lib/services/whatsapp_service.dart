import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  String? _hostPath;

  Stream<WhatsappStatus> get statusStream => _statusController.stream;
  WhatsappStatus get lastStatus => _lastStatus;

  bool get isRunning => _process != null;

  Future<void> init() async {
    if (_hostPath != null) return;
    await _migrateLegacyAuthDir();
    // Solo hay motor nativo: se lanza whatsapp-host (whatsapp-host.exe en
    // Windows), que lleva whatsmeow dentro. Busca primero el kit canónico de
    // Compass (dev) y luego las copias que viajan con el build.
    final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll('\\', '/');
    _hostPath = await _resolveHost(exeDir, _canonicalEngine());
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

  /// Localiza el sidecar del motor. Primero el kit canónico (dev, sin copia en
  /// el proyecto) y después las copias que viajan con el build.
  Future<String?> _resolveHost(String exeDir, String? canonical) async {
    final hostName = _hostName;
    final candidates = <String>[
      if (canonical != null) '$canonical/host/$hostName',
      '${Directory.current.path}/whatsapp_engine/$hostName',
      '$exeDir/whatsapp_engine/$hostName',
      '${(await appDataDirectory()).path}/whatsapp_engine/$hostName',
      '${(await getApplicationDocumentsDirectory()).path}/whatsapp_engine/$hostName',
    ];
    for (final p in candidates) {
      final normal = p.replaceAll('\\', '/');
      if (await File(normal).exists()) return normal;
    }
    return null;
  }

  /// Nombre del sidecar nativo según la plataforma.
  String get _hostName => Platform.isWindows ? 'whatsapp-host.exe' : 'whatsapp-host';

  /// Kit canónico de Compass (`Kit Whatsapp` de la instalación). Devuelve null
  /// si la variable no está definida, que es el caso de un release instalado
  /// en otra máquina.
  static String? _canonicalEngine() {
    final raw = Platform.environment['COMPASS_WHATSAPP_ENGINE']?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw.replaceAll('\\', '/');
  }

  /// Hay motor para esta plataforma: en Windows el release siempre lo trae;
  /// en Linux/macOS solo si el sidecar está presente.
  bool get supported {
    if (kIsWeb) return false;
    if (Platform.isWindows) return true;
    return _hostPath != null;
  }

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

  void _setStatus(WhatsappStatus s) {
    _lastStatus = s;
    _statusController.add(s);
  }

  Future<void> start() async {
    if (_starting || _process != null) {
      _setStatus(_lastStatus);
      return;
    }

    if (_hostPath == null) await init();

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

    if (_hostPath == null) await init();
    final host = _hostPath;
    if (host == null) {
      _setStatus(
        WhatsappStatus(
          status: 'error',
          message: 'No se encontró $_hostName (motor de WhatsApp).',
        ),
      );
      _starting = false;
      await Future.delayed(const Duration(seconds: 3));
      if (!_loggingOut) _runEngine();
      return;
    }

    // El sidecar lleva el motor nativo dentro y reenvía el protocolo.
    await _spawn(
      host,
      [
        '--app', 'ELA Academy',
        '--data-dir', dir.path,
        '--auth-dir', authDir,
      ],
      dir.path,
    );
  }

  /// Lanza el sidecar del motor y conecta sus streams.
  Future<void> _spawn(String exe, List<String> args, String workDir) async {
    try {
      _process = await Process.start(
        exe,
        args,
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

    _process!.exitCode.then((_) async {
      _process = null;
      if (_loggingOut) return;
      _setStatus(
        const WhatsappStatus(status: 'connecting', message: 'Reiniciando motor...'),
      );
      // Espera antes de reintentar: si el sidecar sale al instante (p. ej.
      // otra instancia tiene la sesión bloqueada) no se cae en un bucle.
      await Future.delayed(const Duration(seconds: 3));
      if (!_loggingOut) _runEngine();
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
    final proc = _process;
    _process = null;
    if (proc != null) {
      // Pide al motor que desvincule en el servidor y borre su sesión; espera
      // su salida con un timeout corto y, si no responde, lo mata.
      try {
        proc.stdin.writeln(jsonEncode({'type': 'logout'}));
        await proc.stdin.flush();
        await proc.stdin.close();
      } catch (_) {}
      try {
        await proc.exitCode.timeout(const Duration(seconds: 6));
      } catch (_) {
        proc.kill();
        try {
          await proc.exitCode.timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
    }
    final dir = await appDataDirectory();
    final authDir = Directory('${dir.path}/whatsapp_auth');
    // En Windows los archivos de SQLite pueden seguir bloqueados un instante
    // tras cerrar el motor: reintenta para no dejar la sesión vieja.
    for (var i = 0; i < 12; i++) {
      try {
        if (await authDir.exists()) {
          await authDir.delete(recursive: true);
        }
        break;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 150));
      }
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
}


/// En Android no hay motor nativo: abre la app de WhatsApp con el mensaje del
/// recibo prellenado (el usuario solo pulsa Enviar). Devuelve false si no se
/// pudo abrir.
Future<bool> openWhatsappChat(String phone, String message) async {
  if (!Platform.isAndroid) return false;
  try {
    const channel = MethodChannel('ela_academy/files');
    final ok = await channel.invokeMethod<bool>('openWhatsapp', {
      'number': phone.replaceAll(RegExp(r'[^0-9]'), ''),
      'text': message,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}


/// Comparte una imagen de recibo con WhatsApp en Android (imagen + caption).
Future<bool> shareWhatsappImage(String imagePath, String message, {String? phone}) async {
  if (!Platform.isAndroid) return false;
  try {
    const channel = MethodChannel('ela_academy/files');
    final ok = await channel.invokeMethod<bool>('shareWhatsappImage', {
      'path': imagePath,
      'text': message,
      'number': phone == null ? '' : phone.replaceAll(RegExp(r'[^0-9]'), ''),
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}
