import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/billing_config.dart';
import '../../services/payment_reminder_service.dart';
import '../../utils/date_format.dart';
import '../components/student_profile_dialog.dart';
import '../design/app_badge.dart';
import '../design/app_card.dart';
import '../design/app_control_layout.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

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

class _PromoteItem {
  final String name;
  final String level;
  final int months;
  const _PromoteItem(this.name, this.level, this.months);
}

class _RecentPayment {
  final String studentName;
  final String month;
  final int year;
  final double amount;
  final String date;
  const _RecentPayment(
      this.studentName, this.month, this.year, this.amount, this.date);
}

class _SearchStudent {
  final int id;
  final String name;
  final String level;
  final String teacherName;
  final String cursoName;
  const _SearchStudent(
      this.id, this.name, this.level, this.teacherName, this.cursoName);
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
  List<StudentAbsenceStat> _absenceRisk = [];

  double _monthCollected = 0;
  double _monthExpected = 0;
  int _monthPaidCount = 0;
  int _monthExpectedCount = 0;
  List<_PromoteItem> _promote = [];
  List<_RecentPayment> _recentPayments = [];
  List<ReceiptHistoryEntry> _receiptHistory = [];
  int _receiptHistoryLimit = 50;
  PaymentReminderPlan? _reminderPlan;

  final _searchCtrl = TextEditingController();
  List<_SearchStudent> _searchResults = [];
  String _searchQuery = '';
  bool _searching = false;
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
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
      // Staff: solo sus propios estudiantes. Si la cuenta no es profesor, no ve
      // ningún estudiante ajeno.
      final isStaff = user != null && !user.isAdmin;
      final teacherId = user?.teacherId ?? -1;
      final students = d.select(
        isStaff
            ? "SELECT id, name, enrollment_date, level, level_started_at FROM student WHERE deleted_at IS NULL AND status = 'active' AND teacher_id = ?"
            : "SELECT id, name, enrollment_date, level, level_started_at FROM student WHERE deleted_at IS NULL AND status = 'active'",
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
      var monthCollected = 0.0;
      var monthExpected = 0.0;
      var monthPaidCount = 0;
      var monthExpectedCount = 0;
      final recentPayments = <_RecentPayment>[];
      PaymentReminderPlan? reminderPlan;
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
          // Estudiantes inscritos para un ciclo futuro no adeudan meses de este año.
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

        // Recaudado vs esperado del mes actual.
        final now = DateTime.now();
        final curMonthIdx = now.month - 1;
        final monthlyRaw = await getSetting('monthly_price');
        final basePrice = double.tryParse((monthlyRaw ?? '').trim()) ?? 0;
        final overrides = BillingConfig.parsePriceOverrides(
          await getSetting(BillingConfig.priceOverridesKey),
        );
        final monthPrice = overrides[curMonthIdx] ?? basePrice;
        final curMonthName = _monthNames[curMonthIdx];
        if (!excluded.contains(curMonthIdx) && monthPrice > 0) {
          for (final s in students) {
            final id = (s['id'] as num).toInt();
            final enroll =
                DateTime.tryParse((s['enrollment_date'] as String?) ?? '');
            if (enroll != null &&
                (enroll.year > now.year ||
                    (enroll.year == now.year &&
                        enroll.month - 1 > curMonthIdx))) {
              continue;
            }
            if (exempt[id]?.contains(curMonthName) == true) continue;
            monthExpected += monthPrice;
            monthExpectedCount++;
          }
        }
        final paidRow = d.select(
          "SELECT COALESCE(SUM(amount - discount + fine), 0) AS total, COUNT(*) AS c "
          "FROM payment WHERE year = ? AND month = ? AND status = 'completed' AND deleted_at IS NULL",
          [now.year, curMonthName],
        ).first;
        monthCollected = ((paidRow['total'] as num?) ?? 0).toDouble();
        monthPaidCount = ((paidRow['c'] as num?) ?? 0).toInt();

        // Últimos pagos registrados.
        final recentRows = d.select(
          "SELECT p.amount, p.discount, p.fine, p.month, p.year, p.payment_date, "
          "s.name AS student_name FROM payment p JOIN student s ON s.id = p.student_id "
          "WHERE p.status = 'completed' AND p.deleted_at IS NULL AND s.deleted_at IS NULL "
          "ORDER BY p.payment_date DESC, p.id DESC LIMIT 5",
        );
        for (final r in recentRows) {
          final amount = ((r['amount'] as num?)?.toDouble() ?? 0) -
              ((r['discount'] as num?)?.toDouble() ?? 0) +
              ((r['fine'] as num?)?.toDouble() ?? 0);
          recentPayments.add(_RecentPayment(
            (r['student_name'] as String?) ?? '',
            (r['month'] as String?) ?? '',
            (r['year'] as num?)?.toInt() ?? now.year,
            amount,
            (r['payment_date'] as String?) ?? '',
          ));
        }
        reminderPlan = await buildPaymentReminderPlan();
      }

