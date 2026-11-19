import 'package:flutter_test/flutter_test.dart';

import 'package:ela_academy/app.dart';

void main() {
  testWidgets('App loads and shows title', (WidgetTester tester) async {
    await tester.pumpWidget(const ElaAcademyApp());
    expect(find.text('ELA Academy'), findsWidgets);
  });
}
