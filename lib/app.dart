import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database/database.dart' show kAppName;
import 'database/database_provider.dart';
import 'router/app_router.dart' show appRouterProvider;
import 'services/auth_provider.dart';
import 'services/sync_provider.dart';
import 'ui/themes/app_theme.dart';
import 'ui/themes/theme_provider.dart';

class ElaAcademyApp extends ConsumerWidget {
  const ElaAcademyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final activeTheme = ref.watch(activeThemeProvider);
    final dbInit = ref.watch(databaseProvider);
    final authInit = ref.watch(authInitProvider);

    return dbInit.when(
      loading: () => _loadingApp(activeTheme, themeMode, 'Inicializando base de datos...'),
      error: (e, _) => _errorApp('Error de base de datos: $e'),
      data: (_) => authInit.when(
        loading: () => _loadingApp(activeTheme, themeMode, 'Inicializando autenticación...'),
        error: (e, _) => _errorApp('Error de inicio: $e'),
        data: (_) {
          ref.read(hideSyncIconInitProvider);
          ref.read(syncStateProvider);
          return ref.watch(themeInitProvider).when(
            loading: () => _loadingApp(activeTheme, themeMode, 'Cargando tema...'),
            error: (_, _) => MaterialApp.router(
              title: kAppName,
              debugShowCheckedModeBanner: false,
              routerConfig: ref.watch(appRouterProvider),
              theme: activeTheme.lightTheme,
              darkTheme: activeTheme.darkTheme,
              themeMode: themeMode,
            ),
            data: (_) => MaterialApp.router(
              title: kAppName,
              debugShowCheckedModeBanner: false,
              routerConfig: ref.watch(appRouterProvider),
              theme: activeTheme.lightTheme,
              darkTheme: activeTheme.darkTheme,
              themeMode: themeMode,
            ),
          );
        },
      ),
    );
  }

  Widget _loadingApp(AppTheme theme, ThemeMode mode, String msg) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: theme.lightTheme,
      darkTheme: theme.darkTheme,
      themeMode: mode,
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(msg),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorApp(String msg) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: Center(child: Text(msg))),
    );
  }
}
