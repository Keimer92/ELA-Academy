import 'package:material_ui/material_ui.dart';

import '../../database/database.dart';
import '../../services/billing_config.dart';
import '../../utils/date_format.dart';
import '../design/app_badge.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

const _monthNames = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

const _tabs = <(IconData, String)>[
  (Icons.badge_outlined, 'Resumen'),
  (Icons.payments_outlined, 'Pagos'),
  (Icons.fact_check_outlined, 'Asistencia'),
  (Icons.grade_outlined, 'Notas'),
  (Icons.history_rounded, 'Historial'),
];

/// Abre el expediente del estudiante en una card modal moderna.
Future<void> showStudentProfileDialog(BuildContext context, int studentId) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (_) => _StudentProfileDialog(studentId: studentId),
  );
}

class _StudentProfileDialog extends StatefulWidget {
  final int studentId;
  const _StudentProfileDialog({required this.studentId});

  @override
  State<_StudentProfileDialog> createState() => _StudentProfileDialogState();
}

class _StudentProfileDialogState extends State<_StudentProfileDialog> {
  bool _loading = true;
  int _tab = 0;
  int _year = DateTime.now().year;
  List<int> _years = [];

  Map<String, dynamic>? _student;
  String _teacherName = '';
  String _cursoName = '';
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _exemptions = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _grades = [];
  List<Map<String, dynamic>> _cursoHistory = [];
  List<Map<String, dynamic>> _teacherHistory = [];

