/// Conexión embebida a la instancia kit-d1 del proyecto
/// (`Kit-D1/worker/instances/ela-academy-flutter`).
///
/// Se usan como valores por defecto para que la app sincronice sin pedir
/// nada al usuario. Un `--dart-define` o un valor guardado en `settings`
/// sigue teniendo prioridad.
class D1Defaults {
  static const String workerUrl =
      'https://ela-academy-flutter.pedroluisnfc.workers.dev';

  static const String schoolKey = '';

  static bool get isComplete => workerUrl.isNotEmpty && schoolKey.isNotEmpty;
}