      // Próximos a promover según la cadencia de niveles.
      final promote = <_PromoteItem>[];
      final cycleMonths = await getLevelCycleMonths();
      final nowDate = DateTime.now();
      for (final s in students) {
        final name = s['name'] as String;
        final level = (s['level'] as String?)?.trim() ?? '';
        final rawStart = (s['level_started_at'] as String?)?.trim() ?? '';
        final startRaw = rawStart.isNotEmpty
            ? rawStart
            : ((s['enrollment_date'] as String?)?.trim() ?? '');
        final start = DateTime.tryParse(startRaw);
        if (start == null) continue;
        var diff = (nowDate.year - start.year) * 12 + (nowDate.month - start.month);
        if (nowDate.day < start.day) diff--;
        if (diff >= cycleMonths) promote.add(_PromoteItem(name, level, diff));
      }
      promote.sort((a, b) => b.months != a.months
          ? b.months.compareTo(a.months)
          : a.name.compareTo(b.name));

      final receiptHistory = canSeePayments
          ? await getReceiptHistory(limit: _receiptHistoryLimit)
          : const <ReceiptHistoryEntry>[];

      // Estudiantes con ausencias recurrentes en el mes actual, para dar
      // seguimiento desde el panel.
      var absenceRisk = <StudentAbsenceStat>[];
      if (user?.hasPageAccess('attendance') ?? false) {
        final monthNow = DateTime.now();
        final mm = monthNow.month.toString().padLeft(2, '0');
        final lastDay = DateTime(monthNow.year, monthNow.month + 1, 0).day;
        try {
          final stats = await getStudentAbsenceStats(
            from: '${monthNow.year}-$mm-01',
            to: '${monthNow.year}-$mm-${lastDay.toString().padLeft(2, '0')}',
            teacherId: isStaff ? teacherId : null,
          );
          absenceRisk = stats.where((s) => s.isAtRisk).toList();
        } catch (_) {}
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
        _absenceRisk = absenceRisk;
        _monthCollected = monthCollected;
        _monthExpected = monthExpected;
        _monthPaidCount = monthPaidCount;
        _monthExpectedCount = monthExpectedCount;
        _promote = promote;
        _recentPayments = recentPayments;
        _receiptHistory = receiptHistory;
        _reminderPlan = reminderPlan;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setReceiptHistoryLimit(int limit) {
    if (_receiptHistoryLimit == limit) return;
    setState(() => _receiptHistoryLimit = limit);
    _load();
  }

  Future<void> _onSearchChanged(String raw) async {
    final q = raw.trim();
    final seq = ++_searchSeq;
    if (q.isEmpty) {
      if (mounted) {
        setState(() {
          _searchQuery = '';
          _searchResults = [];
          _searching = false;
        });
      }
      return;
    }
    setState(() {
      _searchQuery = q;
      _searching = true;
    });
    try {
      final d = await getDb();
      final user = ref.read(authStateProvider);
      final isStaff = user != null && !user.isAdmin;
      final teacherId = user?.teacherId;
      if (isStaff && teacherId == null) {
        if (mounted && seq == _searchSeq) {
          setState(() {
            _searchResults = [];
            _searching = false;
          });
        }
        return;
      }
      final like = '%${q.toLowerCase()}%';
      final rows = d.select(
        "SELECT s.id, s.name, s.level, u.name AS teacher_name, c.name AS curso_name "
        "FROM student s LEFT JOIN users u ON u.id = s.teacher_id "
        "LEFT JOIN curso c ON c.id = s.curso_id "
        "WHERE s.deleted_at IS NULL AND (lower(s.name) LIKE ? "
        "OR lower(COALESCE(s.level, '')) LIKE ?) "
        "${isStaff ? 'AND s.teacher_id = ? ' : ''}"
        "ORDER BY s.name LIMIT 20",
        [like, like, if (isStaff) teacherId],
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = rows
            .map((r) => _SearchStudent(
                  (r['id'] as num).toInt(),
                  (r['name'] as String?) ?? '',
                  (r['level'] as String?) ?? '',
                  (r['teacher_name'] as String?) ?? '',
                  (r['curso_name'] as String?) ?? '',
                ))
            .toList();
        _searching = false;
      });
    } catch (_) {
      if (mounted && seq == _searchSeq) {
        setState(() {
          _searchResults = [];
          _searching = false;
        });
      }
    }
  }

