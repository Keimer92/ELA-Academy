import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ela_academy/app.dart';

void main() {
  testWidgets('App builds under ProviderScope', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: ElaAcademyApp()));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(ElaAcademyApp), findsOneWidget);
  });
}
