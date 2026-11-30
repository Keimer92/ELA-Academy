import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../database/database.dart';
import '../services/auth_provider.dart';
import '../services/auth_service.dart';
import '../services/avatar_store.dart';
import '../services/sync_provider.dart';
import '../ui/components/brand_icons.dart';
import '../ui/components/receipt_template.dart';
import '../ui/components/sync_history_dialog.dart';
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
import '../ui/pages/teachers_page.dart';
import '../ui/pages/users_page.dart';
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
  _NavDest(Icons.school_outlined, Icons.school, 'Profesores', '/teachers', 'teachers', 5),
  _NavDest(Icons.manage_accounts_outlined, Icons.manage_accounts, 'Usuarios', '/users', 'users', 6),
  _NavDest(Icons.layers_outlined, Icons.layers, 'Niveles y Cursos', '/levels', 'levels', 7),
  _NavDest(Icons.settings_outlined, Icons.settings, 'Configuración', '/settings', 'settings', 8),
  _NavDest(Icons.info_outline, Icons.info, 'Información', '/info', null, 9),
];

class _RouterNotifier extends ChangeNotifier {
  AuthUser? authUser;

  void updateAuth(AuthUser? user) {
    authUser = user;
    notifyListeners();
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterNotifier()..authUser = ref.read(authStateProvider);
  ref.listen(authStateProvider, (_, user) {
    notifier.updateAuth(user);
  });

  return GoRouter(
    refreshListenable: notifier,
    initialLocation: '/',
    redirect: (context, state) {
      final authUser = notifier.authUser;
      final uri = state.uri.toString();
      final publicRoutes = ['/login', '/setup', '/cloud-setup'];
      if (publicRoutes.contains(uri)) {
        if (uri == '/login' && authUser != null) return '/';
        return null;
      }

      if (authUser == null) return '/login';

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
          StatefulShellBranch(routes: [GoRoute(path: '/teachers', builder: (_, _) => const TeachersPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/users', builder: (_, _) => const UsersPage())]),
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReceiptRenderer.init(Overlay.of(context));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = ref.watch(authStateProvider);
    final activeTheme = ref.watch(activeThemeProvider);

    final navDests = _allDests.where((d) =>
      d.pageKey == null || (currentUser != null && currentUser.hasPageAccess(d.pageKey!))
    ).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return _buildMobileLayout(theme, currentUser, activeTheme, navDests);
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
    final navSel = navDests.indexWhere((d) => d.branchIndex == widget.navigationShell.currentIndex);
    final showLabels = maxHeight >= 760;
    final itemExtent = showLabels ? 72.0 : 56.0;
    final railHeight = math.max(navDests.length * itemExtent + 72, maxHeight);
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: showLabels ? 96 : 72,
            child: SingleChildScrollView(
              child: SizedBox(
                height: railHeight,
                child: NavigationRail(
                  selectedIndex: navSel >= 0 ? navSel : 0,
                  onDestinationSelected: (i) => widget.navigationShell.goBranch(navDests[i].branchIndex),
                  labelType: showLabels ? NavigationRailLabelType.all : NavigationRailLabelType.none,
                  backgroundColor: theme.colorScheme.surface,
                  minWidth: 56,
                  destinations: navDests.map((d) => NavigationRailDestination(
                    icon: Tooltip(message: d.label, child: Icon(d.icon)),
                    selectedIcon: Tooltip(message: d.label, child: Icon(d.selectedIcon)),
                    label: Text(d.label,
                        style: const TextStyle(fontSize: 11),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis),
                  )).toList(),
                ),
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              children: [
                _buildTopbar(theme, currentUser),
                const Divider(height: 1),
                Expanded(child: widget.navigationShell),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(ThemeData theme, AuthUser? currentUser, AppTheme activeTheme, List<_NavDest> navDests) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ELA Academy'),
        actions: [
          _buildThemeButton(theme),
          const SizedBox(width: 4),
          _buildSyncIndicator(compact: true),
          if (currentUser != null)
            GestureDetector(
              key: _userBtnKey,
              onTap: () => _openUserMenu(context, currentUser),
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _buildAvatar(
                  username: currentUser.username,
                  size: 38,
                ),
              ),
            ),
        ],
      ),
      drawer: Drawer(
        width: 220,
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: navDests.map((d) {
                    final selected = widget.navigationShell.currentIndex == d.branchIndex;
                    return ListTile(
                      leading: Icon(selected ? d.selectedIcon : d.icon),
                      title: Text(d.label),
                      selected: selected,
                      selectedTileColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
                      onTap: () {
                        Navigator.pop(context);
                        widget.navigationShell.goBranch(d.branchIndex);
                      },
                    );
                  }).toList(),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.palette_outlined, color: activeTheme.light),
                title: const Text('Apariencia', style: TextStyle(fontSize: 13)),
                onTap: _showThemePicker,
              ),

            ],
          ),
        ),
      ),
      body: widget.navigationShell,
    );
  }

