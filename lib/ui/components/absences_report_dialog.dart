import 'package:material_ui/material_ui.dart';

import '../../database/database.dart';
import '../../utils/date_format.dart';
import '../design/app_badge.dart';
import '../design/app_dialog.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';
import 'student_profile_dialog.dart';

/// Abre el reporte de inasistencias para los estudiantes indicados (los que
/// están visibles en la página de Asistencia, respetando sus filtros).
Future<void> showAbsencesReportDialog(
  BuildContext context, {
  required List<StudentRecord> students,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AbsencesReportDialog(students: students),
  );
}

enum _AbsencePeriod { month, last30, year, all }

class _AbsencesReportDialog extends StatefulWidget {
  final List<StudentRecord> students;

  const _AbsencesReportDialog({required this.students});

  @override
  State<_AbsencesReportDialog> createState() => _AbsencesReportDialogState();
}

class _AbsencesReportDialogState extends State<_AbsencesReportDialog> {
  _AbsencePeriod _period = _AbsencePeriod.month;
  bool _onlyRisk = false;
  bool _loading = true;
  List<StudentAbsenceStat> _stats = [];
  late final Set<int> _studentIds = widget.students.map((s) => s.id).toSet();

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _labelFor(_AbsencePeriod p) => switch (p) {
        _AbsencePeriod.month => 'Este mes',
        _AbsencePeriod.last30 => 'Últimos 30 días',
        _AbsencePeriod.year => 'Este año',
        _AbsencePeriod.all => 'Todo',
      };

  (String, String) _range(_AbsencePeriod p) {
    final now = DateTime.now();
    switch (p) {
      case _AbsencePeriod.month:
        final last = DateTime(now.year, now.month + 1, 0).day;
        return (
          _fmt(DateTime(now.year, now.month, 1)),
          _fmt(DateTime(now.year, now.month, last)),
        );
      case _AbsencePeriod.last30:
        return (_fmt(now.subtract(const Duration(days: 29))), _fmt(now));
      case _AbsencePeriod.year:
        return (
          _fmt(DateTime(now.year, 1, 1)),
          _fmt(DateTime(now.year, 12, 31)),
        );
      case _AbsencePeriod.all:
        return ('0000-01-01', '9999-12-31');
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final (from, to) = _range(_period);
    try {
      final all = await getStudentAbsenceStats(from: from, to: to);
      final filtered =
          all.where((s) => _studentIds.contains(s.studentId)).toList();
      if (!mounted) return;
      setState(() {
        _stats = filtered;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _stats = [];
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final atRisk = _stats.where((s) => s.isAtRisk).length;
    final totalAbsent = _stats.fold<int>(0, (sum, s) => sum + s.absent);
    final visible = _onlyRisk
        ? _stats.where((s) => s.isAtRisk).toList()
        : _stats;

    return AppDialogFrame(
      title: 'Inasistencias',
      subtitle: 'Seguimiento de ausencias · ${_labelFor(_period)}',
      icon: Icons.warning_amber_rounded,
      maxWidth: 720,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _AbsencePeriod.values)
                ChoiceChip(
                  label: Text(_labelFor(p)),
                  selected: _period == p,
                  onSelected: (_) {
                    if (_period == p) return;
                    setState(() => _period = p);
                    _load();
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge.info(
                '${_stats.length} estudiante${_stats.length == 1 ? '' : 's'}',
                dense: true,
              ),
              AppBadge.warning(
                '$totalAbsent ausencia${totalAbsent == 1 ? '' : 's'}',
                dense: true,
              ),
              if (atRisk > 0)
                AppBadge.danger('$atRisk en riesgo', dense: true)
              else
                AppBadge.success('Sin estudiantes en riesgo', dense: true),
            ],
          ),
          if (atRisk > 0) ...[
            const SizedBox(height: AppSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: Text('Solo en riesgo ($atRisk)'),
                selected: _onlyRisk,
                onSelected: (v) => setState(() => _onlyRisk = v),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
              child: AppLoader(label: 'Calculando inasistencias...'),
            )
          else if (visible.isEmpty)
            AppEmptyState(
              icon: Icons.fact_check_outlined,
              title: _onlyRisk
                  ? 'Sin estudiantes en riesgo'
                  : 'Sin inasistencias en este período',
              message: _onlyRisk
                  ? 'Ningún estudiante alcanza $kAbsenceRiskThreshold ausencias.'
                  : 'No hay estudiantes con asistencia registrada para el rango elegido.',
              compact: true,
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Se marca «En riesgo» con $kAbsenceRiskThreshold o más ausencias. Toca un estudiante para ver su expediente.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                for (final stat in visible) _buildRow(context, stat, colors),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    StudentAbsenceStat stat,
    AppColors colors,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final parts = <String>[
      if ((stat.level ?? '').trim().isNotEmpty) stat.level!.trim(),
      if ((stat.cursoName ?? '').trim().isNotEmpty) stat.cursoName!.trim(),
      '${(stat.attendanceRate * 100).round()}% asistencia',
      'Justificadas: ${stat.excused}',
      if (stat.late > 0) 'Tardanzas: ${stat.late}',
      if (stat.lastAbsentDate != null)
        'Última: ${formatDate(stat.lastAbsentDate)}',
    ];
    final countColor = stat.isAtRisk
        ? colors.danger
        : stat.absent > 0
            ? colors.warning
            : colors.success;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Material(
        color: stat.isAtRisk
            ? colors.danger.withValues(alpha: 0.07)
            : cs.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: AppRadius.inputBorder,
        child: InkWell(
          borderRadius: AppRadius.inputBorder,
          onTap: () => showStudentProfileDialog(context, stat.studentId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              stat.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (stat.isAtRisk) ...[
                            const SizedBox(width: 6),
                            const AppBadge.danger('En riesgo', dense: true),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        parts.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${stat.absent}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1,
                        color: countColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stat.absent == 1 ? 'ausencia' : 'ausencias',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
