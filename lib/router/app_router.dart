import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../database/database.dart';
import '../services/analytics.dart';
import '../services/app_version.dart';
import '../services/auth_provider.dart';
import '../services/auth_service.dart';
import '../services/avatar_store.dart';
import '../services/sync_provider.dart';
import '../services/update_service.dart';
import '../services/whatsapp_provider.dart';
import '../services/welcome_store.dart';
import '../ui/components/brand_icons.dart';
import '../ui/components/receipt_template.dart';
import '../ui/components/sync_history_dialog.dart';
import '../ui/components/update_dialog.dart';
import '../ui/design/app_nav.dart';
import '../ui/design/app_snack.dart';
import '../ui/design/app_tokens.dart';
import '../ui/design/sidebar_effect.dart';
import '../ui/themes/app_theme.dart';
import '../ui/themes/theme_provider.dart';
import '../ui/pages/attendance_page.dart';
import '../ui/pages/first_time_setup_page.dart';
import '../ui/pages/general_page.dart';
import '../ui/pages/grades_page.dart';
import '../ui/pages/home_page.dart';
import '../ui/pages/info_page.dart';
import '../ui/pages/levels_courses_page.dart';
import '../ui/pages/login_page.dart';
import '../ui/pages/payments_page.dart';
import '../ui/pages/students_page.dart';
import '../ui/pages/cloud_setup_page.dart';
import '../ui/pages/members_page.dart';
import '../ui/pages/welcome_page.dart';
import '../ui/components/whatsapp_topbar_button.dart';
import '../ui/design/app_icons.dart';

class _NavDest {
  final IconData icon;
  final IconData selectedIcon;
  final String iconAsset;
  final String label;
  final String route;
  final String? pageKey;
  final int branchIndex;
  const _NavDest(this.icon, this.selectedIcon, this.iconAsset, this.label, this.route, this.pageKey, this.branchIndex);
}

const _allDests = <_NavDest>[
  _NavDest(Icons.home_outlined, Icons.home, 'assets/icons/color/home.webp', 'Inicio', '/', null, 0),
  _NavDest(Icons.payments_outlined, Icons.payments, 'assets/icons/color/payments.webp', 'Pagos', '/payments', 'payments', 1),
  _NavDest(Icons.calendar_month_outlined, Icons.calendar_month, 'assets/icons/color/attendance.webp', 'Asistencia', '/attendance', 'attendance', 2),
  _NavDest(Icons.grade_outlined, Icons.grade, 'assets/icons/color/grades.webp', 'Notas', '/grades', 'grades', 3),
  _NavDest(Icons.people_outline, Icons.people, 'assets/icons/color/students.webp', 'Estudiantes', '/students', 'students', 4),
  _NavDest(Icons.people_alt_outlined, Icons.people_alt, 'assets/icons/color/members.webp', 'Miembros', '/members', 'members', 5),
  _NavDest(Icons.layers_outlined, Icons.layers, 'assets/icons/color/levels.webp', 'Niveles y Cursos', '/levels', 'levels', 6),
  _NavDest(Icons.settings_outlined, Icons.settings, 'assets/icons/color/settings.webp', 'Configuración', '/settings', 'settings', 7),
  _NavDest(Icons.info_outline, Icons.info, 'assets/icons/color/info.webp', 'Información', '/info', null, 8),
];

class _RouterNotifier extends ChangeNotifier {
  AuthUser? authUser;

  /// Diferencia el arranque (sin sesión guardada → bienvenida) de un cierre
  /// de sesión explícito (→ login directo).
  bool closedByUser = false;

  void markLoggedOut() => closedByUser = true;

  void updateAuth(AuthUser? user) {
    authUser = user;
    if (user != null) closedByUser = false;
    notifyListeners();
  }
}

