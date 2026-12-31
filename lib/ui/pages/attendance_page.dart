import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:printing/printing.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/file_saver.dart';
import '../components/absences_report_dialog.dart';
import '../components/search_overlay_button.dart';
import '../design/app_card.dart';
import '../design/app_control_layout.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_page_header.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../../utils/date_format.dart';
import '../design/app_icons.dart';

const _monthNames = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

class AttendancePage extends ConsumerStatefulWidget {
  const AttendancePage({super.key});

  @override
  ConsumerState<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends ConsumerState<AttendancePage> with WidgetsBindingObserver {
  bool _reportMode = false;
  bool _loading = true;
  bool _absencesOpenedFromRoute = false;
  GoRouter? _router;

  /// Carrusel de modos en móvil: 0 = Marcar, 1 = Reporte.
  static const int _loopStart = 2000;
  late final PageController _pageCtrl = PageController(initialPage: _loopStart);

  /// Último ancho visto: al cambiar (rotar o simular otra densidad) el
  /// `PageView` recalcula la página desde los píxeles y puede saltar de panel.
  double? _lastWidth;

  List<StudentRecord> _students = [];
  List<TeacherWithCount> _teachers = [];
  List<CursoRecord> _cursos = [];

  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _selectedDate = _lastSaturday();
  String _query = '';
  int? _filterTeacher;
  bool _filterTeacherLocked = false;
  bool _hasTeacherMatch = true;
  bool _defaultTeacherApplied = false;
  String _filterLevel = '';
  int? _filterCurso;

  // Attendance state
  final Map<int, String> _attendanceMap = {};
  Map<int, String> _originalMap = {};
  final Set<int> _dirtyIds = {};

  // Report state
  String _reportYear = DateTime.now().year.toString();
  String _reportMonth = (DateTime.now().month).toString().padLeft(2, '0');
  List<AttendanceRecord> _reportData = [];
  bool _reportLoading = false;

  static String _lastSaturday() {
    final now = DateTime.now();
    final diff = (now.weekday - DateTime.saturday) % 7;
    final d = now.subtract(Duration(days: diff));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  int get _reportMonthInt => int.parse(_reportMonth);
  int get _reportYearInt => int.parse(_reportYear);

  List<StudentRecord> get _activeStudents =>
      _students.where((s) => s.status == 'active').toList();

  List<StudentRecord> get _filteredStudents {
    var items = _activeStudents;
    if (_filterTeacherLocked && !_hasTeacherMatch) return [];
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      items = items.where((s) => s.name.toLowerCase().contains(q)).toList();
    }
    if (_filterTeacher != null) {
      items = items.where((s) => s.teacherId == _filterTeacher).toList();
    }
    if (_filterLevel.isNotEmpty) {
      items = items.where((s) => s.level == _filterLevel).toList();
    }
    if (_filterCurso != null) {
      items = items.where((s) => s.cursoId == _filterCurso).toList();
    }
    return items;
  }

  List<StudentRecord> get _teacherStudents =>
      _filterTeacher != null && _filterTeacher! > 0 && _hasTeacherMatch
          ? _activeStudents.where((s) => s.teacherId == _filterTeacher).toList()
          : _activeStudents;
  List<String> get _availableLevels =>
      _teacherStudents.map((s) => s.level ?? '').where((l) => l.isNotEmpty).toSet().toList()..sort();
  List<CursoRecord> get _availableCursos => _cursos;

  // Report derived
  List<String> get _reportSaturdays {
    final days = <String>[];
    var d = DateTime(_reportYearInt, _reportMonthInt, 1);
    final end = DateTime(_reportYearInt, _reportMonthInt + 1, 0);
    while (d.isBefore(end) || d.isAtSameMomentAs(end)) {
      if (d.weekday == DateTime.saturday) {
        days.add('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
      }
      d = d.add(const Duration(days: 1));
    }
    return days;
  }

  String _teacherName(int? id) {
    if (id == null) return '—';
    for (final t in _teachers) {
      if (t.id == id) return t.name;
    }
    return '—';
  }

  String _cursoName(int? id) {
    if (id == null) return '—';
    for (final c in _cursos) {
      if (c.id == id) return c.name;
    }
    return '—';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchCtrl.addListener(_onSearchChanged);
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.of(context);
    if (router != _router) {
      _router?.routeInformationProvider.removeListener(_onRouteChanged);
      _router = router;
      _router!.routeInformationProvider.addListener(_onRouteChanged);
    }
    final width = MediaQuery.sizeOf(context).width;
    if (_lastWidth != null && _lastWidth != width) {
      final page = (_pageCtrl.hasClients
              ? (_pageCtrl.page ?? _loopStart.toDouble())
              : _loopStart.toDouble())
          .round();
      final target = page - (page % 2) + (_reportMode ? 1 : 0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageCtrl.hasClients) _pageCtrl.jumpToPage(target);
      });
    }
    _lastWidth = width;
  }

  void _onRouteChanged() {
    final uri = _router?.routeInformationProvider.value.uri;
    if (uri == null || !uri.path.startsWith('/attendance')) {
      _absencesOpenedFromRoute = false;
      return;
    }
    if (uri.queryParameters['view'] == 'absences') {
      _maybeOpenAbsencesFromRoute();
    } else {
      _absencesOpenedFromRoute = false;
    }
    if (!_loading && mounted) {
      _resetDefaultTeacherFilter();
      _load();
    }
  }

