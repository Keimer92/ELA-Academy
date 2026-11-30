import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../utils/date_format.dart';

const _monthNames = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

class _Overdue {
  final int studentId;
  final String name;
  final int months;
  final List<String> monthNames;
  const _Overdue(this.studentId, this.name, this.months, this.monthNames);
}

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _studentCount = 0;
  String _schoolName = 'ELA Academy';
  bool _loading = true;

  String _attendanceDate = '';
  int _present = 0;
  int _absent = 0;
  int _excused = 0;
  int _unmarked = 0;

  int _overdueCount = 0;
  List<_Overdue> _overdue = [];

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

  static String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime _lastSaturday() {
    final now = DateTime.now();
    final diff = (now.weekday - DateTime.saturday) % 7;
    final day = now.subtract(Duration(days: diff));
    return DateTime(day.year, day.month, day.day);
  }

  Future<void> _load() async {
    try {
      final d = await getDb();
      final sn = await getSetting('school_name');
      final students =
          d.select("SELECT id, name FROM student WHERE deleted_at IS NULL AND status = 'active'");

      final sat = _lastSaturday();
      final satStr = _fmt(sat);
      final rows = d.select(
        'SELECT status, COUNT(*) c FROM attendance WHERE date = ? AND deleted_at IS NULL GROUP BY status',
        [satStr],
      );
      var present = 0, absent = 0, excused = 0;
      for (final r in rows) {
        final c = (r['c'] as num).toInt();
        switch (r['status']) {
          case 'present':
            present = c;
          case 'absent':
            absent = c;
          case 'excused':
            excused = c;
        }
      }
      final marked = present + absent + excused;
      final unmarked = students.length - marked > 0 ? students.length - marked : 0;

      // Datos de pagos: solo para quien tiene acceso a la sección de Pagos.
      final canSeePayments = ref.read(authStateProvider)?.hasPageAccess('payments') ?? false;
      final overdue = <_Overdue>[];
      if (canSeePayments) {
        final year = DateTime.now().year;
        final currentMonth = DateTime.now().month;
        final paid = <int, Set<String>>{};
        for (final r in d.select(
            "SELECT student_id, month FROM payment WHERE year = ? AND status = 'completed' AND deleted_at IS NULL",
            [year])) {
          final sid = (r['student_id'] as num).toInt();
          final m = r['month'] as String?;
          if (m == null) continue;
          paid.putIfAbsent(sid, () => <String>{}).add(m);
        }
        final exempt = <int, Set<String>>{};
        for (final r in d.select('SELECT student_id, month FROM payment_exemption WHERE year = ?', [year])) {
          final sid = (r['student_id'] as num).toInt();
          exempt.putIfAbsent(sid, () => <String>{}).add(r['month'] as String);
        }

        for (final s in students) {
          final id = (s['id'] as num).toInt();
          final name = s['name'] as String;
          final missing = <String>[];
          for (var i = 0; i < currentMonth; i++) {
            final month = _monthNames[i];
            if (exempt[id]?.contains(month) == true) continue;
            if (paid[id]?.contains(month) == true) continue;
            missing.add(month);
          }
          if (missing.isNotEmpty) overdue.add(_Overdue(id, name, missing.length, missing));
        }
        overdue.sort((a, b) => b.months != a.months ? b.months.compareTo(a.months) : a.name.compareTo(b.name));
      }

      if (!mounted) return;
      setState(() {
        _studentCount = students.length;
        _schoolName = sn ?? 'ELA Academy';
        _attendanceDate = 'Sábado ${formatDate(sat)}';
        _present = present;
        _absent = absent;
        _excused = excused;
        _unmarked = unmarked;
        _overdueCount = overdue.length;
        _overdue = overdue;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final user = ref.watch(authStateProvider);
    final greeting = _greeting();
    final canAttendance = user?.hasPageAccess('attendance') == true;
    final canPayments = user?.hasPageAccess('payments') == true;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final header = Column(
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
        Row(
          children: [
            Expanded(
              child: Text(
                'Panel de control',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '$_studentCount estudiantes activos',
                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );

    final attendancePanel = _AttendancePanel(
      theme: theme,
      flat: isMobile,
      date: _attendanceDate,
      present: _present,
      absent: _absent,
      excused: _excused,
      unmarked: _unmarked,
      onOpen: canAttendance ? () => context.go('/attendance') : null,
    );

    final overduePanel = _OverduePanel(
      theme: theme,
      flat: isMobile,
      count: _overdueCount,
      items: _overdue,
      onOpen: canPayments ? () => context.go('/payments') : null,
    );

    final panels = isMobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              attendancePanel,
              if (canPayments) ...[
                const SizedBox(height: 16),
                overduePanel,
              ],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: attendancePanel),
              if (canPayments) ...[
                const SizedBox(width: 20),
                Expanded(child: overduePanel),
              ],
            ],
          );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(isMobile ? 0 : 32, isMobile ? 12 : 24, isMobile ? 0 : 32, isMobile ? 24 : 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 0),
            child: header,
          ),
          SizedBox(height: isMobile ? 16 : 24),
          panels,
        ],
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Buenos días';
    if (hour < 18) return 'Buenas tardes';
    return 'Buenas noches';
  }
}

class _Panel extends StatelessWidget {
  final ThemeData theme;
  final bool flat;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Panel({
    required this.theme,
    required this.flat,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(flat ? 16 : 20, flat ? 16 : 20, flat ? 12 : 16, 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 1),
                    Text(subtitle,
                        style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(flat ? 16 : 20, 4, flat ? 16 : 20, flat ? 14 : 18),
          child: child,
        ),
        if (actionLabel != null) ...[
          Divider(height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
          InkWell(
            onTap: onAction,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: flat ? 16 : 20, vertical: 12),
              child: Row(
                children: [
                  Text(actionLabel!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: onAction == null ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.primary,
                      )),
                  const Spacer(),
                  Icon(Icons.arrow_forward, size: 15, color: theme.colorScheme.primary),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    if (flat) {
      return Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
            bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
        ),
        child: body,
      );
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

class _AttendancePanel extends StatelessWidget {
  final ThemeData theme;
  final bool flat;
  final String date;
  final int present;
  final int absent;
  final int excused;
  final int unmarked;
  final VoidCallback? onOpen;

  const _AttendancePanel({
    required this.theme,
    required this.flat,
    required this.date,
    required this.present,
    required this.absent,
    required this.excused,
    required this.unmarked,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final total = present + absent + excused + unmarked;
    final rate = total == 0 ? 0.0 : present / total;

    return _Panel(
      theme: theme,
      flat: flat,
      icon: Icons.fact_check_outlined,
      title: 'Asistencia',
      subtitle: date.isEmpty ? 'Sin registros' : date,
      actionLabel: 'Tomar asistencia',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '${(rate * 100).round()}%',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  height: 1,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('de asistencia',
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 8,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              color: const Color(0xFF22c55e),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip('Presentes', present, const Color(0xFF22c55e)),
              _chip('Ausentes', absent, const Color(0xFFef4444)),
              _chip('Justificados', excused, const Color(0xFF3b82f6)),
              _chip('Sin registrar', unmarked, theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, int value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text('$value',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _OverduePanel extends StatelessWidget {
  final ThemeData theme;
  final bool flat;
  final int count;
  final List<_Overdue> items;
  final VoidCallback? onOpen;

  const _OverduePanel({
    required this.theme,
    required this.flat,
    required this.count,
    required this.items,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFef4444);
    final shown = items.take(6).toList();

    return _Panel(
      theme: theme,
      flat: flat,
      icon: Icons.receipt_long_outlined,
      title: 'Retrasos de pago',
      subtitle: count == 0
          ? 'Todos los pagos al día'
          : '$count estudiante${count == 1 ? '' : 's'} con mensualidades pendientes',
      actionLabel: 'Ver pagos',
      onAction: onOpen,
      child: count == 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_outline, size: 18, color: Color(0xFF22c55e)),
                  const SizedBox(width: 8),
                  Text('Sin retrasos registrados',
                      style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(shown[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              const SizedBox(height: 1),
                              Text(
                                shown[i].monthNames.take(3).join(', ') +
                                    (shown[i].monthNames.length > 3 ? '…' : ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: red.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${shown[i].months} ${shown[i].months == 1 ? 'mes' : 'meses'}',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600, color: red),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (items.length > shown.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('+${items.length - shown.length} más',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
    );
  }
}
