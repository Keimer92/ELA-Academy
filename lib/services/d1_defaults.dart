/// Conexión por defecto a la instancia kit-d1 del proyecto
/// (`Kit-D1/worker/instances/ela-academy-flutter`).
///
/// La app se distribuye solo a la escuela dueña del tenant, así que lleva la
/// clave del tenant para no pedirla nunca. Sigue siendo una credencial
/// extraíble del binario: si el APK/exe se filtra, revócala en el KV
/// `SCHOOL_ROUTING` del worker y emite otra con
/// `node generate-key.mjs --dir <instancia> --nueva`.
///
/// Una instalación con `d1_config` propio (archivo `.key` importado o entrada
/// manual) tiene prioridad sobre estos valores.
class D1Defaults {
  static const String workerUrl =
      'https://ela-academy-flutter.pedroluisnfc.workers.dev';

  static const String schoolKey = 'ela_65b5c0c4394435b5a3';

  static bool get isComplete => workerUrl.isNotEmpty && schoolKey.isNotEmpty;
}