final _routerNotifier = _RouterNotifier();
final _analyticsObserver = PosthogObserver();

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _routerNotifier;
  // Al cambiar de sesión (otro usuario, rol o profesor asociado) se recrea el
  // router completo: así se descartan las páginas que quedaron montadas con
  // los datos del usuario anterior (p. ej. un admin que pasa a Staff seguía
  // viendo profesores/estudiantes de todos). Cambiar solo el nombre o permisos no
  // recrea el router para no perder la pantalla actual.
  ref.watch(authStateProvider.select(
    (u) => '${u?.id}|${u?.role}|${u?.teacherId}',
  ));
  notifier.authUser = ref.read(authStateProvider);
  ref.listen(authStateProvider, (_, user) {
    notifier.updateAuth(user);
  });

  final router = GoRouter(
    navigatorKey: appNavigatorKey,
    refreshListenable: notifier,
    initialLocation: '/welcome',
    observers: [if (Analytics.isEnabled) _analyticsObserver],
    redirect: (context, state) {
      final authUser = notifier.authUser;
      final uri = state.uri.toString();
      final publicRoutes = ['/welcome', '/login', '/setup', '/cloud-setup'];
      if (publicRoutes.contains(uri)) {
        if (authUser != null && uri == '/login') return '/';
        // Con sesión iniciada no se muestra la bienvenida: se va directo al
        // inicio, que es donde el usuario ya estaba antes de cerrar la app.
        if (authUser != null && uri == '/welcome') return '/';
        // La bienvenida es solo de la primera vez: ya vista, cualquier visita
        // a esa ruta cae en el login.
        if (authUser == null && uri == '/welcome' && WelcomeStore.seen) {
          return '/login';
        }
        if (authUser == null && notifier.closedByUser && uri == '/welcome') {
          return '/login';
        }
        return null;
      }

      if (authUser == null) {
        if (notifier.closedByUser || WelcomeStore.seen) return '/login';
        return '/welcome';
      }

      final basePath = '/${uri.split('/').where((s) => s.isNotEmpty).firstOrNull ?? ''}';
      final dest = _allDests.where((d) => d.route == basePath).firstOrNull;
      if (dest != null && dest.pageKey != null && !authUser.hasPageAccess(dest.pageKey!)) {
        return '/';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/setup',
        name: 'setup',
        builder: (_, _) => const FirstTimeSetupPage(),
      ),
      GoRoute(
        path: '/cloud-setup',
        name: 'cloud_setup',
        builder: (_, _) => const CloudSetupPage(),
      ),
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (_, _) => const WelcomePage(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (_, _) => const LoginPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', name: 'home', builder: (_, _) => const HomePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/payments', name: 'payments', builder: (_, state) => PaymentsPage(initialMode: state.uri.queryParameters['mode']))]),
          StatefulShellBranch(routes: [GoRoute(path: '/attendance', name: 'attendance', builder: (_, _) => const AttendancePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/grades', name: 'grades', builder: (_, _) => const GradesPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/students', name: 'students', builder: (_, _) => const StudentsPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/members', name: 'members', builder: (_, _) => const MembersPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/levels', name: 'levels', builder: (_, _) => const LevelsCoursesPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/settings', name: 'settings', builder: (_, _) => const GeneralPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/info', name: 'info', builder: (_, _) => const InfoPage())]),
        ],
      ),
    ],
  );
  ref.onDispose(() => Future.microtask(router.dispose));
  return router;
});