  double _monthlyPrice = 0;
  Map<int, double> _overrides = {};
  Set<int> _excluded = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await getDb();
      final rows = d.select(
        'SELECT * FROM student WHERE id = ? LIMIT 1',
        [widget.studentId],
      );
      if (rows.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final s = Map<String, dynamic>.from(rows.first);

      final teacherId = (s['teacher_id'] as num?)?.toInt();
      if (teacherId != null) {
        final t = d.select('SELECT name FROM users WHERE id = ? LIMIT 1', [teacherId]);
        if (t.isNotEmpty) _teacherName = (t.first['name'] as String?) ?? '';
      }
      final cursoId = (s['curso_id'] as num?)?.toInt();
      if (cursoId != null) {
        final c = d.select('SELECT name FROM curso WHERE id = ? LIMIT 1', [cursoId]);
        if (c.isNotEmpty) _cursoName = (c.first['name'] as String?) ?? '';
      }

      List<Map<String, dynamic>> query(String sql) => d
          .select(sql, [widget.studentId])
          .map((r) => Map<String, dynamic>.from(r))
          .toList();

      final payments = query(
        'SELECT * FROM payment WHERE student_id = ? AND deleted_at IS NULL '
        'ORDER BY year DESC, id DESC',
      );
      final exemptions = query(
        'SELECT month, year FROM payment_exemption WHERE student_id = ?',
      );
      final attendance = query(
        'SELECT date, status, notes FROM attendance '
        'WHERE student_id = ? AND deleted_at IS NULL ORDER BY date DESC LIMIT 60',
      );
      final grades = query(
        'SELECT level, score, max_score, grading_period, comment FROM grade '
        'WHERE student_id = ? ORDER BY id DESC',
      );
      var cursoHistory = <Map<String, dynamic>>[];
      var teacherHistory = <Map<String, dynamic>>[];
      try {
        cursoHistory = query(
          'SELECT curso_name, started_at, ended_at FROM student_curso_history '
          'WHERE student_id = ? ORDER BY started_at DESC',
        );
      } catch (_) {}
      try {
        teacherHistory = query(
          'SELECT teacher_name, started_at, ended_at FROM student_teacher_history '
          'WHERE student_id = ? ORDER BY started_at DESC',
        );
      } catch (_) {}

      final priceRaw = await getSetting('monthly_price');
      final monthlyPrice = double.tryParse((priceRaw ?? '').trim()) ?? 0;
      final overrides = BillingConfig.parsePriceOverrides(
        await getSetting(BillingConfig.priceOverridesKey),
      );
      final excluded = BillingConfig.parseExcludedMonths(
        await getSetting(BillingConfig.excludedMonthsKey),
      );

      final years = <int>{
        DateTime.now().year,
        for (final p in payments)
          if ((p['year'] as num?) != null) (p['year'] as num).toInt(),
        for (final e in exemptions)
          if ((e['year'] as num?) != null) (e['year'] as num).toInt(),
      };
      final enroll = DateTime.tryParse((s['enrollment_date'] as String?) ?? '');
      if (enroll != null) years.add(enroll.year);
      final sortedYears = years.toList()..sort((a, b) => b.compareTo(a));
      final now = DateTime.now();
      final selectedYear = sortedYears.contains(now.year) ? now.year : sortedYears.first;

      if (!mounted) return;
      setState(() {
        _student = s;
        _payments = payments;
        _exemptions = exemptions;
        _attendance = attendance;
        _grades = grades;
        _cursoHistory = cursoHistory;
        _teacherHistory = teacherHistory;
        _monthlyPrice = monthlyPrice;
        _overrides = overrides;
        _excluded = excluded;
        _years = sortedYears;
        _year = selectedYear;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _monthStatus(int monthIdx) {
    if (_excluded.contains(monthIdx)) return 'excluded';
    final monthName = _monthNames[monthIdx];
    final paid = _payments.any((p) =>
        (p['year'] as num?)?.toInt() == _year &&
        (p['month'] as String?) == monthName &&
        (p['status'] as String? ?? 'completed') == 'completed');
    if (paid) return 'paid';
    final exempt = _exemptions.any((e) =>
        (e['year'] as num?)?.toInt() == _year &&
        (e['month'] as String?) == monthName);
    if (exempt) return 'exempt';
    final enroll = DateTime.tryParse((_student?['enrollment_date'] as String?) ?? '');
    if (enroll != null) {
      if (_year < enroll.year ||
          (_year == enroll.year && monthIdx < enroll.month - 1)) {
        return 'none';
      }
    }
    final now = DateTime.now();
    if (_year > now.year || (_year == now.year && monthIdx > now.month - 1)) {
      return 'future';
    }
    return 'pending';
  }

  double _priceForMonth(int idx) => _overrides[idx] ?? _monthlyPrice;

  double _paymentTotal(Map<String, dynamic> p) {
    final amount = (p['amount'] as num?)?.toDouble() ?? 0;
    final discount = (p['discount'] as num?)?.toDouble() ?? 0;
    final fine = (p['fine'] as num?)?.toDouble() ?? 0;
    return amount - discount + fine;
  }

  String _methodLabel(String? method) => switch (method) {
        'cash' => 'Efectivo',
        'card' => 'Tarjeta',
        'transfer' => 'Transferencia',
        'other' => 'Otro',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
    final s = _student;
    final name = (s?['name'] as String?) ?? 'Estudiante';
    final level = (s?['level'] as String?) ?? '';
    final status = (s?['status'] as String?) ?? '';
    final initials = name.trim().isEmpty
        ? 'E'
        : name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w[0].toUpperCase())
            .join();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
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
          child: Material(
            type: MaterialType.transparency,
            child: _loading || s == null
                ? const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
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
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: cs.onPrimary.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initials,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: cs.onPrimary,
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
                                    'Expediente del estudiante',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.4,
                                      color: cs.onPrimary.withValues(alpha: 0.82),
                                    ),
                                  ),
                                  Text(
                                    name,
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
                            if (level.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              _headerChip(cs, level),
                            ],
                            if (status.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _headerChip(cs, status == 'active' ? 'Activo' : status),
                            ],
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (var i = 0; i < _tabs.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(
                                      _tabs[i].$2,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    avatar: AppIcon(
                                      _tabs[i].$1,
                                      size: 15,
                                      color: _tab == i
                                          ? cs.onPrimaryContainer
                                          : cs.onSurfaceVariant,
                                    ),
                                    selected: _tab == i,
                                    onSelected: (_) => setState(() => _tab = i),
                                    showCheckmark: false,
                                    selectedColor: cs.primaryContainer,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                          child: _buildTab(context),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Cerrar'),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _headerChip(ColorScheme cs, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: cs.onPrimary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: cs.onPrimary,
        ),
      ),
    );
  }

  Widget _buildTab(BuildContext context) {
    switch (_tab) {
      case 0:
        return _buildResumen(context);
      case 1:
        return _buildPagos(context);
      case 2:
        return _buildAsistencia(context);
      case 3:
        return _buildNotas(context);
      default:
        return _buildHistorial(context);
    }
  }

  Widget _card(BuildContext context, List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, IconData icon, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: 34, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildResumen(BuildContext context) {
    final s = _student!;
    final cs = Theme.of(context).colorScheme;
    final enroll = (s['enrollment_date'] as String?)?.trim() ?? '';
    final phone = (s['phone'] as String?)?.trim() ?? '';
    final email = (s['email'] as String?)?.trim() ?? '';
    final birth = (s['birth_date'] as String?)?.trim() ?? '';
    final notes = (s['notes'] as String?)?.trim() ?? '';
    final level = (s['level'] as String?)?.trim() ?? '';
    final status = (s['status'] as String?)?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(context, [
          _infoRow(context, 'Nivel', level.isEmpty ? '—' : level),
          _infoRow(context, 'Curso', _cursoName.isEmpty ? '—' : _cursoName),
          _infoRow(context, 'Profesor', _teacherName.isEmpty ? '—' : _teacherName),
          _infoRow(context, 'Estado', status == 'active' ? 'Activo' : (status.isEmpty ? '—' : status)),
          _infoRow(context, 'Inscripción', enroll.isEmpty ? '—' : formatDate(enroll)),
          if (phone.isNotEmpty) _infoRow(context, 'Teléfono', phone),
          if (email.isNotEmpty) _infoRow(context, 'Correo', email),
          if (birth.isNotEmpty) _infoRow(context, 'Nacimiento', formatDate(birth)),
        ]),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _card(context, [
            Text(
              'Notas',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(notes, style: const TextStyle(fontSize: 12.5, height: 1.4)),
          ]),
        ],
      ],
    );
  }

