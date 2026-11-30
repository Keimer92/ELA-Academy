import 'dart:io';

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
import '../ui/design/app_dialog.dart';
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
    final cs = theme.colorScheme;
    final navSel = navDests.indexWhere((d) => d.branchIndex == widget.navigationShell.currentIndex);
    final showLabels = maxHeight >= 700;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 92,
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
                    message: 'ELA Academy',
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [cs.primary, cs.primary.withValues(alpha: 0.72)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.input),
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withValues(alpha: 0.30),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.school_rounded, color: Colors.white, size: 22),
                    ),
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
                            _RailItem(
                              dest: navDests[i],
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

  Widget _buildMobileLayout(ThemeData theme, AuthUser? currentUser, AppTheme activeTheme, List<_NavDest> navDests) {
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
          const SizedBox(width: 4),
          _buildSyncIndicator(compact: true),
          if (currentUser != null)
            GestureDetector(
              key: _userBtnKey,
              onTap: () => _openUserMenu(context, currentUser),
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _buildAvatar(
                  username: currentUser.username,
                  size: 34,
                ),
              ),
            ),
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
        width: 248,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(AppRadius.dialog)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.md),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [cs.primary, cs.primary.withValues(alpha: 0.72)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.school_rounded, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Text(
                      'ELA Academy',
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
                    return _DrawerItem(
                      dest: d,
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
              Padding(
                padding: const EdgeInsets.all(AppSpace.sm),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: AppRadius.inputBorder),
                  leading: Icon(Icons.palette_outlined, color: activeTheme.light, size: 20),
                  title: Text(
                    'Apariencia',
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                  ),
                  onTap: _showThemePicker,
                ),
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
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                  if (Platform.isWindows) _buildWhatsappButton(),
                  if (Platform.isWindows) const SizedBox(width: AppSpace.sm),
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
    final formKey = GlobalKey<FormState>();
    final name = target['name'] as String;

    final ok = await showAppFormDialog(
      context,
      title: 'Cambiar a $name',
      subtitle: 'Ingresa la contraseña de $name',
      icon: Icons.switch_account_outlined,
      formKey: formKey,
      saveLabel: 'Cambiar',
      contentBuilder: (_) => TextFormField(
        controller: pwCtrl,
        obscureText: true,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Contraseña',
          prefixIcon: Icon(Icons.lock_outline_rounded, size: 19),
        ),
        validator: (v) =>
            (v == null || v.isEmpty) ? 'Escribe la contraseña' : null,
        onFieldSubmitted: (_) => formKey.currentState?.validate(),
      ),
      onSave: () async => true,
    );
    if (ok != true) {
      pwCtrl.dispose();
      return;
    }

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
    } finally {
      pwCtrl.dispose();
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

/// Elemento de la barra lateral de escritorio: píldora con degradado tenue
/// cuando está activo.
class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.dest,
    required this.selected,
    required this.showLabel,
    required this.onTap,
  });

  final _NavDest dest;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = selected ? cs.primary : cs.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 2),
      child: Tooltip(
        message: showLabel ? '' : dest.label,
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.inputBorder,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.inputBorder,
            child: AnimatedContainer(
              duration: AppDurations.fast,
              curve: Curves.easeOut,
              height: showLabel ? 60 : 46,
              decoration: BoxDecoration(
                borderRadius: AppRadius.inputBorder,
                gradient: selected
                    ? LinearGradient(
                        colors: [
                          cs.primary.withValues(alpha: 0.16),
                          cs.primary.withValues(alpha: 0.06),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      )
                    : null,
                border: Border.all(
                  color: selected ? cs.primary.withValues(alpha: 0.22) : Colors.transparent,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(selected ? dest.selectedIcon : dest.icon, size: 21, color: fg),
                  if (showLabel) ...[
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Text(
                        dest.label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          height: 1.15,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Elemento del menú lateral móvil.
class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.dest,
    required this.selected,
    required this.onTap,
  });

  final _NavDest dest;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = selected ? cs.primary : cs.onSurface;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? cs.primary.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: AppRadius.inputBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.inputBorder,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.md,
            ),
            child: Row(
              children: [
                Icon(selected ? dest.selectedIcon : dest.icon, size: 20, color: fg),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    dest.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.chevron_right_rounded, size: 18, color: cs.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