  Widget _buildThemeButton(ThemeData theme) {
    final accent = ref.read(activeThemeProvider);
    return Tooltip(
      message: 'Apariencia',
      child: InkWell(
        onTap: _showThemePicker,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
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
                color: Colors.black.withAlpha(8),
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

        final Color color;
        final String label;
        if (s.syncing) {
          color = theme.colorScheme.primary;
          label = 'Sincronizando';
        } else if (s.lastError != null) {
          color = const Color(0xFFEF4444);
          label = 'Error de sync';
        } else if (!s.realtime) {
          color = const Color(0xFF94A3B8);
          label = 'Sin conexión';
        } else if (s.pending) {
          color = const Color(0xFFF59E0B);
          label = 'Cambios pendientes';
        } else {
          color = const Color(0xFF22C55E);
          label = 'Al día';
        }

        return Tooltip(
          message: s.lastError ?? '$label · Clic para ver el historial',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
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
                  borderRadius: BorderRadius.circular(20),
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
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Text('ELA Academy',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: theme.colorScheme.primary,
              )),
          const Spacer(),
          _buildThemeButton(theme),
          const SizedBox(width: 8),
          _buildSyncIndicator(),
          const SizedBox(width: 8),
          if (Platform.isWindows) _buildWhatsappButton(),
          if (Platform.isWindows) const SizedBox(width: 8),
          const SizedBox(width: 4),
          if (currentUser != null)
            GestureDetector(
              key: _userBtnKey,
              onTap: () => _openUserMenu(context, currentUser),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
                  ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildAvatar(
                      username: currentUser.username,
                      size: 36,
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Text(currentUser.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openUserMenu(BuildContext context, AuthUser currentUser) async {
    try {
      final d = await getDb();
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                      Text(u['name'] as String,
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
    final obscured = ValueNotifier(true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Cambiar a ${target['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Ingresa la contraseña de ${target['name']}',
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              TextField(
                controller: pwCtrl,
                obscureText: obscured.value,
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(obscured.value ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () {
                      obscured.value = !obscured.value;
                      setDialogState(() {});
                    },
                  ),
                ),
                autofocus: true,
                onSubmitted: (_) => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Cambiar')),
          ],
        ),
      ),
    );
    if (ok != true || pwCtrl.text.isEmpty) return;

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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo cambiar de usuario: $msg'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleLogout() async {
    await logout();
    ref.read(authStateProvider.notifier).state = null;
  }

  void _showThemePicker() {
    final cs = Theme.of(context).colorScheme;
    ThemeMode currentMode = ref.read(themeModeProvider);
    AppTheme currentTheme = ref.read(activeThemeProvider);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          title: const Text('Apariencia', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('MODO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant, letterSpacing: 0.8)),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('Sistema'), icon: Icon(Icons.brightness_auto, size: 16)),
                    ButtonSegment(value: ThemeMode.light, label: Text('Claro'), icon: Icon(Icons.light_mode_outlined, size: 16)),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro'), icon: Icon(Icons.dark_mode_outlined, size: 16)),
                  ],
                  selected: {currentMode},
                  onSelectionChanged: (sel) async {
                    final mode = sel.first;
                    setDState(() => currentMode = mode);
                    ref.read(themeModeProvider.notifier).state = mode;
                    final value = mode == ThemeMode.system ? 'system' : mode == ThemeMode.dark ? 'dark' : 'light';
                    await setSetting('theme_mode', value);
                  },
                ),
                const SizedBox(height: 20),
                Text('COLOR DE ACENTO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant, letterSpacing: 0.8)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 2.1,
                  physics: const NeverScrollableScrollPhysics(),
                  children: AppTheme.allThemes.map((t) {
                    final isActive = t.id == currentTheme.id;
                    return InkWell(
                      onTap: () async {
                        setDState(() => currentTheme = t);
                        ref.read(activeThemeProvider.notifier).state = t;
                        await setSetting('theme', t.id);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isActive ? cs.primary : cs.outline,
                            width: isActive ? 2 : 1,
                          ),
                          color: isActive ? cs.primaryContainer.withValues(alpha: 0.35) : null,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: t.light,
                                shape: BoxShape.circle,
                                border: Border.all(color: cs.outline),
                              ),
                            ),
                            const SizedBox(width: 8),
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
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }

}
