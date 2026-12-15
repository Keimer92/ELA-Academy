import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../database/database.dart';
import '../services/app_version.dart';
import '../services/auth_provider.dart';
import '../services/auth_service.dart';
import '../services/avatar_store.dart';
import '../services/sync_provider.dart';
import '../services/update_service.dart';
import '../services/welcome_store.dart';
import '../ui/components/brand_icons.dart';
import '../ui/components/receipt_template.dart';
import '../ui/components/sync_history_dialog.dart';
import '../ui/components/update_dialog.dart';
import '../ui/design/app_dialog.dart';
import '../ui/design/app_nav.dart';
import '../ui/design/app_snack.dart';
import '../ui/design/app_tokens.dart';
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
import '../ui/pages/people_page.dart';
import '../ui/pages/welcome_page.dart';
import '../ui/components/whatsapp_topbar_button.dart';

class _NavDest {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String route;
  final String? pageKey;
  final int branchIndex;
  const _NavDest(this.icon, this.selectedIcon, this.label, this.route, this.pageKey, this.branchIndex);
}

const _allDests = <_NavDest>[
  _NavDest(Icons.home_outlined, Icons.home, 'Inicio', '/', null, 0),
  _NavDest(Icons.payments_outlined, Icons.payments, 'Pagos', '/payments', 'payments', 1),
  _NavDest(Icons.calendar_month_outlined, Icons.calendar_month, 'Asistencia', '/attendance', 'attendance', 2),
  _NavDest(Icons.grade_outlined, Icons.grade, 'Notas', '/grades', 'grades', 3),
  _NavDest(Icons.people_outline, Icons.people, 'Estudiantes', '/students', 'students', 4),
  _NavDest(Icons.people_alt_outlined, Icons.people_alt, 'Personas', '/people', 'people', 5),
  _NavDest(Icons.layers_outlined, Icons.layers, 'Niveles y Cursos', '/levels', 'levels', 6),
  _NavDest(Icons.settings_outlined, Icons.settings, 'Configuración', '/settings', 'settings', 7),
  _NavDest(Icons.info_outline, Icons.info, 'Información', '/info', null, 8),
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

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _routerNotifier;
  notifier.authUser = ref.read(authStateProvider);
  ref.listen(authStateProvider, (_, user) {
    notifier.updateAuth(user);
  });

  return GoRouter(
    refreshListenable: notifier,
    initialLocation: '/welcome',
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
        builder: (_, _) => const FirstTimeSetupPage(),
      ),
      GoRoute(
        path: '/cloud-setup',
        builder: (_, _) => const CloudSetupPage(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (_, _) => const WelcomePage(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const LoginPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => const HomePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/payments', builder: (_, _) => const PaymentsPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/attendance', builder: (_, _) => const AttendancePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/grades', builder: (_, _) => const GradesPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/students', builder: (_, _) => const StudentsPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/people', builder: (_, _) => const PeoplePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/levels', builder: (_, _) => const LevelsCoursesPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/settings', builder: (_, _) => const GeneralPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/info', builder: (_, _) => const InfoPage())]),
        ],
      ),
    ],
  );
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

  /// Etiqueta de versión (nombre + build) leída de `pubspec.yaml`.
  late final Future<String> _versionLabel = AppVersion.loadLabel();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReceiptRenderer.init(Overlay.of(context));
    });
    // Comprobación silenciosa al arrancar: se retrasa para no competir con la
    // carga inicial ni interrumpir al usuario en el primer segundo.
    _updateTimer = Timer(const Duration(seconds: 4), _checkUpdatesOnStart);
  }

  Future<void> _checkUpdatesOnStart() async {
    if (!mounted) return;
    final result = await UpdateService.check();
    if (!mounted) return;
    if (result.status == UpdateStatus.available) {
      await showUpdateDialog(context, result);
    }
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = ref.watch(authStateProvider);

    final navDests = _allDests.where((d) =>
      d.pageKey == null || (currentUser != null && currentUser.hasPageAccess(d.pageKey!))
    ).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return _buildMobileLayout(theme, currentUser, navDests);
        }
        return _buildDesktopLayout(theme, currentUser, navDests, constraints.maxHeight);
      },
    );
  }

  Widget _buildDesktopLayout(
    ThemeData theme,
    AuthUser? currentUser,
    List<_NavDest> navDests,
    double maxHeight,
  ) {
    final cs = theme.colorScheme;
    final navSel = navDests.indexWhere((d) => d.branchIndex == widget.navigationShell.currentIndex);
    final showLabels = maxHeight >= AppNavStyle.standard.showLabelsFromHeight;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: AppNavStyle.standard.railWidth,
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(right: BorderSide(color: theme.dividerColor)),
            ),
            child: SafeArea(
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
                      child: Column(
                        children: [
                          for (var i = 0; i < navDests.length; i++)
                            AppRailItem(
                              icon: navDests[i].icon,
                              selectedIcon: navDests[i].selectedIcon,
                              label: navDests[i].label,
                              selected: i == navSel,
                              showLabel: showLabels,
                              onTap: () => widget.navigationShell.goBranch(navDests[i].branchIndex),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                _buildTopbar(theme, currentUser),
                Expanded(child: widget.navigationShell),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(ThemeData theme, AuthUser? currentUser, List<_NavDest> navDests) {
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
        backgroundColor: cs.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(16)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.md),
                child: Row(
                  children: [
                    const AppBrandMark(
                      size: 34,
                      iconSize: 18,
                      radius: BorderRadius.all(Radius.circular(10)),
                      withShadow: false,
                    ),
                    const SizedBox(width: AppSpace.md),
                    Text(
                      kAppName,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: theme.dividerColor),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.sm,
                    vertical: AppSpace.sm,
                  ),
                  children: navDests.map((d) {
                    final selected = widget.navigationShell.currentIndex == d.branchIndex;
                    return AppDrawerItem(
                      icon: d.icon,
                      selectedIcon: d.selectedIcon,
                      label: d.label,
                      selected: selected,
                      onTap: () {
                        Navigator.pop(context);
                        widget.navigationShell.goBranch(d.branchIndex);
                      },
                    );
                  }).toList(),
                ),
              ),
              Divider(height: 1, color: theme.dividerColor),
              _buildDrawerFooter(theme),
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

  Widget _buildDrawerFooter(ThemeData theme) {
    final cs = theme.colorScheme;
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
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: AppSpace.sm,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                  borderRadius: AppRadius.inputBorder,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        version.isEmpty ? 'Versión' : 'Versión $version',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Text(
                  'Keimer',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.4,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.75),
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
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          ),
          child: Icon(Icons.palette_outlined, size: 18, color: accent.light),
        ),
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
              Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: cs.onSurfaceVariant),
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

    final result = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + size.height,
        offset.dx + size.width,
        offset.dy + size.height,
      ),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.inputBorder),
      items: [
        PopupMenuItem(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _buildAvatar(
                    username: currentUser.username,
                    size: 44,
                    large: true,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(currentUser.username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        Text(currentUser.role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        ..._allUsers.where((u) => u['id'] != currentUser.id).map((u) {
          return PopupMenuItem<Map<String, dynamic>>(
            value: u,
            child: Row(
              children: [
                _buildAvatar(
                  username: (u['username'] as String?) ?? (u['name'] as String),
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((u['username'] as String?) ?? (u['name'] as String),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      Text(u['role'] as String,
                          style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _logoutSentinel,
          child: Row(
            children: [
              Icon(Icons.logout, size: 18, color: Theme.of(context).colorScheme.error),
              const SizedBox(width: 10),
              Text('Cerrar sesión',
                  style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600, fontSize: 13)),
            ],
          ),
        ),
      ],
    );

    if (result == _logoutSentinel) {
      _handleLogout();
    } else if (result is Map<String, dynamic> && result['id'] != currentUser.id) {
      _switchToUser(result);
    }
  }

  Future<void> _switchToUser(Map<String, dynamic> target) async {
    final pwCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final name = target['name'] as String;
    var obscurePassword = true;

    final ok = await showAppFormDialog(
      context,
      title: 'Cambiar a $name',
      subtitle: 'Ingresa la contraseña de $name',
      icon: Icons.switch_account_outlined,
      formKey: formKey,
      saveLabel: 'Cambiar',
      contentBuilder: (_) => StatefulBuilder(
        builder: (_, setLocal) => TextFormField(
          controller: pwCtrl,
          obscureText: obscurePassword,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Contraseña',
            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
            suffixIcon: IconButton(
              tooltip: obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
              icon: Icon(
                obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
              ),
              onPressed: () => setLocal(() => obscurePassword = !obscurePassword),
            ),
          ),
          validator: (v) =>
              (v == null || v.isEmpty) ? 'Escribe la contraseña' : null,
          onFieldSubmitted: (_) => formKey.currentState?.validate(),
        ),
      ),
      onSave: () async => true,
    );
    if (ok != true) return;

    try {
      // `login()` busca por `users.username`, no por el nombre visible: el
      // nombre del profesor ("Pedro Barrera") y su usuario ("pedro.barrera")
      // son distintos, y antes se intentaba entrar con el nombre.
      final loginName =
          ((target['username'] as String?) ?? (target['name'] as String)).trim();
      // Se valida el acceso antes de cerrar la sesión actual, para no dejar al
      // usuario fuera si la contraseña es incorrecta.
      final newUser = await login(loginName, pwCtrl.text, remember: false);
      await logout();
      ref.read(authStateProvider.notifier).state = newUser;
    } catch (e) {
      if (mounted) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        AppSnack.error(context, 'No se pudo cambiar de usuario: $msg');
      }
    }
  }

  Future<void> _handleLogout() async {
    await logout();
    _routerNotifier.markLoggedOut();
    ref.read(authStateProvider.notifier).state = null;
  }

  void _showThemePicker() {
    final cs = Theme.of(context).colorScheme;
    ThemeMode currentMode = ref.read(themeModeProvider);
    AppTheme currentTheme = ref.read(activeThemeProvider);

    showAppDialog<void>(
      context,
      title: 'Apariencia',
      subtitle: 'Modo de color y acento de la aplicación',
      icon: Icons.palette_outlined,
      content: StatefulBuilder(
        builder: (ctx, setDState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MODO',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('Sistema'),
                    icon: Icon(Icons.brightness_auto_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Claro'),
                    icon: Icon(Icons.light_mode_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Oscuro'),
                    icon: Icon(Icons.dark_mode_outlined, size: 16),
                  ),
                ],
                selected: {currentMode},
                onSelectionChanged: (sel) async {
                  final mode = sel.first;
                  setDState(() => currentMode = mode);
                  ref.read(themeModeProvider.notifier).state = mode;
                  final value = mode == ThemeMode.system
                      ? 'system'
                      : mode == ThemeMode.dark
                          ? 'dark'
                          : 'light';
                  await setSetting('theme_mode', value);
                },
              ),
            ),
            const SizedBox(height: AppSpace.xl),
            Text(
              'COLOR DE ACENTO',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              mainAxisSpacing: AppSpace.sm,
              crossAxisSpacing: AppSpace.sm,
              childAspectRatio: 2.2,
              physics: const NeverScrollableScrollPhysics(),
              children: AppTheme.allThemes.map((t) {
                final isActive = t.id == currentTheme.id;
                return InkWell(
                  onTap: () async {
                    setDState(() => currentTheme = t);
                    ref.read(activeThemeProvider.notifier).state = t;
                    await setSetting('theme', t.id);
                  },
                  borderRadius: AppRadius.inputBorder,
                  child: AnimatedContainer(
                    duration: AppDurations.fast,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.inputBorder,
                      border: Border.all(
                        color: isActive ? cs.primary : cs.outlineVariant.withValues(alpha: 0.7),
                        width: isActive ? 1.6 : 1,
                      ),
                      color: isActive ? cs.primary.withValues(alpha: 0.10) : null,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            color: t.light,
                            shape: BoxShape.circle,
                            border: Border.all(color: cs.outlineVariant),
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text(
                            t.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                              color: isActive ? cs.primary : cs.onSurface,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isActive)
                          Icon(Icons.check_rounded, size: 15, color: cs.primary),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
