import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../design/sidebar_effect.dart';
import 'app_theme.dart';

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

final activeThemeProvider = StateProvider<AppTheme>((ref) => AppTheme.allThemes.first);

ThemeMode parseThemeMode(String? value) {
  switch (value) {
    case 'dark':
      return ThemeMode.dark;
    case 'light':
      return ThemeMode.light;
    default:
      return ThemeMode.system;
  }
}

final themeInitProvider = FutureProvider<void>((ref) async {
  final theme = AppTheme.fromId(await getSetting('theme'));
  final mode = parseThemeMode(await getSetting('theme_mode'));
  final sidebarEffect = await loadSidebarEffectSettings();

  ref.read(activeThemeProvider.notifier).state = theme;
  ref.read(themeModeProvider.notifier).state = mode;
  ref.read(sidebarEffectProvider.notifier).state = sidebarEffect;
});