  void _openAbsencesReport() {
    final students = _filteredStudents;
    if (students.isEmpty) return;
    showAbsencesReportDialog(context, students: students);
  }

  /// Abre el reporte cuando se llega desde el panel con
  /// `/attendance?view=absences` (una sola vez por navegación).
  void _maybeOpenAbsencesFromRoute() {
    if (!mounted || _loading) return;
    final uri = _router?.routeInformationProvider.value.uri;
    if (uri == null ||
        !uri.path.startsWith('/attendance') ||
        uri.queryParameters['view'] != 'absences') {
      _absencesOpenedFromRoute = false;
      return;
    }
    if (_absencesOpenedFromRoute) return;
    _absencesOpenedFromRoute = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openAbsencesReport();
    });
  }

  /// Un profesor con rol admin vuelve a su propio profesor al entrar en la
  /// página, pero mantiene la posibilidad de elegir otros o «Todos».
  void _resetDefaultTeacherFilter() {
    final user = ref.read(authStateProvider);
    if (user == null || !user.isAdmin || !user.isTeacher) return;
    final id = resolveOwnTeacherId(user, _teachers);
    if (id == null) return;
    if (_filterTeacher == id &&
        _filterCurso == null &&
        _filterLevel.isEmpty) {
      return;
    }
    setState(() {
      _filterTeacher = id;
      _filterCurso = null;
      _filterLevel = '';
    });
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && _query != _searchCtrl.text) {
        setState(() => _query = _searchCtrl.text);
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _router?.routeInformationProvider.removeListener(_onRouteChanged);
    WidgetsBinding.instance.removeObserver(this);
    dataChangeCallbacks.remove(_onDataChange);
    _pageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onDataChange() {
    if (mounted && _dirtyIds.isEmpty) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _resetDefaultTeacherFilter();
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        getAllStudents(),
        getTeachers(),
        getAllCursos(),
      ]);
      if (mounted) {
        final students = results[0] as List<StudentRecord>;
        final teachers = results[1] as List<TeacherWithCount>;
        final cursos = results[2] as List<CursoRecord>;
        final currentUser = ref.read(authStateProvider);
        final isStaff = currentUser != null && !currentUser.isAdmin;
        final isAdminTeacher = currentUser != null &&
            currentUser.isAdmin &&
            currentUser.isTeacher;
        final ownTeacherId = isAdminTeacher
            ? resolveOwnTeacherId(currentUser, teachers)
            : null;
        int? lockedTeacher;
        bool hasMatch = true;
        if (isStaff) {
          hasMatch = false;
          int idx = -1;
          if (currentUser.teacherId != null) {
            idx = teachers.indexWhere((t) => t.id == currentUser.teacherId);
          }
          if (idx == -1) {
            idx = teachers.indexWhere((t) => t.name == currentUser.username);
          }
          if (idx != -1) {
            lockedTeacher = teachers[idx].id;
            hasMatch = true;
          }
        }
        setState(() {
          _students = students;
          _teachers = teachers;
          _cursos = cursos;
          if (isStaff) {
            _filterTeacher = lockedTeacher;
            _filterTeacherLocked = true;
            _hasTeacherMatch = hasMatch;
          } else if (isAdminTeacher &&
              !_defaultTeacherApplied &&
              ownTeacherId != null) {
            _filterTeacher = ownTeacherId;
            _defaultTeacherApplied = true;
          }
        });
      }
      await _loadAttendance();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadAttendance() async {
    try {
      final records = await getAttendanceByDate(_selectedDate);
      final map = <int, String>{};
      for (final r in records) {
        map[r.studentId] = r.status;
      }
      if (mounted) {
        setState(() {
          _attendanceMap
            ..clear()
            ..addAll(map);
          _originalMap = Map.from(_attendanceMap);
          _dirtyIds.clear();
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _maybeOpenAbsencesFromRoute();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _maybeOpenAbsencesFromRoute();
        });
      }
    }
  }

  void _setStatus(int studentId, String status) {
    setState(() {
      final current = _attendanceMap[studentId] ?? '';
      if (current == status) {
        _attendanceMap.remove(studentId);
      } else {
        _attendanceMap[studentId] = status;
      }
      final newStatus = _attendanceMap[studentId] ?? '';
      final orig = _originalMap[studentId] ?? '';
      if (newStatus == orig) {
        _dirtyIds.remove(studentId);
      } else {
        _dirtyIds.add(studentId);
      }
    });
  }

  /// Aplica un estado a todos los estudiantes visibles (filtrados).
  void _markAll(String status) {
    final list = _filteredStudents;
    if (list.isEmpty) return;
    // Si todos los filtrados ya tienen ese estado, el segundo toque lo quita:
    // vuelven a quedar sin marcar (y sin guardar si no tenían asistencia).
    final clear = list.every((s) => (_attendanceMap[s.id] ?? '') == status);
    setState(() {
      for (final s in list) {
        final target = clear ? '' : status;
        if (target.isEmpty) {
          _attendanceMap.remove(s.id);
        } else {
          _attendanceMap[s.id] = target;
        }
        if ((_originalMap[s.id] ?? '') == target) {
          _dirtyIds.remove(s.id);
        } else {
          _dirtyIds.add(s.id);
        }
      }
    });
  }

  void _markAllPresent() => _markAll('present');

  Future<void> _saveAll() async {
    var savedCount = 0;
    var presentCount = 0;
    for (final s in _filteredStudents) {
      if (!_dirtyIds.contains(s.id)) continue;
      savedCount++;
      if (_attendanceMap[s.id] == 'present') presentCount++;
      final status = _attendanceMap[s.id] ?? '';
      if (status.isNotEmpty) {
        await upsertAttendance(s.id, _selectedDate, status);
      } else {
        await deleteAttendance(s.id, _selectedDate);
      }
    }
    if (savedCount > 0) {
      Posthog().capture(
        eventName: 'attendance_saved',
        properties: {
          'record_count': savedCount,
          'present_count': presentCount,
        },
      );
    }
    await _loadAttendance();
    if (mounted) {
      AppSnack.success(context, 'Asistencia guardada');
    }
  }

  Future<void> _loadReport() async {
    final from = '$_reportYear-$_reportMonth-01';
    final lastDay = DateTime(_reportYearInt, _reportMonthInt + 1, 0).day;
    final to = '$_reportYear-$_reportMonth-${lastDay.toString().padLeft(2, '0')}';
    setState(() => _reportLoading = true);
    try {
      _reportData = await getAttendanceByDateRange(from, to);
    } catch (_) {}
    if (mounted) setState(() => _reportLoading = false);
  }

  void _toggleReport(bool v) {
    if (_reportMode != v) {
      setState(() => _reportMode = v);
      if (v) _loadReport();
    }
    if (!_pageCtrl.hasClients) return;
    final current = (_pageCtrl.page ?? _loopStart.toDouble()).round();
    final delta = (v ? 1 : 0) - (current % 2);
    if (delta != 0) {
      _pageCtrl.animateToPage(
        current + delta,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// El carrusel cambió de panel: se sincroniza el modo activo.
  void _onPaneChanged(int index) {
    final report = index.isOdd;
    if (report == _reportMode) return;
    setState(() => _reportMode = report);
    if (report) _loadReport();
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filteredStudents;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final hp = isMobile ? 12.0 : 24.0;
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _buildToolbar(theme, filtered, isMobile, hp),
                Expanded(
                  child: _loading
                      ? const AppLoader(label: 'Cargando asistencia...')
                      : isMobile
                          ? PageView.builder(
                              controller: _pageCtrl,
                              onPageChanged: _onPaneChanged,
                              itemBuilder: (_, i) => i.isEven
                                  ? _buildMark(theme, filtered, true, hp)
                                  : _buildReport(theme, filtered, hp),
                            )
                          : _reportMode
                              ? _buildReport(theme, filtered, hp)
                              : _buildMark(theme, filtered, false, hp),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildToolbar(ThemeData theme, List<StudentRecord> filtered, bool isMobile, double hp) {
    final dirtyCount = filtered.where((s) => _dirtyIds.contains(s.id)).length;
    final present = filtered.where((s) => (_attendanceMap[s.id] ?? '') == 'present').length;
    final absent = filtered.where((s) => (_attendanceMap[s.id] ?? '') == 'absent').length;
    final excused = filtered.where((s) => (_attendanceMap[s.id] ?? '') == 'excused').length;

    return Padding(
      padding: EdgeInsets.fromLTRB(hp, 0, hp, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppPageHeader(
            title: 'Asistencia',
            subtitle: _reportMode
                ? 'Reporte · ${_monthNames[_reportMonthInt - 1]} $_reportYearInt'
                : 'Sábado ${formatDate(_selectedDate)}',
            icon: Icons.fact_check_outlined,
            actions: [
              OutlinedButton.icon(
                onPressed: filtered.isEmpty ? null : _openAbsencesReport,
                icon: const AppIcon(Icons.warning_amber_rounded, size: 16),
                label: const Text(
                  'Inasistencias',
                  style: TextStyle(fontSize: 12.5),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: Size(0, AppControlMetrics.pillHeight),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ],
            padding: const EdgeInsets.only(bottom: AppSpace.md),
          ),
          if (isMobile)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Fila única: modo + fecha (o nada en reporte) + buscar.
                Row(
                  children: [
                    _modeToggle(theme),
                    const SizedBox(width: 6),
                    if (_reportMode)
                      const Spacer()
                    else
                      Expanded(child: _datePicker(theme)),
                    const SizedBox(width: 6),
                    SearchOverlayButton(
                      hintText: 'Buscar estudiante...',
                      initialQuery: _query,
                      size: AppControlMetrics.pillHeight,
                      onChanged: (v) {
                        _searchCtrl.text = v;
                        _searchCtrl.selection =
                            TextSelection.collapsed(offset: v.length);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_reportMode) ...[
                  Row(
                    children: [
                      _reportYearSelector(theme),
                      const SizedBox(width: 6),
                      _reportMonthSelector(theme),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SizedBox(
                          height: AppControlMetrics.controlHeight,
                          child: OutlinedButton(
                            onPressed: _reportSaturdays.isNotEmpty && filtered.isNotEmpty
                                ? () => _printReport()
                                : null,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(
                                    Platform.isAndroid ? Icons.picture_as_pdf : Icons.print,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    Platform.isAndroid ? 'Exportar PDF' : 'Imprimir',
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  // Chips de conteo + Guardar en la misma fila (el conteo de
                  // cambios ya se ve en el propio botón Guardar).
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _studentCountChip(theme, filtered),
                            _statChip(
                              const Color(0xFF22c55e),
                              'P',
                              present,
                              onTap: filtered.isEmpty ? null : () => _markAll('present'),
                              selected: filtered.isNotEmpty && present == filtered.length,
                              tooltip: 'Marcar todos como presentes · tocar de nuevo para quitar',
                            ),
                            _statChip(
                              const Color(0xFFef4444),
                              'A',
                              absent,
                              onTap: filtered.isEmpty ? null : () => _markAll('absent'),
                              selected: filtered.isNotEmpty && absent == filtered.length,
                              tooltip: 'Marcar todos como ausentes · tocar de nuevo para quitar',
                            ),
                            _statChip(
                              const Color(0xFF3b82f6),
                              'J',
                              excused,
                              onTap: filtered.isEmpty ? null : () => _markAll('excused'),
                              selected: filtered.isNotEmpty && excused == filtered.length,
                              tooltip: 'Marcar todos como justificados · tocar de nuevo para quitar',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        height: AppControlMetrics.controlHeight,
                        child: FilledButton(
                          onPressed: dirtyCount > 0 ? _saveAll : null,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            'Guardar ($dirtyCount)',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                // Filtros en una sola fila horizontal (en móvil el valor
                // seleccionado puede truncarse; el menú muestra el texto completo).
                AppControlRow(
                  children: _buildFilterDropdowns(theme, isMobile),
                ),
              ],
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _modeToggle(theme),
                if (!_reportMode) ...[
                  _datePicker(theme),
                  SizedBox(width: 240, child: _searchField(theme, filtered)),
                  _studentCountChip(theme, filtered),
                  if (dirtyCount > 0) _dirtyChip(theme, dirtyCount),
                  OutlinedButton.icon(
                    onPressed: filtered.isEmpty ? null : _markAllPresent,
                    icon: const AppIcon(Icons.done_all, size: 16),
                    label: const Text('Todos presentes', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                  FilledButton(
                    onPressed: dirtyCount > 0 ? _saveAll : null,
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                    child: Text('Guardar ($dirtyCount)', style: const TextStyle(fontSize: 13)),
                  ),
                ] else ...[
                  _reportYearSelector(theme),
                  _reportMonthSelector(theme),
                  OutlinedButton.icon(
                    onPressed: _reportSaturdays.isNotEmpty && filtered.isNotEmpty
                        ? () => _printReport()
                        : null,
                    icon: AppIcon(
                      Platform.isAndroid ? Icons.picture_as_pdf : Icons.print,
                      size: 16,
                    ),
                    label: Text(
                      Platform.isAndroid ? 'Exportar PDF' : 'Imprimir',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
                ..._buildFilterDropdowns(theme, false),
              ],
            ),
          // Desktop legend
          if (!_reportMode && !isMobile)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 16, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _legendDot(const Color(0xFF22c55e), 'Presente ($present)'),
                _legendDot(const Color(0xFFef4444), 'Ausente ($absent)'),
                _legendDot(const Color(0xFF3b82f6), 'Justificado ($excused)'),
                Text('Click para marcar / desmarcar',
                    style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: theme.colorScheme.onSurface.withValues(alpha: 0.47))),
              ]),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _modeToggle(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modeBtn('Marcar', !_reportMode, theme),
          _modeBtn('Reporte', _reportMode, theme),
        ],
      ),
    );
  }

  Widget _modeBtn(String label, bool active, ThemeData theme) {
    return InkWell(
      onTap: () => _toggleReport(label == 'Reporte'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        constraints: BoxConstraints(minHeight: AppControlMetrics.pillHeight),
        decoration: BoxDecoration(
          color: active ? theme.colorScheme.primary : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: active ? theme.colorScheme.onPrimary : null,
            )),
      ),
    );
  }

  Future<DateTime?> _pickSaturday() {
    return showDialog<DateTime>(
      context: context,
      builder: (_) => _SaturdayPickerDialog(
        initialDate: DateTime.parse(_selectedDate),
      ),
    );
  }

  Widget _datePicker(ThemeData theme) {
    return InkWell(
      onTap: () async {
        final date = await _pickSaturday();
        if (date != null) {
          setState(() {
            _selectedDate = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
          });
          _loadAttendance();
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        constraints: BoxConstraints(minHeight: AppControlMetrics.pillHeight),
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Icons.calendar_today, size: 15),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                formatDate(_selectedDate),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reportYearSelector(ThemeData theme) {
    final years = List.generate(10, (i) => (DateTime.now().year - 5 + i).toString());
    return SizedBox(
      width: 90,
      child: DropdownButtonFormField<String>(
        initialValue: _reportYear,
        isExpanded: true,
        menuMaxHeight: 220,
        decoration: InputDecoration(
          labelText: 'Año',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          isDense: true,
        ),
        items: years.map((y) => DropdownMenuItem(value: y, child: Text(y, style: const TextStyle(fontSize: 13)))).toList(),
        onChanged: (v) {
          setState(() => _reportYear = v!);
          _loadReport();
        },
      ),
    );
  }

  Widget _reportMonthSelector(ThemeData theme) {
    return SizedBox(
      width: 130,
      child: DropdownButtonFormField<String>(
        initialValue: _reportMonth,
        isExpanded: true,
        menuMaxHeight: 260,
        decoration: InputDecoration(
          labelText: 'Mes',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          isDense: true,
        ),
        items: _monthNames.asMap().entries.map((e) => DropdownMenuItem(
          value: (e.key + 1).toString().padLeft(2, '0'),
          child: Text(e.value, style: const TextStyle(fontSize: 13)),
        )).toList(),
        onChanged: (v) {
          setState(() => _reportMonth = v!);
          _loadReport();
        },
      ),
    );
  }

  List<Widget> _buildFilterDropdowns(ThemeData theme, bool isMobile) {
    return [
      _filterDropdown<int>(
        value: _filterTeacher,
        label: 'Profesor',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: (_filterTeacherLocked
                ? _teachers.where((t) => t.id == _filterTeacher).toList()
                : _teachers)
            .map((t) => DropdownMenuItem(
          value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        )).toList(),
        onChanged: (v) {
          late List<CursoRecord> cursos;
          late List<String> levels;
          if (v != null) {
            final tStudents = _activeStudents.where((s) => s.teacherId == v).toList();
            cursos = _cursos;
            levels = tStudents.map((s) => s.level ?? '').where((l) => l.isNotEmpty).toSet().toList()..sort();
          } else {
            cursos = _cursos;
            levels = _activeStudents.map((s) => s.level ?? '').where((l) => l.isNotEmpty).toSet().toList()..sort();
          }
          setState(() {
            _filterTeacher = v;
            _filterCurso = cursos.length == 1 ? cursos.first.id : null;
            _filterLevel = levels.length == 1 ? levels.first : '';
          });
        },
      ),
      _filterDropdown<int>(
        value: _filterCurso,
        label: 'Curso',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _availableCursos.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(),
        onChanged: (v) => setState(() => _filterCurso = v),
      ),
      _filterDropdown<String>(
        value: _filterLevel.isEmpty ? null : _filterLevel,
        label: 'Nivel',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _availableLevels.map((l) => DropdownMenuItem(value: l, child: Text(l, style: const TextStyle(fontSize: 13)))).toList(),
        onChanged: (v) => setState(() => _filterLevel = v ?? ''),
      ),
    ];
  }

  Widget _filterDropdown<T>({
    required T? value,
    required String label,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    bool disabled = false,
    bool expanded = false,
  }) {
    // Si el valor actual ya no está entre las opciones (p. ej. tras recargar
    // datos o un filtro bloqueado sin coincidencias), se muestra «Todos» en
    // lugar de lanzar la aserción de DropdownButton.
    final hasValue = value != null && items.any((item) => item.value == value);
    final T? effectiveValue = hasValue ? value : null;
    final labels = <String>[
      'Todos',
      for (final item in items)
        if (item.child is Text) (item.child as Text).data ?? '',
    ];
    final allItems = <DropdownMenuItem<T>>[
      DropdownMenuItem<T>(value: null, child: const Text('Todos', style: TextStyle(fontSize: 13))),
      ...items,
    ];
    final field = AppDropdownField<T>(
      value: effectiveValue,
      label: label,
      items: allItems,
      onChanged: disabled ? null : onChanged,
      // El botón puede truncar el valor seleccionado, pero el menú se abre
      // con el ancho de la opción más larga para mostrar el texto completo.
      menuWidth: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13))
          .clamp(120.0, MediaQuery.sizeOf(context).width - 24)
          .toDouble(),
    );
    // `expanded`: el padre (Expanded/AppControlGrid) decide el ancho. Si no,
    // se acota al ancho de la opción más larga para que no trunque.
    if (expanded) return field;
    final maxWidth = MediaQuery.sizeOf(context).width - 48;
    return SizedBox(
      width: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13)).clamp(0.0, maxWidth).toDouble(),
      child: field,
    );
  }

  Widget _statChip(
    Color color,
    String label,
    int count, {
    VoidCallback? onTap,
    bool selected = false,
    String? tooltip,
  }) {
    final chip = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.18)
              : (onTap == null ? null : color.withValues(alpha: 0.06)),
          border: Border.all(
            color: color.withValues(alpha: selected ? 0.55 : 0.31),
            width: selected ? 1.4 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text('$label $count',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
      ),
    );
    if (tooltip == null) return chip;
    return Tooltip(message: tooltip, child: chip);
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    );
  }

  Widget _searchField(ThemeData theme, List<StudentRecord> filtered) {
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Buscar estudiante...',
        prefixIcon: const AppIcon(Icons.search, size: 18),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                icon: const AppIcon(Icons.close, size: 18),
                onPressed: () => _searchCtrl.clear(),
              )
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        isDense: true,
      ),
      style: const TextStyle(fontSize: 13),
    );
  }

  Widget _studentCountChip(ThemeData theme, List<StudentRecord> filtered) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(Icons.people_outline, size: 15, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text('${filtered.length}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _dirtyChip(ThemeData theme, int dirtyCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(Icons.edit_outlined, size: 15, color: theme.colorScheme.primary),
          const SizedBox(width: 5),
          Text('$dirtyCount', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.primary)),
        ],
      ),
    );
  }

  // ── Mark View ──

  Widget _buildMark(ThemeData theme, List<StudentRecord> filtered, bool isMobile, double hp) {
    final body = filtered.isEmpty
        ? const AppEmptyState(
            icon: Icons.fact_check_outlined,
            title: 'No hay estudiantes activos',
            message: 'Registra o activa estudiantes para tomar asistencia.',
            compact: true,
          )
        : Column(
            children: [
              _markHeader(theme, isMobile: isMobile),
              Divider(height: 1, color: theme.dividerColor),
              Expanded(
                child: ListView.builder(
                  itemCount: filtered.length,
                  itemExtent: 56,
                  itemBuilder: (context, i) => _markRow(theme, filtered[i], i, isMobile: isMobile),
                ),
              ),
            ],
          );
    if (isMobile) return body;
    return Padding(
      padding: EdgeInsets.fromLTRB(hp, 0, hp, hp),
      child: AppCard(padding: EdgeInsets.zero, child: body),
    );
  }

  Widget _markRowLayout({
    required Widget cNum,
    required Widget cStudent,
    required Widget cProf,
    required Widget cCurso,
    required Widget cNivel,
    required Widget cModalidad,
    required Widget cAsist,
    bool isMobile = false,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16),
      child: Row(
        children: [
          SizedBox(width: isMobile ? 24 : 40, child: cNum),
          Expanded(flex: 3, child: cStudent),
          if (!isMobile) Expanded(flex: 2, child: cProf),
          if (!isMobile) Expanded(flex: 2, child: cCurso),
          if (!isMobile) Expanded(flex: 2, child: cNivel),
          if (!isMobile) Expanded(flex: 2, child: cModalidad),
          SizedBox(width: isMobile ? 132 : 280, child: cAsist),
        ],
      ),
    );
  }

  Widget _markHeader(ThemeData theme, {bool isMobile = false}) {
    const style = TextStyle(fontWeight: FontWeight.w600, fontSize: 12);
    return SizedBox(
      height: 48,
      child: _markRowLayout(
        cNum: const Text('#', style: style),
        cStudent: const Text('Estudiante', style: style),
        cProf: const Text('Profesor', style: style),
        cCurso: const Text('Curso', style: style),
        cNivel: const Text('Nivel', style: style),
        cModalidad: const Text('Modalidad', style: style),
        cAsist: const Text('Asistencia', style: style),
        isMobile: isMobile,
      ),
    );
  }

  Widget _markRow(ThemeData theme, StudentRecord s, int i, {bool isMobile = false}) {
    final status = _attendanceMap[s.id] ?? '';
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: _markRowLayout(
        cNum: Text('${i + 1}', style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.31), fontSize: 13)),
        cStudent: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: isMobile ? 24 : 32, height: isMobile ? 24 : 32,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(isMobile ? 12 : 16),
              ),
              child: Center(
                child: Text(s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: isMobile ? 11 : 12,
                      color: theme.colorScheme.primary,
                    )),
              ),
            ),
            SizedBox(width: isMobile ? 4 : 10),
            Expanded(
              child: Text(s.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: isMobile ? 12 : 13)),
            ),
          ],
        ),
        cProf: Text(_teacherName(s.teacherId), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cCurso: Text(_cursoName(s.cursoId), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cNivel: Text(s.level ?? '—', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cModalidad: Text(s.modality ?? '—', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cAsist: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final def in _attendanceDefs) ...[
              if (def != _attendanceDefs.first) SizedBox(width: isMobile ? 8 : 4),
              _attnBtn(s.id, def.$1, status, isMobile: isMobile),
            ],
          ],
        ),
        isMobile: isMobile,
      ),
    );
  }

  final _attendanceDefs = [
    ('present', 'Presente', 'P', const Color(0xFF22c55e)),
    ('absent', 'Ausente', 'A', const Color(0xFFef4444)),
    ('excused', 'Justificado', 'J', const Color(0xFF3b82f6)),
  ];

  Widget _attnBtn(int studentId, String status, String current, {bool isMobile = false}) {
    final active = current == status;
    final entry = _attendanceDefs.firstWhere((e) => e.$1 == status);
    final label = isMobile ? entry.$3 : entry.$2;
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final color = switch (status) {
      'present' => colors.success,
      'absent' => colors.danger,
      _ => colors.info,
    };
    return InkWell(
      onTap: () => _setStatus(studentId, status),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 10, vertical: isMobile ? 8 : 6),
        constraints: BoxConstraints(minHeight: isMobile ? 38 : 34),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.12) : null,
          border: Border.all(
            color: active ? color : theme.colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: isMobile ? 13 : 12,
              color: active ? color : theme.colorScheme.onSurfaceVariant,
            )),
      ),
    );
  }
