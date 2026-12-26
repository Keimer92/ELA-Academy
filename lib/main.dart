import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'services/error_reporting.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ErrorReporting.init(
    appRunner: () => runApp(
      const ProviderScope(
        child: ElaAcademyApp(),
      ),
    ),
  );
}