  void _clearSearch() {
    _searchSeq++;
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _searchResults = [];
      _searching = false;
    });
  }

  Future<void> _openStudentProfile(int studentId) async {
    FocusScope.of(context).unfocus();
    await showStudentProfileDialog(context, studentId);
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
    final canStudents = user?.hasPageAccess('students') == true;
    final canLevels = user?.hasPageAccess('levels') == true;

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

    final absencePanel = _AbsenceRiskPanel(
      items: _absenceRisk,
      onOpen: canAttendance
          ? () => context.go('/attendance?view=absences')
          : null,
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

    final now = DateTime.now();
    final monthLabel = '${_monthNames[now.month - 1]} ${now.year}';
    final billingPanel = _MonthBillingPanel(
      monthLabel: monthLabel,
      collected: _monthCollected,
      expected: _monthExpected,
      paidCount: _monthPaidCount,
      expectedCount: _monthExpectedCount,
      onOpen: canPayments ? () => context.go('/payments') : null,
    );
    final promotePanel = _PromotePanel(
      items: _promote,
      onOpen: canLevels ? () => context.go('/levels') : null,
    );
    final recentPanel = _RecentPaymentsPanel(
      items: _recentPayments,
      onOpen: canPayments ? () => context.go('/payments') : null,
    );
    final receiptHistoryPanel = _ReceiptHistoryPanel(
      items: _receiptHistory,
      limit: _receiptHistoryLimit,
      onLimitChanged: _setReceiptHistoryLimit,
    );

    Widget twoColumns(Widget a, Widget b) {
      if (isMobile) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [a, const SizedBox(height: AppSpace.lg), b],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: AppSpace.xl),
          Expanded(child: b),
        ],
      );
    }

    final quickActions = _buildQuickActions(
      canPayments: canPayments,
      canAttendance: canAttendance,
      canStudents: canStudents,
      isMobile: isMobile,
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
          if (canPayments &&
              _reminderPlan != null &&
              _reminderPlan!.showAlert) ...[
            SizedBox(height: isMobile ? AppSpace.md : AppSpace.lg),
            _buildReminderAlert(context, _reminderPlan!, isMobile),
          ],
          SizedBox(height: isMobile ? AppSpace.lg : AppSpace.xl),
          if (quickActions != null) ...[
            quickActions,
            const SizedBox(height: AppSpace.md),
          ],
          _buildSearchPanel(context),
          const SizedBox(height: AppSpace.lg),
          _buildKpis(context, canPayments: canPayments, canAttendance: canAttendance),
          const SizedBox(height: AppSpace.lg),
          panels,
          if (canAttendance && _absenceRisk.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            absencePanel,
          ],
          const SizedBox(height: AppSpace.lg),
          if (canPayments)
            twoColumns(billingPanel, promotePanel)
          else
            promotePanel,
          if (canPayments && _recentPayments.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            recentPanel,
          ],
          if (canPayments) ...[
            const SizedBox(height: AppSpace.lg),
            receiptHistoryPanel,
          ],
        ],
      ),
    );
  }

  double get _attendanceRate {
    final total = _present + _absent + _excused + _unmarked;
    return total == 0 ? 0 : _present / total;
  }

  Widget? _buildQuickActions({
    required bool canPayments,
    required bool canAttendance,
    required bool canStudents,
    bool isMobile = false,
  }) {
    Widget content(IconData icon, String label) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(icon, size: 16),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(fontSize: 12.5)),
            ],
          ),
        );
    final buttons = <Widget>[
      if (canPayments)
        FilledButton(
          onPressed: () => context.go('/payments'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: content(Icons.payments_outlined, 'Registrar pago'),
        ),
      if (canAttendance)
        OutlinedButton(
          onPressed: () => context.go('/attendance'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: content(Icons.fact_check_outlined, 'Tomar asistencia'),
        ),
      if (canStudents)
        OutlinedButton(
          onPressed: () => context.go('/students'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: content(Icons.person_add_alt_1_outlined, 'Estudiantes'),
        ),
    ];
    if (buttons.isEmpty) return null;
    if (isMobile) {
      return Row(
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpace.sm),
            Expanded(child: buttons[i]),
          ],
        ],
      );
    }
    return Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: buttons);
  }

  Widget _buildSearchPanel(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shown = _searchResults.take(8).toList();
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIcon(Icons.search_rounded, size: 26, color: cs.primary),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Buscar estudiante',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Pagos, asistencia, notas e historial en un solo lugar',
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
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Nombre o nivel…',
              prefixIcon: const AppIcon(Icons.search_rounded, size: 20),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpiar',
                      icon: const AppIcon(Icons.close_rounded, size: 18),
                      onPressed: _clearSearch,
                    ),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_searchQuery.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (_searching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: LinearProgressIndicator(minHeight: 2),
              )
            else if (_searchResults.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Sin resultados para "$_searchQuery".',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          color: cs.outlineVariant.withValues(alpha: 0.35),
                        ),
                      _searchTile(context, shown[i]),
                    ],
                    if (_searchResults.length > shown.length)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          '+${_searchResults.length - shown.length} resultados; escribe más para afinar',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _searchTile(BuildContext context, _SearchStudent s) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final initials = s.name.trim().isEmpty
        ? 'E'
        : s.name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w[0].toUpperCase())
            .join();
    final subtitle = [
      if (s.level.isNotEmpty) s.level,
      if (s.cursoName.isNotEmpty) s.cursoName,
      if (s.teacherName.isNotEmpty) s.teacherName,
    ].join(' · ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openStudentProfile(s.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AppIcon(
                Icons.chevron_right_rounded,
                size: 18,
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKpis(
    BuildContext context, {
    required bool canPayments,
    required bool canAttendance,
  }) {
    final cs = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final kpis = <Widget>[
      _KpiCard(
        icon: Icons.people_outline_rounded,
        label: 'Estudiantes',
        value: '$_studentCount',
        subtitle: 'activos',
        color: cs.primary,
      ),
      if (canAttendance)
        _KpiCard(
          icon: Icons.fact_check_outlined,
          label: 'Asistencia',
          value: '${(_attendanceRate * 100).round()}%',
          subtitle: 'último sábado',
          color: colors.success,
        ),
      if (canPayments)
        _KpiCard(
          icon: Icons.savings_outlined,
          label: 'Recaudado',
          value: 'C\$${_monthCollected.round()}',
          subtitle: 'de C\$${_monthExpected.round()} esperado',
          color: cs.primary,
        ),
      if (canPayments)
        _KpiCard(
          icon: Icons.receipt_long_outlined,
          label: 'Con retraso',
          value: '$_overdueCount',
          subtitle: 'estudiantes',
          color: colors.danger,
        ),
      if (!canPayments && _promote.isNotEmpty)
        _KpiCard(
          icon: Icons.trending_up_rounded,
          label: 'Por promover',
          value: '${_promote.length}',
          subtitle: 'estudiantes',
          color: colors.warning,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 980
            ? kpis.length
            : (constraints.maxWidth >= 520 ? 2 : 2);
        final gap = AppSpace.md;
        final w = (constraints.maxWidth - (cols - 1) * gap) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final k in kpis) SizedBox(width: w, child: k),
          ],
        );
      },
    );
  }

  Widget _buildReminderAlert(
    BuildContext context,
    PaymentReminderPlan plan,
    bool isMobile,
  ) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final overdue = plan.overdueTargets.length;
    final reminded = plan.targets
        .where((t) => plan.wasRemindedToday(t.studentId))
        .length;
    final days = plan.daysUntilNextMonth;
    final title = days <= 0
        ? '${plan.nextMonthName} ya está por comenzar'
        : 'Se acerca ${plan.nextMonthName} · faltan $days día${days == 1 ? '' : 's'}';
    final subtitle =
        '$overdue estudiante${overdue == 1 ? '' : 's'} activo${overdue == 1 ? '' : 's'} con mensualidades pendientes.'
        '${reminded > 0 ? ' $reminded ya recordado${reminded == 1 ? '' : 's'} hoy.' : ''}';
    final action = FilledButton.icon(
      onPressed: () => context.go('/payments?mode=pending'),
      icon: const AppIcon(Icons.notifications_active_outlined, size: 16),
      label: const Text('Ver pendientes', style: TextStyle(fontSize: 12)),
      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
    );
    final info = Row(
      children: [
        AppIcon(Icons.notifications_active_outlined, size: 20, color: colors.info),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.info,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(AppSpace.md + 2),
      decoration: BoxDecoration(
        color: colors.info.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.info.withValues(alpha: 0.30)),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: AppSpace.sm),
                action,
              ],
            )
          : Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: AppSpace.md),
                action,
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
                AppIcon(icon, size: 26, color: cs.primary),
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
                      AppIcon(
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
          if (MediaQuery.sizeOf(context).width < 600)
            Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: switch (i) {
                      0 => _chip(context, 'Presentes', present, colors.success),
                      1 => _chip(context, 'Ausentes', absent, colors.danger),
                      2 => _chip(context, 'Justificados', excused, colors.info),
                      _ => _chip(context, 'Sin registrar', unmarked, colors.neutral),
                    },
                  ),
                ],
              ],
            )
          else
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
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 10,
        vertical: compact ? 6 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.inputBorder,
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: compact ? 4 : 6),
          Text(
            '$value',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
              fontSize: compact ? 12 : null,
            ),
          ),
          SizedBox(width: compact ? 3 : 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: compact ? 10.5 : null,
                ),
              ),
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
                  AppIcon(Icons.check_circle_outline_rounded, size: 18, color: colors.success),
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

