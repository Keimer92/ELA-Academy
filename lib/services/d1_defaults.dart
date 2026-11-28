/// Conexión por defecto a la instancia kit-d1 del proyecto
/// (`Kit-D1/worker/instances/ela-academy-flutter`).
///
/// Solo la URL del worker vive aquí: es pública. La **clave de sincronización
/// nunca se compila** — llega al dispositivo por archivo `.key`, entrada manual
/// o `--dart-define=D1_SCHOOL_KEY`, y se guarda en la tabla local `d1_config`
/// (ver `D1Config` en `d1_sync.dart`).
class D1Defaults {
  static const String workerUrl =
      'https://ela-academy-flutter.pedroluisnfc.workers.dev';

  /// No rellenar: sería una credencial extraíble del binario. Se deja vacío a
  /// propósito y `D1Config` cae a `d1_config` / `--dart-define`.
  static const String schoolKey = '';

  static bool get isComplete => workerUrl.isNotEmpty && schoolKey.isNotEmpty;
}
