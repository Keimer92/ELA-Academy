import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _studentCount = 0;
  int _teacherCount = 0;
  int _levelCount = 0;
  int _paymentCount = 0;
  String _schoolName = 'ELA Academy';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  @override
  void dispose() {
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final d = await getDb();
      final sc = d.select("SELECT COUNT(*) as c FROM student WHERE deleted_at IS NULL AND status = 'active'");
      final tc = d.select('SELECT COUNT(*) as c FROM teacher');
      final lc = d.select('SELECT COUNT(*) as c FROM level');
      final pc = d.select("SELECT COUNT(*) as c FROM payment WHERE deleted_at IS NULL");
      final sn = await getSetting('school_name');
      if (mounted) {
        setState(() {
          _studentCount = (sc.first['c'] as num).toInt();
          _teacherCount = (tc.first['c'] as num).toInt();
          _levelCount = (lc.first['c'] as num).toInt();
          _paymentCount = (pc.first['c'] as num).toInt();
          _schoolName = sn ?? 'ELA Academy';
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 600;
    final hp = isMobile ? 16.0 : 32.0;
    final user = ref.watch(authStateProvider);
    final greeting = _greeting();

    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : Padding(
            padding: EdgeInsets.fromLTRB(hp, isMobile ? 8 : 16, hp, hp),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMobile)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      _schoolName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (user != null)
                  Padding(
                    padding: EdgeInsets.only(bottom: isMobile ? 4 : 8),
                    child: Text(
                      '$greeting, ${user.username}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                Text(
                  'Panel de control',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: isMobile ? 12 : 24),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final crossAxisCount = isMobile ? 2 : (constraints.maxWidth > 800 ? 4 : 3);
                      final childAspectRatio = isMobile ? 1.1 : 1.3;
                      return GridView.count(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: isMobile ? 12 : 20,
                        mainAxisSpacing: isMobile ? 12 : 20,
                        childAspectRatio: childAspectRatio,
                        physics: const NeverScrollableScrollPhysics(),
                        shrinkWrap: true,
                        children: [
                          _statCard(theme, 'Estudiantes', _studentCount, Icons.people, Colors.blue, isMobile,
                              onTap: user?.hasPageAccess('students') == true ? () => context.go('/students') : null),
                          _statCard(theme, 'Profesores', _teacherCount, Icons.school, Colors.green, isMobile,
                              onTap: user?.hasPageAccess('teachers') == true ? () => context.go('/teachers') : null),
                          _statCard(theme, 'Niveles', _levelCount, Icons.layers, Colors.orange, isMobile,
                              onTap: user?.hasPageAccess('levels') == true ? () => context.go('/levels') : null),
                          _statCard(theme, 'Pagos', _paymentCount, Icons.payments, Colors.purple, isMobile,
                              onTap: user?.hasPageAccess('payments') == true ? () => context.go('/payments') : null),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          );

    return body;
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Buenos días';
    if (hour < 18) return 'Buenas tardes';
    return 'Buenas noches';
  }

  Widget _statCard(ThemeData theme, String label, int count, IconData icon, MaterialColor color, bool isMobile,
      {VoidCallback? onTap}) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color.withAlpha(20), theme.colorScheme.surface],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(isMobile ? 14 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: isMobile ? 36 : 44,
                      height: isMobile ? 36 : 44,
                      decoration: BoxDecoration(
                        color: color.withAlpha(30),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color.shade600, size: isMobile ? 18 : 22),
                    ),
                    const Spacer(),
                    if (onTap != null)
                      Icon(Icons.arrow_forward, size: 14, color: theme.colorScheme.onSurface.withAlpha(80)),
                  ],
                ),
                const Spacer(),
                Text(
                  '$count',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: isMobile ? 24 : 32,
                    height: 1.1,
                  ),
                ),
                SizedBox(height: isMobile ? 2 : 4),
                Text(
                  label,
                  style: TextStyle(
                    color: theme.colorScheme.onSurface.withAlpha(150),
                    fontSize: isMobile ? 12 : 13,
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