Future<void> _printReport() async {
    final saturdays = _reportSaturdays;
    final students = _filteredStudents;
    if (saturdays.isEmpty || students.isEmpty) return;

    final satMap = <String, Map<int, String>>{
      for (final d in saturdays) d: <int, String>{},
    };
    for (final r in _reportData) {
      satMap[r.date]?[r.studentId] = r.status;
    }

    String mark(String date, int studentId) {
      switch (satMap[date]?[studentId]) {
        case 'present':
          return 'P';
        case 'absent':
          return 'A';
        case 'excused':
          return 'J';
        default:
          return '-';
      }
    }

    final dayHeaders = saturdays.map((d) => formatDate(d)).toList();

    final totals = saturdays.map((d) {
      var p = 0, a = 0, j = 0;
      for (final s in students) {
        final st = satMap[d]?[s.id];
        if (st == 'present') {
          p++;
        } else if (st == 'absent') {
          a++;
        } else if (st == 'excused') {
          j++;
        }
      }
      return '$p/$a/$j';
    }).toList();

    final rows = <List<String>>[
      for (final s in students)
        [
          s.name,
          ...saturdays.map((d) => mark(d, s.id)),
          '${saturdays.where((d) => mark(d, s.id) == 'A').length}',
        ],
      [
        'Total P/A/J',
        ...totals,
        '${students.fold<int>(0, (sum, s) => sum + saturdays.where((d) => mark(d, s.id) == 'A').length)}',
      ],
    ];

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => [
          pw.Text('Reporte de asistencia',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 2),
          pw.Text('${_monthNames[_reportMonthInt - 1]} $_reportYear · ${students.length} estudiantes',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['Estudiante', ...dayHeaders, 'Faltas'],
            data: rows,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              for (var i = 1; i <= saturdays.length + 1; i++) i: pw.Alignment.center,
            },
            columnWidths: {
              0: const pw.FlexColumnWidth(3),
              for (var i = 1; i <= saturdays.length; i++) i: const pw.FlexColumnWidth(1),
              saturdays.length + 1: const pw.FlexColumnWidth(1),
            },
          ),
          pw.SizedBox(height: 8),
          pw.Text(
              'P = presente · A = ausente · J = justificado · - = sin registrar · Faltas = ausencias del mes',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        ],
      ),
    );

    final fileName = 'asistencia_${_reportYear}_$_reportMonth.pdf';
    try {
      final bytes = await doc.save();
      if (Platform.isAndroid) {
        final path = await FileSaver.savePdfToDownloads(fileName, bytes);
        if (mounted) {
          AppSnack.success(context, 'PDF guardado en $path');
        }
      } else {
        await Printing.layoutPdf(
          onLayout: (format) async => bytes,
          name: fileName,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnack.error(context, 'No se pudo imprimir: $e');
      }
    }
  }

  // ── Report View ──

  Widget _buildReport(ThemeData theme, List<StudentRecord> filtered, double hp) {
    final saturdays = _reportSaturdays;

    // Build per-student per-day map
    final satMap = <String, Map<int, String>>{};
    for (final d in saturdays) {
      satMap[d] = {};
    }
    for (final r in _reportData) {
      if (satMap.containsKey(r.date)) {
        satMap[r.date]![r.studentId] = r.status;
      }
    }

    // Day totals
    final dayTotals = saturdays.map((d) {
      int pres = 0, abs = 0, exc = 0;
      for (final s in filtered) {
        final st = satMap[d]?[s.id] ?? '';
        if (st == 'present') { pres++; }
        else if (st == 'absent') { abs++; }
        else if (st == 'excused') { exc++; }
      }
      return (present: pres, absent: abs, excused: exc);
    }).toList();

    final isMobile = MediaQuery.of(context).size.width < 600;
    return _reportLoading
        ? const AppLoader(label: 'Calculando reporte...')
        : saturdays.isEmpty || filtered.isEmpty
            ? const AppEmptyState(
                icon: Icons.table_chart_outlined,
                title: 'No hay datos para el reporte',
                message: 'Elige otro mes o registra asistencia para ver el resumen.',
                compact: true,
              )
            : Padding(
                padding: EdgeInsets.fromLTRB(
                  isMobile ? 0 : hp,
                  0,
                  isMobile ? 0 : hp,
                  isMobile ? 0 : hp,
                ),
                child: AppCard(
                  padding: EdgeInsets.zero,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // En móvil la tabla debe caber sin scroll horizontal:
                      // ese scroll se queda con el gesto y el carrusel
                      // Marcar↔Reporte deja de deslizarse.
                      final narrow = constraints.maxWidth < 600;
                      final dayW = narrow ? 32.0 : 40.0;
                      final spacing = saturdays.length * 4.0;
                      final rawNameWidth = constraints.maxWidth -
                          saturdays.length * dayW -
                          48 -
                          spacing;
                      final nameWidth = narrow
                          ? rawNameWidth.clamp(64.0, 560.0)
                          : rawNameWidth.clamp(180.0, 560.0);
                      final tableWidth =
                          nameWidth + saturdays.length * dayW + 48 + spacing;
                      final columns = <DataColumn>[
                        DataColumn(
                          label: SizedBox(
                            width: nameWidth,
                            child: Text('Estudiante', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11)),
                          ),
                        ),
                        ...saturdays.map((d) {
                          final parts = d.split('-');
                          final month = kShortMonths[int.parse(parts[1]) - 1];
                          final label = '${int.parse(parts[2])}/$month';
                          return DataColumn(
                            label: narrow
                                ? SizedBox(
                                    width: dayW,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          parts[2],
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 10,
                                          ),
                                        ),
                                        Text(
                                          month,
                                          style: TextStyle(
                                            fontSize: 8,
                                            color: theme
                                                .colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 10)),
                          );
                        }),
                        DataColumn(
                          label: SizedBox(
                            width: 48,
                            child: Text(
                              'Faltas',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),
                      ];
                      final totalAbsences = filtered.fold<int>(
                        0,
                        (sum, s) =>
                            sum +
                            saturdays
                                .where((d) => satMap[d]?[s.id] == 'absent')
                                .length,
                      );
                      final summaryRow = DataRow(
                        cells: [
                          DataCell(SizedBox(
                            width: nameWidth,
                            child: Text(narrow ? 'Total' : 'Total del día',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          )),
                          ...dayTotals.map((t) => DataCell(Text(
                            '${t.present}/${t.absent}/${t.excused}',
                            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600),
                          ))),
                          DataCell(SizedBox(
                            width: 48,
                            child: Text(
                              '$totalAbsences',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )),
                        ],
                      );
                      final studentRows = filtered.map((s) {
                        final rowColors = AppColors.of(context);
                        final absentCount = saturdays
                            .where((d) => satMap[d]?[s.id] == 'absent')
                            .length;
                        return DataRow(
                          cells: [
                            DataCell(SizedBox(
                              width: nameWidth,
                              child: Text(s.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                            )),
                            ...saturdays.map((d) {
                              final st = satMap[d]?[s.id] ?? '';
                              final colors = AppColors.of(context);
                              final accent = st == 'present'
                                  ? colors.success
                                  : st == 'absent'
                                      ? colors.danger
                                      : st == 'excused'
                                          ? colors.info
                                          : null;
                              final bg = accent?.withValues(alpha: 0.14);
                              final display = st == 'present'
                                  ? 'P'
                                  : st == 'absent'
                                      ? 'A'
                                      : st == 'excused'
                                          ? 'J'
                                          : '';
                              return DataCell(
                                Container(
                                  width: narrow ? 24 : 32,
                                  height: narrow ? 26 : 28,
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Center(
                                    child: Text(display,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                        )),
                                  ),
                                ),
                              );
                            }),
                            DataCell(SizedBox(
                              width: 48,
                              child: Center(
                                child: Text(
                                  '$absentCount',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: absentCount >= kAbsenceRiskThreshold
                                        ? rowColors.danger
                                        : absentCount > 0
                                            ? rowColors.warning
                                            : theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )),
                          ],
                        );
                      }).toList();

                      final table = DataTable(
                        showCheckboxColumn: false,
                        columnSpacing: 4,
                        headingRowHeight: narrow ? 40 : 44,
                        dataRowMinHeight: 40,
                        dataRowMaxHeight: 40,
                        columns: columns,
                        rows: [summaryRow, ...studentRows],
                      );

                      // Móvil: la tabla ya cabe a lo ancho, así el gesto
                      // horizontal queda libre para el carrusel.
                      if (narrow) {
                        return SingleChildScrollView(child: table);
                      }
                      return SingleChildScrollView(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: tableWidth < constraints.maxWidth
                                ? constraints.maxWidth
                                : tableWidth,
                            child: table,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
  }
}

/// Selector de fecha limitado a sábados: muestra únicamente los sábados del
/// mes elegido, porque la asistencia solo se registra los sábados.
class _SaturdayPickerDialog extends StatefulWidget {
  final DateTime initialDate;

  const _SaturdayPickerDialog({required this.initialDate});

  @override
  State<_SaturdayPickerDialog> createState() => _SaturdayPickerDialogState();
}

class _SaturdayPickerDialogState extends State<_SaturdayPickerDialog> {
  static final DateTime _firstMonth = DateTime(2020, 1);
  static final DateTime _lastMonth = DateTime(2030, 12);

  late DateTime _month =
      DateTime(widget.initialDate.year, widget.initialDate.month);

  List<DateTime> get _saturdays {
    final out = <DateTime>[];
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    for (var day = 1; day <= daysInMonth; day++) {
      final d = DateTime(_month.year, _month.month, day);
      if (d.weekday == DateTime.saturday) out.add(d);
    }
    return out;
  }

  void _moveMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    if (next.isBefore(_firstMonth) || next.isAfter(_lastMonth)) return;
    setState(() => _month = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = widget.initialDate;
    final saturdays = _saturdays;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: AppRadius.dialogBorder),
      titlePadding: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.lg, AppSpace.sm, 0),
      contentPadding: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.md),
      title: Row(
        children: [
          Expanded(
            child: Text(
              'Seleccionar sábado',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Mes anterior',
            onPressed: _month.isAfter(_firstMonth) ? () => _moveMonth(-1) : null,
            icon: const AppIcon(Icons.chevron_left),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Mes siguiente',
            onPressed: _month.isBefore(_lastMonth) ? () => _moveMonth(1) : null,
            icon: const AppIcon(Icons.chevron_right),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_monthNames[_month.month - 1]} ${_month.year}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpace.md),
            if (saturdays.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
                child: Text('Este mes no tiene sábados', textAlign: TextAlign.center),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final d in saturdays)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.sm),
                      child: d.year == selected.year &&
                              d.month == selected.month &&
                              d.day == selected.day
                          ? FilledButton(
                              onPressed: () => Navigator.of(context).pop(d),
                              child: Text('Sábado ${d.day}'),
                            )
                          : OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(d),
                              child: Text('Sábado ${d.day}'),
                            ),
                    ),
                ],
              ),
            const SizedBox(height: AppSpace.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancelar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
