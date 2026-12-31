import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'database/database.dart' show kAppName;
import 'database/database_provider.dart';
import 'router/app_router.dart' show appRouterProvider;
import 'services/analytics.dart';
import 'services/auth_provider.dart';
import 'services/error_reporting.dart';
import 'services/sync_provider.dart';
import 'ui/components/debug_density_overlay.dart';
import 'ui/themes/app_theme.dart';
import 'ui/themes/theme_provider.dart';

/// La app es en español: se fuerza el locale para que también los widgets de
/// Material (calendario, botones, tooltips) salgan en español aunque el
/// sistema operativo esté en otro idioma.
const Locale _kLocale = Locale('es');
const List<Locale> _kSupportedLocales = [Locale('es'), Locale('en')];
const List<LocalizationsDelegate<dynamic>> _kLocalizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

class ElaAcademyApp extends ConsumerWidget {
  const ElaAcademyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final activeTheme = ref.watch(activeThemeProvider);
    final dbInit = ref.watch(databaseProvider);
    final authInit = ref.watch(authInitProvider);

    ref.listen(authStateProvider, (_, next) {
      ErrorReporting.setUser(
        id: next?.id,
        username: next?.username,
        role: next?.role,
      );
      Analytics.setUser(
        id: next?.id,
        syncId: next?.syncId,
        username: next?.username,
        role: next?.role,
      );
    });
    final initialAuth = ref.read(authStateProvider);
    // Sin sesión todavía no se reinicia nada: `authInitProvider` puede estar
    // restaurándola.
    if (initialAuth != null) {
      Analytics.setUser(
        id: initialAuth.id,
        syncId: initialAuth.syncId,
        username: initialAuth.username,
        role: initialAuth.role,
      );
    }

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
              locale: _kLocale,
              supportedLocales: _kSupportedLocales,
              localizationsDelegates: _kLocalizationsDelegates,
            ),
            data: (_) => MaterialApp.router(
              title: kAppName,
              debugShowCheckedModeBanner: false,
              routerConfig: ref.watch(appRouterProvider),
              theme: activeTheme.lightTheme,
              darkTheme: activeTheme.darkTheme,
              themeMode: themeMode,
              locale: _kLocale,
              supportedLocales: _kSupportedLocales,
              localizationsDelegates: _kLocalizationsDelegates,
              builder: (context, child) =>
                  DebugDensityOverlay(child: child ?? const SizedBox.shrink()),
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
      locale: _kLocale,
      supportedLocales: _kSupportedLocales,
      localizationsDelegates: _kLocalizationsDelegates,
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
      locale: _kLocale,
      supportedLocales: _kSupportedLocales,
      localizationsDelegates: _kLocalizationsDelegates,
      home: Scaffold(body: Center(child: Text(msg))),
    );
  }
}