  Widget _buildPagos(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final yearPayments = _payments
        .where((p) =>
            (p['year'] as num?)?.toInt() == _year &&
            (p['status'] as String? ?? 'completed') == 'completed')
        .toList();
    final totalPaid = yearPayments.fold<double>(0, (sum, p) => sum + _paymentTotal(p));
    var debt = 0.0;
    for (var i = 0; i < 12; i++) {
      if (_monthStatus(i) == 'pending') debt += _priceForMonth(i);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_years.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final y in _years)
                ChoiceChip(
                  label: Text('$y', style: const TextStyle(fontSize: 12)),
                  selected: _year == y,
                  onSelected: (_) => setState(() => _year = y),
                  showCheckmark: false,
                  selectedColor: cs.primaryContainer,
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        _card(context, [
          _infoRow(context, 'Pagado en $_year', 'C\$${totalPaid.toStringAsFixed(2)}'),
          _infoRow(context, 'Pagos registrados', '${yearPayments.length}'),
          _infoRow(
            context,
            'Pendiente estimado',
            debt > 0 ? 'C\$${debt.toStringAsFixed(2)}' : 'Al día',
          ),
        ]),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 440 ? 4 : 3;
            final gap = 8.0;
            final w = (constraints.maxWidth - (cols - 1) * gap) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < 12; i++)
                  SizedBox(
                    width: w,
                    child: _monthChip(context, i, colors),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Text(
          'Pagos de $_year',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        if (yearPayments.isEmpty)
          _empty(context, Icons.payments_outlined, 'Sin pagos registrados en $_year')
        else
          for (final p in yearPayments) ...[
            _card(context, [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${p['month'] ?? p['concept'] ?? 'Pago'} ${p['year'] ?? ''}'.trim(),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (((p['payment_date'] as String?) ?? '').isNotEmpty)
                              formatDate(p['payment_date']),
                            if (_methodLabel(p['payment_method'] as String?).isNotEmpty)
                              _methodLabel(p['payment_method'] as String?),
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'C\$${_paymentTotal(p).toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: colors.success,
                    ),
                  ),
                ],
              ),
            ]),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _monthChip(BuildContext context, int idx, AppColors colors) {
    final cs = Theme.of(context).colorScheme;
    final status = _monthStatus(idx);
    final (label, color) = switch (status) {
      'paid' => ('Pagado', colors.success),
      'pending' => ('Pendiente', colors.danger),
      'exempt' => ('Exento', colors.info),
      'excluded' => ('No cobrable', colors.neutral),
      'future' => ('Futuro', colors.neutral),
      _ => ('—', colors.neutral),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _monthNames[idx].substring(0, 3),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: status == 'none' || status == 'future' || status == 'excluded'
                  ? cs.onSurfaceVariant
                  : color,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAsistencia(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    var present = 0, absent = 0, excused = 0;
    for (final a in _attendance) {
      switch (a['status']) {
        case 'present':
          present++;
        case 'absent':
          absent++;
        case 'excused':
          excused++;
      }
    }
    final total = present + absent + excused;
    final rate = total == 0 ? 0.0 : present / total;

    if (_attendance.isEmpty) {
      return _empty(context, Icons.fact_check_outlined, 'Sin registros de asistencia');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(context, [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${(rate * 100).round()}%',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1,
                  color: colors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    'de asistencia ($total clases)',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              ),
              if (absent >= kAbsenceRiskThreshold)
                const AppBadge.danger('En riesgo', dense: true),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              color: colors.success,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _stat(context, 'Presentes', present, colors.success)),
              Expanded(child: _stat(context, 'Ausentes', absent, colors.danger)),
              Expanded(child: _stat(context, 'Justificados', excused, colors.info)),
            ],
          ),
        ]),
        const SizedBox(height: 12),
        Text(
          'Últimos sábados',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        for (final a in _attendance.take(15)) ...[
          _card(context, [
            Row(
              children: [
                AppIcon(
                  switch (a['status']) {
                    'present' => Icons.check_circle_outline_rounded,
                    'absent' => Icons.cancel_outlined,
                    'excused' => Icons.info_outline_rounded,
                    _ => Icons.circle_outlined,
                  },
                  size: 17,
                  color: switch (a['status']) {
                    'present' => colors.success,
                    'absent' => colors.danger,
                    'excused' => colors.info,
                    _ => colors.neutral,
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    formatDate(a['date']),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  switch (a['status']) {
                    'present' => 'Presente',
                    'absent' => 'Ausente',
                    'excused' => 'Justificado',
                    _ => '${a['status'] ?? '—'}',
                  },
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _stat(BuildContext context, String label, int value, Color color) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildNotas(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    if (_grades.isEmpty) {
      return _empty(context, Icons.grade_outlined, 'Sin notas registradas');
    }
    var sum = 0.0;
    var count = 0;
    for (final g in _grades) {
      final score = (g['score'] as num?)?.toDouble() ?? 0;
      final maxScore = (g['max_score'] as num?)?.toDouble() ?? 0;
      if (maxScore > 0) {
        sum += score / maxScore;
        count++;
      }
    }
    final avg = count == 0 ? 0.0 : sum / count;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(context, [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Promedio general',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
              ),
              Text(
                '${(avg * 100).round()}%',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: avg >= 0.6 ? colors.success : colors.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_grades.length} nota${_grades.length == 1 ? '' : 's'} registrada${_grades.length == 1 ? '' : 's'}',
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
          ),
        ]),
        const SizedBox(height: 12),
        for (final g in _grades) ...[
          _card(context, [
            Row(
              children: [
                Expanded(
                  child: Text(
                    (g['level'] as String?) ?? 'Nivel',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${g['score'] ?? 0} / ${g['max_score'] ?? 0}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ],
            ),
            if (((g['grading_period'] as String?) ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                g['grading_period'] as String,
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ],
            if (((g['comment'] as String?) ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                g['comment'] as String,
                style: const TextStyle(fontSize: 12, height: 1.35),
              ),
            ],
          ]),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildHistorial(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (_cursoHistory.isEmpty && _teacherHistory.isEmpty) {
      return _empty(context, Icons.history_rounded, 'Sin historial de cambios');
    }
    Widget section(String title, List<Map<String, dynamic>> rows, String nameKey) {
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          for (final r in rows) ...[
            _card(context, [
              Text(
                (r[nameKey] as String?) ?? '—',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (((r['started_at'] as String?) ?? '').isNotEmpty)
                    formatDate(r['started_at']),
                  if (((r['ended_at'] as String?) ?? '').isNotEmpty)
                    'hasta ${formatDate(r['ended_at'])}'
                  else
                    'actual',
                ].join(' · '),
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ]),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section('Cursos', _cursoHistory, 'curso_name'),
        section('Profesores', _teacherHistory, 'teacher_name'),
      ],
    );
  }
}