class _AbsenceRiskPanel extends StatelessWidget {
  final List<StudentAbsenceStat> items;
  final VoidCallback? onOpen;

  const _AbsenceRiskPanel({
    required this.items,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shown = items.take(6).toList();

    return _Panel(
      icon: Icons.warning_amber_rounded,
      title: 'Inasistencias',
      subtitle:
          '${items.length} estudiante${items.length == 1 ? '' : 's'} con $kAbsenceRiskThreshold o más ausencias este mes',
      actionLabel: 'Ver inasistencias',
      onAction: onOpen,
      child: Column(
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
                          [
                            if ((shown[i].level ?? '').trim().isNotEmpty)
                              shown[i].level!.trim(),
                            '${(shown[i].attendanceRate * 100).round()}% asistencia',
                            if (shown[i].lastAbsentDate != null)
                              'Última: ${formatDate(shown[i].lastAbsentDate)}',
                          ].join(' · '),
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
                    '${shown[i].absent} ausencia${shown[i].absent == 1 ? '' : 's'}',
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

class _KpiCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String subtitle;
  final Color color;

  const _KpiCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md + 2),
      child: Row(
        children: [
          AppIcon(icon, size: 27, color: color),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBillingPanel extends StatelessWidget {
  final String monthLabel;
  final double collected;
  final double expected;
  final int paidCount;
  final int expectedCount;
  final VoidCallback? onOpen;

  const _MonthBillingPanel({
    required this.monthLabel,
    required this.collected,
    required this.expected,
    required this.paidCount,
    required this.expectedCount,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final progress = expected > 0 ? (collected / expected).clamp(0.0, 1.0) : 0.0;
    final pct = (progress * 100).round();

    return _Panel(
      icon: Icons.savings_outlined,
      title: 'Cobros del mes',
      subtitle: monthLabel,
      actionLabel: 'Ver pagos',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'C\$${collected.toStringAsFixed(0)}',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'recaudado de C\$${expected.toStringAsFixed(0)} esperado',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AppBadge.success('$pct%', dense: true),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              color: colors.success,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              Expanded(
                child: _stat(
                  context,
                  'Pagos del mes',
                  '$paidCount de $expectedCount',
                  cs.primary,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _stat(
                  context,
                  'Pendiente estimado',
                  'C\$${(expected - collected).clamp(0, double.infinity).toStringAsFixed(0)}',
                  expected - collected > 0 ? colors.warning : colors.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value, Color color) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: AppRadius.inputBorder,
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _PromotePanel extends StatelessWidget {
  final List<_PromoteItem> items;
  final VoidCallback? onOpen;

  const _PromotePanel({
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
      icon: Icons.trending_up_rounded,
      title: 'Próximos a promover',
      subtitle: items.isEmpty
          ? 'Ningún estudiante pendiente de promoción'
          : '${items.length} estudiante${items.length == 1 ? '' : 's'} superaron la cadencia del nivel',
      actionLabel: 'Ver niveles',
      onAction: onOpen,
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(Icons.check_circle_outline_rounded,
                      size: 18, color: colors.success),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    'Todo en orden por ahora',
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
                                shown[i].level.isEmpty
                                    ? 'Sin nivel asignado'
                                    : 'Nivel ${shown[i].level}',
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
                        AppBadge.warning(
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

class _ReceiptHistoryPanel extends StatelessWidget {
  final List<ReceiptHistoryEntry> items;
  final int limit;
  final ValueChanged<int> onLimitChanged;

  const _ReceiptHistoryPanel({
    required this.items,
    required this.limit,
    required this.onLimitChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final options = const [50, 80, 100];

    return _Panel(
      icon: Icons.mark_email_read_outlined,
      title: 'Recibos enviados',
      subtitle: items.isEmpty
          ? 'Aún no se han enviado recibos'
          : '${items.length} recibo${items.length == 1 ? '' : 's'} reciente${items.length == 1 ? '' : 's'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Historial de envíos',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              SizedBox(
                width: 136,
                child: AppDropdownField<int>(
                  value: limit,
                  label: 'Mostrar',
                  items: [
                    for (final n in options)
                      DropdownMenuItem<int>(
                        value: n,
                        child: Text('Últimos $n'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onLimitChanged(v);
                  },
                  menuWidth: 136,
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(Icons.outbox_outlined,
                      size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    'Sin recibos enviados todavía',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Scrollbar(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                  ),
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final isPrint = item.channel == 'print';
                    final accent = isPrint ? cs.primary : colors.success;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.sm + 1,
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                              isPrint
                                  ? Icons.print_outlined
                                  : Icons.mark_email_read_outlined,
                              size: 23,
                              color: accent,
                            ),
                          const SizedBox(width: AppSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.studentName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${isPrint ? 'Impresora' : 'WhatsApp'} · '
                                  '${formatExactDateTime(item.sentAt)}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpace.md),
                          Text(
                            'C\$${item.amount.toStringAsFixed(2)}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.success,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentPaymentsPanel extends StatelessWidget {
  final List<_RecentPayment> items;
  final VoidCallback? onOpen;

  const _RecentPaymentsPanel({
    required this.items,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);

    return _Panel(
      icon: Icons.history_rounded,
      title: 'Últimos pagos',
      subtitle: 'Movimientos recientes',
      actionLabel: 'Ver pagos',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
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
                          items[i].studentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${items[i].month} ${items[i].year}'
                          '${items[i].date.isNotEmpty ? ' · ${formatDate(items[i].date)}' : ''}',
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
                  Text(
                    'C\$${items[i].amount.toStringAsFixed(2)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.success,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
