import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:ela_academy/main.dart' as app;

/// Prueba de humo de la app real en el escritorio (Windows/Linux): arranca la
/// base de datos y la autenticación, muestra la bienvenida o el login y, si
/// aparece la bienvenida, navega hasta el inicio de sesión.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('la app arranca y llega al inicio de sesión', (tester) async {
    app.main();

    final loginButton = find.text('Ir al inicio de sesión');
    final loginTitle = find.text('Bienvenido');
    var ready = false;
    for (var i = 0; i < 240 && !ready; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      ready = loginButton.evaluate().isNotEmpty || loginTitle.evaluate().isNotEmpty;
    }
    expect(
      ready,
      isTrue,
      reason: 'La app no mostró la bienvenida ni el login en el tiempo esperado',
    );
    expect(tester.takeException(), isNull);

    if (loginButton.evaluate().isNotEmpty) {
      await tester.tap(loginButton.first);
      for (var i = 0; i < 60 && loginTitle.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    expect(loginTitle, findsOneWidget);
    expect(find.text('Usuario'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
