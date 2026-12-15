import 'package:material_ui/material_ui.dart';

import '../design/app_empty_state.dart';

class PlaceholderPage extends StatelessWidget {
  final String title;
  const PlaceholderPage({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppEmptyState(
        icon: Icons.construction_rounded,
        title: title,
        message: 'Esta sección todavía no está disponible.',
      ),
    );
  }
}
