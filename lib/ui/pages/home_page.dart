import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/billing_config.dart';
import '../../utils/date_format.dart';
import '../design/app_badge.dart';
import '../design/app_card.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';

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
  String _schoolName = kAppName;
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
      final user = ref.read(authStateProvider);
      // Staff: solo sus propios alumnos. Si la cuenta no es profesor, no ve
      // ningún alumno ajeno.
      final isStaff = user != null && !user.isAdmin;
      final teacherId = user?.teacherId ?? -1;
      final students = d.select(
        isStaff
            ? "SELECT id, name, enrollment_date FROM student WHERE deleted_at IS NULL AND status = 'active' AND teacher_id = ?"
            : "SELECT id, name, enrollment_date FROM student WHERE deleted_at IS NULL AND status = 'active'",
        isStaff ? [teacherId] : const [],
      );

      final sat = _lastSaturday();
      final satStr = _fmt(sat);
      final rows = d.select(
        isStaff
            ? 'SELECT a.status AS status, COUNT(*) c FROM attendance a '
                'JOIN student s ON s.id = a.student_id '
                'WHERE a.date = ? AND a.deleted_at IS NULL AND s.deleted_at IS NULL '
                "AND s.status = 'active' AND s.teacher_id = ? GROUP BY a.status"
            : 'SELECT status, COUNT(*) c FROM attendance WHERE date = ? AND deleted_at IS NULL GROUP BY status',
        isStaff ? [satStr, teacherId] : [satStr],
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
      final canSeePayments = user?.hasPageAccess('payments') ?? false;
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

        final excludedRaw = await getSetting(BillingConfig.excludedMonthsKey);
        final excluded = BillingConfig.parseExcludedMonths(excludedRaw);
        for (final s in students) {
          final id = (s['id'] as num).toInt();
          final name = s['name'] as String;
          final enroll = DateTime.tryParse((s['enrollment_date'] as String?) ?? '');
          // Alumnos inscritos para un ciclo futuro no adeudan meses de este año.
          if (enroll != null && enroll.year > year) continue;
          final startIdx = (enroll != null && enroll.year == year)
              ? enroll.month - 1
              : 0;
          final missing = <String>[];
          for (var i = startIdx; i < currentMonth; i++) {
            if (excluded.contains(i)) continue;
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
        _schoolName = sn ?? kAppName;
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
    final cs = theme.colorScheme;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final user = ref.watch(authStateProvider);
    final greeting = _greeting();
    final canAttendance = user?.hasPageAccess('attendance') == true;
    final canPayments = user?.hasPageAccess('payments') == true;

    if (_loading) {
      return const AppLoader(label: 'Cargando panel...');
    }

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isMobile) ...[
          Text(
            _schoolName,
            style: theme.textTheme.titleSmall?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
        ],
        if (user != null)
          Text(
            '$greeting, ${user.username}',
            style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        const SizedBox(height: AppSpace.xs),
        if (isMobile) ...[
          Text(
            'Panel de control',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          AppBadge.neutral(
            '$_studentCount estudiantes activos',
            icon: Icons.people_outline_rounded,
            dense: true,
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: Text(
                  'Panel de control',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              AppBadge.neutral(
                '$_studentCount estudiantes activos',
                icon: Icons.people_outline_rounded,
                dense: true,
              ),
            ],
          ),
      ],
    );

    final attendancePanel = _AttendancePanel(
      date: _attendanceDate,
      present: _present,
      absent: _absent,
      excused: _excused,
      unmarked: _unmarked,
      onOpen: canAttendance ? () => context.go('/attendance') : null,
    );

    final overduePanel = _OverduePanel(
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
                const SizedBox(height: AppSpace.lg),
                overduePanel,
              ],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: attendancePanel),
              if (canPayments) ...[
                const SizedBox(width: AppSpace.xl),
                Expanded(child: overduePanel),
              ],
            ],
          );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        isMobile ? AppSpace.lg : AppSpace.xxl,
        isMobile ? AppSpace.md : AppSpace.xl,
        isMobile ? AppSpace.lg : AppSpace.xxl,
        AppSpace.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(height: isMobile ? AppSpace.lg : AppSpace.xl),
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
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Panel({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.lg,
              AppSpace.md,
              AppSpace.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.10),
                    borderRadius: AppRadius.inputBorder,
                  ),
                  child: Icon(icon, size: 19, color: cs.primary),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.xs,
              AppSpace.lg,
              AppSpace.lg,
            ),
            child: child,
          ),
          if (actionLabel != null) ...[
            Divider(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.md,
                  ),
                  child: Row(
                    children: [
                      Text(
                        actionLabel!,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: onAction == null ? cs.onSurfaceVariant : cs.primary,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: onAction == null
                            ? cs.onSurfaceVariant
                            : cs.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AttendancePanel extends StatelessWidget {
  final String date;
  final int present;
  final int absent;
  final int excused;
  final int unmarked;
  final VoidCallback? onOpen;

  const _AttendancePanel({
    required this.date,
    required this.present,
    required this.absent,
    required this.excused,
    required this.unmarked,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final total = present + absent + excused + unmarked;
    final rate = total == 0 ? 0.0 : present / total;

    return _Panel(
      icon: Icons.fact_check_outlined,
      title: 'Asistencia',
      subtitle: date.isEmpty ? 'Sin registros' : date,
      actionLabel: 'Tomar asistencia',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${(rate * 100).round()}%',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'de asistencia',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              color: colors.success,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              _chip(context, 'Presentes', present, colors.success),
              _chip(context, 'Ausentes', absent, colors.danger),
              _chip(context, 'Justificados', excused, colors.info),
              _chip(context, 'Sin registrar', unmarked, colors.neutral),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String label, int value, Color color) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.inputBorder,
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
          Text(
            '$value',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverduePanel extends StatelessWidget {
  final int count;
  final List<_Overdue> items;
  final VoidCallback? onOpen;

  const _OverduePanel({
    required this.count,
    required this.items,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final shown = items.take(6).toList();

    return _Panel(
      icon: Icons.receipt_long_outlined,
      title: 'Retrasos de pago',
      subtitle: count == 0
          ? 'Todos los pagos al día'
          : '$count estudiante${count == 1 ? '' : 's'} con mensualidades pendientes',
      actionLabel: 'Ver pagos',
      onAction: onOpen,
      child: count == 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline_rounded, size: 18, color: colors.success),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    'Sin retrasos registrados',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.sm + 1),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                shown[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                shown[i].monthNames.take(3).join(', ') +
                                    (shown[i].monthNames.length > 3 ? '…' : ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpace.md),
                        AppBadge.danger(
                          '${shown[i].months} ${shown[i].months == 1 ? 'mes' : 'meses'}',
                          dense: true,
                        ),
                      ],
                    ),
                  ),
                ],
                if (items.length > shown.length)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.sm),
                    child: Text(
                      '+${items.length - shown.length} más',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