class AppShell extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  const AppShell({super.key, required this.navigationShell});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _userBtnKey = GlobalKey<State>();
  final _logoutSentinel = Object();
  List<Map<String, dynamic>> _allUsers = [];
  Timer? _updateTimer;
  Timer? _authRefreshTimer;
  bool _checkingUpdate = false;
  StreamSubscription<String>? _waReceiptSub;

  /// La comprobación automática al arrancar se programa una sola vez por
  /// ejecución de la app, aunque el shell se reconstruya.
  static bool _startupUpdateCheckScheduled = false;

  /// Etiqueta de versión (nombre + build) leída de `pubspec.yaml`.
  late final Future<String> _versionLabel = AppVersion.loadLabel();

  @override
  void initState() {
    super.initState();
    _trackTabScreen();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReceiptRenderer.init(Overlay.of(context));
    });
    // Comprobación silenciosa al arrancar: se retrasa para no competir con la
    // carga inicial ni interrumpir al usuario en el primer segundo.
    if (!_startupUpdateCheckScheduled) {
      _startupUpdateCheckScheduled = true;
      _updateTimer = Timer(const Duration(seconds: 4), _checkUpdatesOnStart);
    }
    dataChangeCallbacks.add(_onDataChanged);
    _waReceiptSub = ref
        .read(whatsAppStateProvider.notifier)
        .receiptSentStream
        .listen((studentName) {
      final snackCtx = appNavigatorKey.currentContext;
      if (snackCtx == null || !snackCtx.mounted) return;
      AppSnack.success(
        snackCtx,
        'Recibo enviado por WhatsApp a $studentName',
      );
    });
  }

  /// Si la fila del usuario de la sesión cambia en la base (por ejemplo al
  /// recibir del servidor un cambio de nombre de usuario hecho en otro equipo),
  /// `authStateProvider` se queda con el valor cargado al iniciar sesión y la
  /// barra superior seguiría mostrando el nombre y el avatar viejos. Se relee
  /// la sesión cuando cambian los datos.
  void _onDataChanged() {
    _authRefreshTimer?.cancel();
    _authRefreshTimer = Timer(const Duration(milliseconds: 350), _refreshAuthUser);
  }

  Future<void> _refreshAuthUser() async {
    if (!mounted) return;
    final current = ref.read(authStateProvider);
    if (current == null) return;
    final fresh = await checkAuth();
    if (!mounted) return;
    if (fresh == null) {
      ref.read(authStateProvider.notifier).state = null;
      return;
    }
    final changed = fresh.id != current.id ||
        fresh.username != current.username ||
        fresh.role != current.role ||
        fresh.teacherId != current.teacherId ||
        fresh.permissions.join(',') != current.permissions.join(',');
    if (!changed) return;
    ref.read(authStateProvider.notifier).state = fresh;
    await storeAuth(fresh.id, fresh.username, fresh.role);
  }

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationShell.currentIndex !=
        widget.navigationShell.currentIndex) {
      _trackTabScreen();
    }
  }

  /// Las pestañas del shell no pasan por `PosthogObserver` al volver a ellas.
  void _trackTabScreen() {
    final dest = _allDests
        .where((d) => d.branchIndex == widget.navigationShell.currentIndex)
        .firstOrNull;
    if (dest != null && Analytics.isEnabled) {
      Posthog().screen(screenName: dest.route);
    }
  }

  Future<void> _checkUpdatesOnStart() async {
    if (!mounted) return;
    final result = await UpdateService.check();
    if (!mounted) return;
    if (result.status == UpdateStatus.available &&
        !UpdateService.isPostponed(result.info)) {
      await showUpdateDialog(context, result);
    }
  }

  Future<void> _checkUpdatesManually() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final result = await UpdateService.check(force: true);
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (result.status == UpdateStatus.error) {
      AppSnack.error(context, result.error ?? 'No se pudo comprobar la actualización.');
      return;
    }
    if (result.status == UpdateStatus.upToDate) {
      await showUpToDateDialog(
        context,
        versionLabel: '${result.currentVersion} (${result.currentBuild})',
      );
      return;
    }
    await showUpdateDialog(context, result);
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _authRefreshTimer?.cancel();
    _waReceiptSub?.cancel();
    dataChangeCallbacks.remove(_onDataChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = ref.watch(authStateProvider);
    final sidebarEffect = ref.watch(sidebarEffectProvider);

    final navDests = _allDests.where((d) =>
      d.pageKey == null || (currentUser != null && currentUser.hasPageAccess(d.pageKey!))
    ).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return _buildMobileLayout(theme, currentUser, navDests, sidebarEffect);
        }
        return _buildDesktopLayout(
          theme,
          currentUser,
          navDests,
          constraints.maxHeight,
          sidebarEffect,
        );
      },
    );
  }

  Widget _buildDesktopLayout(
    ThemeData theme,
    AuthUser? currentUser,
    List<_NavDest> navDests,
    double maxHeight,
    SidebarEffectSettings sidebarEffect,
  ) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final navSel = navDests.indexWhere((d) => d.branchIndex == widget.navigationShell.currentIndex);
    final showLabels = maxHeight >= AppNavStyle.standard.showLabelsFromHeight;
    final focusFraction = navSel < 0
        ? 0.25
        : ((96 + navSel * 58 + 28) / maxHeight).clamp(0.08, 0.92);

    // Mismo lenguaje visual que los modales: superficie tonal, borde tenue,
    // degradado suave del acento y sombra proyectada sobre el fondo.
    final rail = Container(
      width: AppNavStyle.standard.railWidth,
      decoration: BoxDecoration(
        color: cs.surface,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              cs.primary.withValues(alpha: isDark ? 0.12 : 0.07),
              cs.surface,
            ),
            cs.surface,
            Color.alphaBlend(
              cs.tertiary.withValues(alpha: isDark ? 0.08 : 0.05),
              cs.surface,
            ),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(24)),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
            blurRadius: 30,
            offset: const Offset(8, 0),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(24)),
        child: Stack(
          children: [
            // Efecto decorativo de fondo configurable desde Configuración.
            Positioned.fill(
              child: IgnorePointer(
                child: SidebarEffectBackground(
                  settings: sidebarEffect,
                  focusFraction: focusFraction,
                ),
              ),
            ),
            SafeArea(
              right: false,
              child: Column(
                children: [
                  const SizedBox(height: AppSpace.sm),
                  Tooltip(
                    message: kAppName,
                    child: const AppBrandMark(size: 40, iconSize: 22),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Divider(
                    height: AppSpace.lg,
                    indent: AppSpace.lg,
                    endIndent: AppSpace.lg,
                    color: theme.dividerColor,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: _buildRailItems(
                        navDests,
                        navSel,
                        showLabels,
                        sidebarEffect.activeStyle,
                        sidebarEffect.slideIndicator,
                      ),
                    ),
                  ),
                  _buildRailUser(currentUser, cs),
                  _buildRailVersion(cs),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(left: AppNavStyle.standard.railWidth),
              child: Column(
                children: [
                  _buildTopbar(theme, currentUser),
                  Expanded(child: widget.navigationShell),
                ],
              ),
            ),
          ),
          // El rail se pinta encima del contenido para que su sombra caiga
          // sobre el fondo y la barra superior, como en los modales.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: AppNavStyle.standard.railWidth,
            child: rail,
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(
    ThemeData theme,
    AuthUser? currentUser,
    List<_NavDest> navDests,
    SidebarEffectSettings sidebarEffect,
  ) {
    final cs = theme.colorScheme;
    final current = _allDests
        .where((d) => d.branchIndex == widget.navigationShell.currentIndex)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          current?.label ?? 'Inicio',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        actions: [
          _buildThemeButton(theme),
          const SizedBox(width: 8),
          _buildSyncIndicator(compact: true),
          const SizedBox(width: 8),
          if (currentUser != null)
            GestureDetector(
              key: _userBtnKey,
              onTap: () => _openUserMenu(context, currentUser),
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _buildAvatar(
                  username: currentUser.username,
                  size: 38,
                ),
              ),
            )
          else
            const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primary.withValues(alpha: 0.5),
                  cs.primary.withValues(alpha: 0.05),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ),
      drawer: Drawer(
        width: AppNavStyle.standard.drawerWidth,
        backgroundColor: cs.surface,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(26)),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.horizontal(right: Radius.circular(26)),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: SidebarEffectBackground(
                    settings: sidebarEffect,
                    focusFraction: 0.35,
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    _buildDrawerHeader(theme),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm,
                          vertical: AppSpace.sm,
                        ),
                        children: navDests.map((d) {
                          final selected =
                              widget.navigationShell.currentIndex == d.branchIndex;
                          return AppDrawerItem(
                            icon: d.icon,
                            selectedIcon: d.selectedIcon,
                            iconAsset: d.iconAsset,
                            label: d.label,
                            selected: selected,
                            activeStyle: sidebarEffect.activeStyle,
                            onTap: () {
                              Navigator.pop(context);
                              widget.navigationShell.goBranch(d.branchIndex);
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    Divider(height: 1, color: theme.dividerColor),
                    _buildDrawerFooter(theme, currentUser),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: widget.navigationShell,
      ),
    );
  }

  Widget _buildDrawerHeader(ThemeData theme) {
    final cs = theme.colorScheme;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.42) ?? cs.primary;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primary, headerEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -34,
            top: -44,
            child: IgnorePointer(
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.onPrimary.withValues(alpha: 0.08),
                ),
              ),
            ),
          ),
          Positioned(
            right: 56,
            bottom: -52,
            child: IgnorePointer(
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.onPrimary.withValues(alpha: 0.06),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 10, 18),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: cs.onPrimary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: cs.onPrimary.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Center(
                    child: AppBrandMark(
                      size: 26,
                      iconSize: 14,
                      radius: const BorderRadius.all(Radius.circular(8)),
                      withShadow: false,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'MENÚ PRINCIPAL',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: cs.onPrimary.withValues(alpha: 0.82),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kAppName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: cs.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Material(
                  color: cs.onPrimary.withValues(alpha: 0.14),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).maybePop(),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: AppIcon(
                        Icons.close_rounded,
                        size: 18,
                        color: cs.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRailItems(
    List<_NavDest> navDests,
    int navSel,
    bool showLabels,
    NavActiveStyle activeStyle,
    bool slideIndicator,
  ) {
    final style = AppNavStyle.standard;
    final itemHeight =
        showLabels ? style.expandedItemHeight : style.collapsedItemHeight;
    final extent = itemHeight + style.itemSpacing * 2;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final styleHasSurface = activeStyle == NavActiveStyle.classic ||
        activeStyle == NavActiveStyle.gradient ||
        activeStyle == NavActiveStyle.card ||
        activeStyle == NavActiveStyle.bar;
    final useSliding = slideIndicator && styleHasSurface;
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < navDests.length; i++)
          AppRailItem(
            icon: navDests[i].icon,
            selectedIcon: navDests[i].selectedIcon,
            iconAsset: navDests[i].iconAsset,
            label: navDests[i].label,
            selected: i == navSel,
            showLabel: showLabels,
            activeStyle: activeStyle,
            showSurface: !useSliding,
            onTap: () => widget.navigationShell.goBranch(navDests[i].branchIndex),
          ),
      ],
    );
    if (!useSliding || navSel < 0) return items;
    final top = navSel * extent + style.itemSpacing;
    return Stack(
      children: [
        AnimatedPositioned(
          duration: reduceMotion ? Duration.zero : AppDurations.normal,
          curve: Curves.easeOutCubic,
          left: AppSpace.sm,
          right: AppSpace.sm,
          top: top,
          height: itemHeight,
          child: IgnorePointer(
            child: NavActiveIndicator(style: activeStyle, expanded: showLabels),
          ),
        ),
        items,
      ],
    );
  }

  /// Pill del usuario (solo el nombre) con efecto glow. La usan tanto el rail
  /// de escritorio como el pie del drawer de Android.
  Widget _buildUserPill(AuthUser user, ColorScheme cs) {
    final name = user.username;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: name,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: () => _openUserMenu(context, user),
          child: AnimatedContainer(
            duration: AppDurations.fast,
            curve: Curves.easeOut,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  cs.primary.withValues(alpha: isDark ? 0.24 : 0.16),
                  cs.tertiary.withValues(alpha: isDark ? 0.16 : 0.10),
                ],
              ),
              border: Border.all(
                color: cs.primary.withValues(alpha: isDark ? 0.45 : 0.30),
              ),
              boxShadow: [
                BoxShadow(
                  color: cs.primary.withValues(alpha: isDark ? 0.45 : 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 2),
                ),
                BoxShadow(
                  color: cs.tertiary.withValues(alpha: isDark ? 0.22 : 0.14),
                  blurRadius: 24,
                ),
              ],
            ),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: cs.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRailUser(AuthUser? currentUser, ColorScheme cs) {
    if (currentUser == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, AppSpace.xs),
      child: _buildUserPill(currentUser, cs),
    );
  }

  Widget _buildRailVersion(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, AppSpace.md),
      child: FutureBuilder<String>(
        future: _versionLabel,
        builder: (context, snap) {
          final version = snap.data ?? '';
          if (version.isEmpty) return const SizedBox.shrink();
          return Tooltip(
            message: 'Buscar actualizaciones',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _checkingUpdate ? null : _checkUpdatesManually,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_checkingUpdate)
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: cs.primary,
                          ),
                        )
                      else
                        AppIcon(Icons.verified_outlined, size: 11, color: cs.primary),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          'v$version',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDrawerFooter(ThemeData theme, AuthUser? currentUser) {
    final cs = theme.colorScheme;
    final username = currentUser?.username ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.md,
        AppSpace.md,
        AppSpace.lg,
      ),
      child: FutureBuilder<String>(
        future: _versionLabel,
        builder: (context, snap) {
          final version = snap.data ?? '';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: 'Buscar actualizaciones',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _checkingUpdate
                        ? null
                        : () {
                            // Cerrar el drawer primero para que el aviso/diálogo
                            // aparezca delante y no detrás del menú.
                            Navigator.of(context).pop();
                            _checkUpdatesManually();
                          },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            cs.primaryContainer,
                            cs.primaryContainer.withValues(alpha: 0.55),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                              Icons.verified_outlined,
                              size: 20,
                              color: cs.primary,
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  version.isEmpty ? 'Versión' : 'Versión $version',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                                Text(
                                  'Buscar actualizaciones',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (_checkingUpdate)
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: cs.primary,
                              ),
                            )
                          else
                            AppIcon(
                              Icons.refresh_rounded,
                              size: 16,
                              color: cs.primary,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (currentUser != null)
                _buildUserPill(currentUser, cs)
              else if (username.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text(
                    username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildThemeButton(ThemeData theme) {
    final accent = ref.read(activeThemeProvider);
    return Tooltip(
      message: 'Apariencia',
      child: InkWell(
        onTap: _showThemePicker,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: AppIcon(Icons.palette_outlined, size: 24, color: accent.light),
      ),
    );
  }

  Widget _buildAvatar({
    required String username,
    required double size,
    bool large = false,
  }) {
    final initial = username.trim().isEmpty ? 'U' : username.trim()[0].toUpperCase();
    return ValueListenableBuilder<int>(
      valueListenable: AvatarStore.revision,
      builder: (context, _, _) {
        final asset = AvatarStore.of(username);
        final fallback = Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: large
                  ? [const Color(0xFF60a5fa), const Color(0xFFa78bfa)]
                  : [const Color(0xFF93c5fd), const Color(0xFFc4b5fd)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: size * 0.15,
                offset: Offset(0, size * 0.06),
              ),
            ],
          ),
          child: Center(
            child: Text(
              initial,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: size * 0.42,
                color: Colors.white,
              ),
            ),
          ),
        );
        if (asset == null) return fallback;
        return ClipOval(
          child: Image.asset(
            asset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }

  Widget _buildSyncIndicator({bool compact = false}) {
    return Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(syncStateProvider);
        final hide = ref.watch(hideSyncIconProvider);
        if (hide) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final colors = AppColors.of(context);

        final Color color;
        final String label;
        if (s.syncing) {
          color = theme.colorScheme.primary;
          label = 'Sincronizando';
        } else if (s.lastError != null) {
          color = colors.danger;
          label = 'Error de sync';
        } else if (!s.realtime) {
          color = colors.neutral;
          label = 'Sin conexión';
        } else if (s.pending) {
          color = colors.warning;
          label = 'Cambios pendientes';
        } else {
          color = colors.success;
          label = 'Al día';
        }

        return Tooltip(
          message: s.lastError ?? '$label · Clic para ver el historial',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              onTap: () => showSyncHistoryDialog(context),
              onLongPress: s.syncing
                  ? null
                  : () => ref.read(syncStateProvider.notifier).syncNow(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 30,
                padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(color: color.withValues(alpha: 0.30)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const CloudflareIcon(size: 16, color: kCloudflareOrange),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(color: theme.colorScheme.surface, width: 1.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 7),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                      if (s.syncing) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(strokeWidth: 1.8, color: color),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildWhatsappButton() {
    return const WhatsAppTopbarButton();
  }

  Widget _buildTopbar(ThemeData theme, AuthUser? currentUser) {
    final cs = theme.colorScheme;
    final current = _allDests
        .where((d) => d.branchIndex == widget.navigationShell.currentIndex)
        .firstOrNull;

    return Container(
      color: cs.surface,
      child: Column(
        children: [
          SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'ELA ACADEMY',
                          style: TextStyle(
                            fontSize: 9.5,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w700,
                            color: cs.primary.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          current?.label ?? 'Inicio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildThemeButton(theme),
                  const SizedBox(width: AppSpace.sm),
                  _buildSyncIndicator(),
                  const SizedBox(width: AppSpace.sm),
                  // El botón consulta pagos recientes: Staff no debe verlos.
                  // WhatsApp solo está disponible en escritorio (sidecar nativo).
                  if (!Platform.isAndroid &&
                      currentUser?.hasPageAccess('payments') == true) ...[
                    _buildWhatsappButton(),
                    const SizedBox(width: AppSpace.sm),
                  ],
                  const SizedBox(width: AppSpace.xs),
                  if (currentUser != null)
                    _buildUserChip(theme, currentUser),
                ],
              ),
            ),
          ),
          Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primary.withValues(alpha: 0.5),
                  cs.primary.withValues(alpha: 0.05),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserChip(ThemeData theme, AuthUser currentUser) {
    final cs = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: _userBtnKey,
        onTap: () => _openUserMenu(context, currentUser),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildAvatar(username: currentUser.username, size: 30),
              const SizedBox(width: AppSpace.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  currentUser.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              const SizedBox(width: 2),
              AppIcon(Icons.keyboard_arrow_down_rounded, size: 18, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  void _openUserMenu(BuildContext context, AuthUser currentUser) async {
    try {
      final d = await getDb();
      // El selector del topbar lista todas las cuentas para poder cambiar de
      // usuario (la lista ya es visible en el login). No expone datos privados:
      // solo nombre y rol.
      final rows = d.select(
        "SELECT id, name, username, role FROM users WHERE deleted_at IS NULL ORDER BY "
        "CASE role WHEN 'Administrador' THEN 0 ELSE 1 END, name",
      );
      _allUsers = rows;
    } catch (_) {}
    if (!context.mounted) return;

    final renderBox = _userBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;

    final result = await showGeneralDialog<Object>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar menú de cuenta',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (ctx, _, _) {
        final media = MediaQuery.of(ctx);
        final panelW = (media.size.width - 24).clamp(0.0, 320.0).toDouble();
        final maxLeft = (media.size.width - panelW - 12).clamp(12.0, double.infinity).toDouble();
        final left = (offset.dx + size.width - panelW).clamp(12.0, maxLeft).toDouble();
        final top = offset.dy + size.height + 8;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: panelW,
              child: _buildUserMenuCard(ctx, currentUser, media),
            ),
          ],
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );

    if (result == _logoutSentinel) {
      _handleLogout();
    } else if (result is Map<String, dynamic> && result['id'] != currentUser.id) {
      _switchToUser(result);
    }
  }

  Widget _buildUserMenuCard(
    BuildContext ctx,
    AuthUser currentUser,
    MediaQueryData media,
  ) {
    final theme = Theme.of(ctx);
    final cs = theme.colorScheme;
    final colors = AppColors.of(ctx);
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
    final others = _allUsers.where((u) => u['id'] != currentUser.id).toList();

    Widget userRow(Map<String, dynamic> u) {
      final username = (u['username'] as String?) ?? (u['name'] as String);
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(ctx).pop(u),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                _buildAvatar(username: username, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      Text(
                        u['role'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                AppIcon(Icons.chevron_right_rounded,
                    size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabecera con degradado
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [cs.primary, headerEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cs.onPrimary.withValues(alpha: 0.65),
                        width: 1.5,
                      ),
                    ),
                    child: _buildAvatar(
                      username: currentUser.username,
                      size: 40,
                      large: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Sesión actual',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: cs.onPrimary.withValues(alpha: 0.82),
                          ),
                        ),
                        Text(
                          currentUser.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: cs.onPrimary,
                          ),
                        ),
                        Text(
                          currentUser.role,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onPrimary.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppIcon(Icons.check_rounded,
                        size: 20, color: cs.onPrimary),
                ],
              ),
            ),
            if (others.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  'CAMBIAR DE CUENTA',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: media.size.height * 0.42,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: others.map(userRow).toList(),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Column(
                children: [
                  Divider(
                    height: 12,
                    color: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(ctx).pop(_logoutSentinel),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        child: Row(
                          children: [
                            AppIcon(Icons.logout_rounded,
                                  size: 24, color: colors.danger),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Cerrar sesión',
                                style: TextStyle(
                                  color: colors.danger,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _switchToUser(Map<String, dynamic> target) async {
    final name = target['name'] as String;
    final username =
        ((target['username'] as String?) ?? (target['name'] as String)).trim();
    final newUser = await showDialog<AuthUser>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SwitchUserDialog(
        name: name,
        username: username,
        role: (target['role'] as String?) ?? '',
      ),
    );
    if (newUser == null) return;
    // `login()` del diálogo ya validó la contraseña y guardó la nueva sesión;
    // no llamar a logout() aquí o se borraría la sesión recién guardada.
    ref.read(authStateProvider.notifier).state = newUser;
    Analytics.captureAfterIdentify(
      'user_logged_in',
      properties: {'method': 'account_switch'},
    );
  }

  Future<void> _handleLogout() async {
    await logout();
    Analytics.captureAfterIdentify('user_logged_out');
    _routerNotifier.markLoggedOut();
    ref.read(authStateProvider.notifier).state = null;
  }

  void _showThemePicker() {
    ThemeMode currentMode = ref.read(themeModeProvider);
    AppTheme currentTheme = ref.read(activeThemeProvider);

    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDState) {
          final theme = Theme.of(ctx);
          final cs = theme.colorScheme;
          final isDark = theme.brightness == Brightness.dark;
          final headerEnd =
              Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
          final modeLabel = currentMode == ThemeMode.system
              ? 'Sistema'
              : currentMode == ThemeMode.dark
                  ? 'Oscuro'
                  : 'Claro';

          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 420,
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.5)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: isDark ? 0.45 : 0.18),
                      blurRadius: 30,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [cs.primary, headerEnd],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Row(
                          children: [
                            AppIcon(Icons.palette_outlined,
                                  size: 29, color: cs.onPrimary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Personalización',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.4,
                                      color: cs.onPrimary
                                          .withValues(alpha: 0.82),
                                    ),
                                  ),
                                  Text(
                                    'Apariencia',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: cs.onPrimary.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                modeLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Modo de color y acento de la aplicación',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'MODO',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<ThemeMode>(
                                showSelectedIcon: false,
                                style: SegmentedButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: ThemeMode.system,
                                    label: Text('Sistema'),
                                    icon: AppIcon(
                                        Icons.brightness_auto_outlined,
                                        size: 16),
                                  ),
                                  ButtonSegment(
                                    value: ThemeMode.light,
                                    label: Text('Claro'),
                                    icon: AppIcon(Icons.light_mode_outlined,
                                        size: 16),
                                  ),
                                  ButtonSegment(
                                    value: ThemeMode.dark,
                                    label: Text('Oscuro'),
                                    icon: AppIcon(Icons.dark_mode_outlined,
                                        size: 16),
                                  ),
                                ],
                                selected: {currentMode},
                                onSelectionChanged: (sel) async {
                                  final mode = sel.first;
                                  setDState(() => currentMode = mode);
                                  ref
                                      .read(themeModeProvider.notifier)
                                      .state = mode;
                                  final value = mode == ThemeMode.system
                                      ? 'system'
                                      : mode == ThemeMode.dark
                                          ? 'dark'
                                          : 'light';
                                  await setSetting('theme_mode', value);
                                },
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              'COLOR DE ACENTO',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            GridView.count(
                              crossAxisCount: 3,
                              shrinkWrap: true,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 2.1,
                              physics: const NeverScrollableScrollPhysics(),
                              children: AppTheme.allThemes.map((t) {
                                final isActive = t.id == currentTheme.id;
                                return InkWell(
                                  onTap: () async {
                                    setDState(() => currentTheme = t);
                                    ref
                                        .read(activeThemeProvider.notifier)
                                        .state = t;
                                    await setSetting('theme', t.id);
                                  },
                                  borderRadius: BorderRadius.circular(12),
                                  child: AnimatedContainer(
                                    duration: AppDurations.fast,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isActive
                                            ? cs.primary
                                            : cs.outlineVariant
                                                .withValues(alpha: 0.5),
                                        width: isActive ? 1.6 : 1,
                                      ),
                                      color: isActive
                                          ? cs.primaryContainer
                                              .withValues(alpha: 0.5)
                                          : cs.surfaceContainerLow,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 16,
                                          height: 16,
                                          decoration: BoxDecoration(
                                            color: t.light,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: cs.outlineVariant),
                                          ),
                                        ),
                                        const SizedBox(width: 7),
                                        Expanded(
                                          child: Text(
                                            t.label,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: isActive
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: isActive
                                                  ? cs.primary
                                                  : cs.onSurface,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (isActive)
                                          AppIcon(Icons.check_rounded,
                                              size: 15, color: cs.primary),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 18),
                            OutlinedButton(
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('Cerrar'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Diálogo moderno para cambiar de cuenta: pide la contraseña del usuario
/// destino y muestra los errores (contraseña incorrecta, vacía, etc.) dentro
/// de la misma card en lugar de cerrar y mostrar un snackbar.
class _SwitchUserDialog extends StatefulWidget {
  final String name;
  final String username;
  final String role;

  const _SwitchUserDialog({
    required this.name,
    required this.username,
    required this.role,
  });

  @override
  State<_SwitchUserDialog> createState() => _SwitchUserDialogState();
}

class _SwitchUserDialogState extends State<_SwitchUserDialog> {
  final _pwCtrl = TextEditingController();
  final _focus = FocusNode();
  // En el cambio de cuenta la contraseña se muestra visible por defecto.
  bool _obscure = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _pwCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final pw = _pwCtrl.text;
    if (pw.isEmpty) {
      setState(() => _error = 'Escribe la contraseña');
      _focus.requestFocus();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await login(widget.username, pw);
      if (!mounted) return;
      Navigator.of(context).pop(user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.danger, width: 1.4),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cabecera con degradado
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      AppIcon(Icons.switch_account_rounded,
                            size: 29, color: cs.onPrimary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Cambiar de cuenta',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                                color: cs.onPrimary.withValues(alpha: 0.82),
                              ),
                            ),
                            Text(
                              widget.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.role.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: cs.onPrimary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            widget.role,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: cs.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // Cuerpo
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Ingresa la contraseña de ${widget.username}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pwCtrl,
                        focusNode: _focus,
                        autofocus: true,
                        obscureText: _obscure,
                        enabled: !_loading,
                        onSubmitted: (_) => _submit(),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          prefixIcon:
                              const AppIcon(Icons.lock_outline_rounded, size: 19),
                          suffixIcon: IconButton(
                            tooltip: _obscure
                                ? 'Mostrar contraseña'
                                : 'Ocultar contraseña',
                            icon: AppIcon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          enabledBorder:
                              _error != null ? errorBorder : null,
                          focusedBorder:
                              _error != null ? errorBorder : null,
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: colors.dangerSurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: colors.danger.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              AppIcon(Icons.error_outline_rounded,
                                    size: 22, color: colors.danger),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _loading
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('Cancelar'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: _loading ? null : _submit,
                              icon: _loading
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const AppIcon(Icons.login_rounded, size: 18),
                              label: Text(_loading ? 'Cambiando...' : 'Cambiar'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
