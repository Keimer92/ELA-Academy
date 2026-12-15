import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/certificate_service.dart' hide formatDate;
import '../components/search_overlay_button.dart';
import '../design/app_card.dart';
import '../design/app_badge.dart';
import '../design/app_control_layout.dart';
import '../design/app_dialog.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_page_header.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../../utils/date_format.dart';

class GradesPage extends ConsumerStatefulWidget {
  const GradesPage({super.key});

  @override
  ConsumerState<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends ConsumerState<GradesPage> {
  List<StudentRecord> _students = [];
  List<TeacherWithCount> _teachers = [];
  List<LevelRecord> _levels = [];
  List<CursoRecord> _cursos = [];
  bool _loading = true;

  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  int? _filterTeacher;
  bool _filterTeacherLocked = false;
  bool _defaultTeacherApplied = false;
  GoRouter? _router;
  String _filterLevel = '';
  String _filterModality = '';
  int? _filterCurso;

  final Map<String, double?> _gradeMap = {};
  Map<String, double?> _originalMap = {};
  final Set<String> _dirtyKeys = {};
  final Set<String> _errorKeys = {};
  final Map<String, TextEditingController> _cellCtrls = {};
  final Map<String, FocusNode> _cellFocusNodes = {};
  final ScrollController _tableScroll = ScrollController();
  int _selectedLevelIndex = 0;
  bool _levelInitialized = false;
  int? _focusedStudentId;

  /// Carrusel infinito de niveles en móvil.
  static const int _levelLoopStart = 2000;
  PageController? _levelCtrl;
  double? _lastWidth;

  /// Página inicial del carrusel alineada con el nivel seleccionado.
  PageController _levelController(int levelCount) {
    final existing = _levelCtrl;
    if (existing != null) return existing;
    final n = levelCount < 1 ? 1 : levelCount;
    final base = _levelLoopStart - (_levelLoopStart % n);
    return _levelCtrl = PageController(initialPage: base + _selectedLevelIndex);
  }

  void _goToLevel(int index) {
    if (index == _selectedLevelIndex) return;
    setState(() => _selectedLevelIndex = index);
    final ctrl = _levelCtrl;
    final n = _levelNames.length;
    if (ctrl == null || !ctrl.hasClients || n == 0) return;
    final current = (ctrl.page ?? _levelLoopStart.toDouble()).round();
    final base = current - (current % n);
    final page = base + index;
    if (page != current) {
      ctrl.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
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
      final ctrl = _levelCtrl;
      final n = _levelNames.length;
      if (ctrl != null && ctrl.hasClients && n > 0) {
        final current = (ctrl.page ?? _levelLoopStart.toDouble()).round();
        final target = current - (current % n) + _selectedLevelIndex;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ctrl.hasClients) ctrl.jumpToPage(target);
        });
      }
    }
    _lastWidth = width;
  }

  static const double _rowExtent = 48;

  TextEditingController _cellCtrl(String key, double? val) {
    final existing = _cellCtrls[key];
    if (existing != null) return existing;
    final ctrl = TextEditingController(text: val != null ? val.toInt().toString() : '');
    _cellCtrls[key] = ctrl;
    return ctrl;
  }

  void _disposeCellCtrls() {
    for (final c in _cellCtrls.values) {
      c.dispose();
    }
    _cellCtrls.clear();
    for (final n in _cellFocusNodes.values) {
      n.dispose();
    }
    _cellFocusNodes.clear();
    _focusedStudentId = null;
  }

  FocusNode _cellFocusNode(String key) {
    final existing = _cellFocusNodes[key];
    if (existing != null) return existing;
    final parts = key.split('|');
    final studentId = int.parse(parts[0]);
    final level = parts.sublist(1).join('|');
    final node = FocusNode();
    node.addListener(() {
      if (node.hasFocus) {
        if (_focusedStudentId != studentId) {
          setState(() => _focusedStudentId = studentId);
        }
      } else {
        if (_focusedStudentId == studentId) {
          setState(() => _focusedStudentId = null);
        }
      }
    });
    node.onKeyEvent = (node, event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final lk = event.logicalKey;
      if (lk == LogicalKeyboardKey.delete) {
        _cellCtrls[key]?.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _setGrade(studentId, level, '');
        });
        return KeyEventResult.handled;
      }
      if (lk == LogicalKeyboardKey.arrowRight) {
        _moveFocus(key, 0, 1);
        return KeyEventResult.handled;
      }
      if (lk == LogicalKeyboardKey.arrowLeft) {
        _moveFocus(key, 0, -1);
        return KeyEventResult.handled;
      }
      if (lk == LogicalKeyboardKey.arrowDown) {
        _moveFocus(key, 1, 0);
        return KeyEventResult.handled;
      }
      if (lk == LogicalKeyboardKey.arrowUp) {
        _moveFocus(key, -1, 0);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _cellFocusNodes[key] = node;
    return node;
  }

  void _moveFocus(String fromKey, int dRow, int dCol) {
    final filtered = _filteredStudents;
    final levels = _levelNames;
    if (filtered.isEmpty || levels.isEmpty) return;
    final parts = fromKey.split('|');
    final studentId = int.parse(parts[0]);
    final level = parts.sublist(1).join('|');
    final row = filtered.indexWhere((s) => s.id == studentId);
    final col = levels.indexOf(level);
    if (row < 0 || col < 0) return;
    final tRow = row + dRow;
    final tCol = col + dCol;
    if (tRow < 0 || tRow >= filtered.length) return;
    if (tCol < 0 || tCol >= levels.length) return;
    final targetKey = _gradeKey(filtered[tRow].id, levels[tCol]);
    _cellCtrl(targetKey, _gradeMap[targetKey]);
    final targetNode = _cellFocusNode(targetKey);
    if (dRow != 0 && _tableScroll.hasClients) {
      final max = _tableScroll.position.maxScrollExtent;
      final targetOffset = (tRow * _rowExtent).clamp(0.0, max).toDouble();
      if (targetOffset != _tableScroll.offset) {
        _tableScroll.jumpTo(targetOffset);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && targetNode.context != null) {
        targetNode.requestFocus();
      }
    });
  }

  static String _gradeKey(int studentId, String level) => '$studentId|$level';

  List<StudentRecord> get _activeStudents =>
      _students.where((s) => s.status == 'active').toList();

  bool get _isStaff {
    final u = ref.read(authStateProvider);
    return u != null && !u.isAdmin;
  }

  /// Los certificados se convierten con PowerPoint (Windows) o LibreOffice
  /// (Linux/macOS); en móvil no hay conversión disponible.
  bool get _certificatesSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  List<String> get _levelNames => _levels.map((l) => l.name).toList();

  /// Nivel donde está la mayoría de los estudiantes, restringido a los
  /// niveles disponibles (por ejemplo, los que ya tienen notas).
  String _predominantLevel(List<StudentRecord> students, List<String> available) {
    final counts = <String, int>{};
    for (final s in students) {
      final level = s.level;
      if (level == null || level.isEmpty || !available.contains(level)) continue;
      counts[level] = (counts[level] ?? 0) + 1;
    }
    if (counts.isEmpty) return '';
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  List<StudentRecord> get _teacherStudents {
    if (_filterTeacher != null) {
      return _activeStudents.where((s) => s.teacherId == _filterTeacher).toList();
    }
    // Un Staff sin profesor asociado no debe ver a los alumnos de otros.
    return _isStaff ? <StudentRecord>[] : _activeStudents;
  }

  List<String> get _availableModalities {
    final set = <String>{};
    for (final s in _teacherStudents) {
      if (s.modality != null && s.modality!.isNotEmpty) {
        set.add(s.modality!);
      }
    }
    final list = set.toList();
    list.sort();
    return list;
  }

  List<CursoRecord> get _availableCursos => _cursos;

  List<StudentRecord> get _filteredStudents {
    if (_isStaff && _filterTeacher == null) return <StudentRecord>[];
    var items = _activeStudents;
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      items = items.where((s) => s.name.toLowerCase().contains(q)).toList();
    }
    if (_filterTeacher != null) {
      items = items.where((s) => s.teacherId == _filterTeacher).toList();
    }
    if (_filterCurso != null) {
      items = items.where((s) => s.cursoId == null || s.cursoId == _filterCurso).toList();
    }
    if (_filterModality.isNotEmpty) {
      items = items.where((s) => s.modality == _filterModality).toList();
    }
    return items;
  }

  List<TeacherWithCount> get _availableTeachers {
    final user = ref.read(authStateProvider);
    if (user != null && !user.isAdmin) {
      final id = user.teacherId;
      if (id == null) return const <TeacherWithCount>[];
      return _teachers
          .where((t) => t.id == id && _activeStudents.any((s) => s.teacherId == t.id))
          .toList();
    }
    final withStudents =
        _teachers.where((t) => _activeStudents.any((s) => s.teacherId == t.id)).toList();
    final ownId = user?.teacherId;
    if (ownId != null && !withStudents.any((t) => t.id == ownId)) {
      final own = _teachers.where((t) => t.id == ownId).toList();
      if (own.isNotEmpty) return [...own, ...withStudents];
    }
    return withStudents;
  }

  String _teacherName(int? id) {
    if (id == null) return '—';
    final match = _teachers.where((t) => t.id == id);
    return match.isNotEmpty ? match.first.name : '—';
  }

  int _filledCellsFor(List<StudentRecord> filtered, List<String> levels) {
    int count = 0;
    for (final s in filtered) {
      for (final lv in levels) {
        if (_gradeMap[_gradeKey(s.id, lv)] != null) count++;
      }
    }
    return count;
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    dataChangeCallbacks.add(_onDataChange);
    _load();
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
    _searchCtrl.dispose();
    _tableScroll.dispose();
    _levelCtrl?.dispose();
    _disposeCellCtrls();
    _router?.routeInformationProvider.removeListener(_onRouteChanged);
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onRouteChanged() {
    final loc = _router?.routeInformationProvider.value.uri.toString() ?? '';
    if (loc.startsWith('/grades') && mounted) {
      _resetDefaultTeacherFilter();
    }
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
        _filterLevel.isEmpty &&
        _filterModality.isEmpty) {
      return;
    }
    setState(() {
      _filterTeacher = id;
      _filterCurso = null;
      _filterLevel = '';
      _filterModality = '';
    });
  }

  void _onDataChange() {
    if (mounted && _dirtyKeys.isEmpty) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        getAllStudents(),
        getTeachers(),
        getLevels(),
        getAllCursos(),
      ]);
      if (mounted) {
        setState(() {
          _students = results[0] as List<StudentRecord>;
          _teachers = results[1] as List<TeacherWithCount>;
          _levels = results[2] as List<LevelRecord>;
          _cursos = results[3] as List<CursoRecord>;
        });
        _applyStaffFilter();
      }
      // Al entrar por primera vez, abrir la pestaña del nivel donde están
      // realmente los estudiantes (luego el usuario puede cambiarla).
      if (!_levelInitialized && _levels.isNotEmpty) {
        final preferred = _predominantLevel(_teacherStudents, _levelNames);
        final idx = _levelNames.indexOf(preferred);
        if (idx >= 0) {
          setState(() => _selectedLevelIndex = idx);
        }
        _levelInitialized = true;
      }
      await _loadGrades();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyStaffFilter() {
    final user = ref.read(authStateProvider);
    if (user != null && user.role == 'Staff') {
      int idx = -1;
      if (user.teacherId != null) {
        idx = _teachers.indexWhere((t) => t.id == user.teacherId);
      }
      if (idx == -1) {
        idx = _teachers.indexWhere((t) => t.name == user.username);
      }
      if (idx != -1 && _availableTeachers.any((t) => t.id == _teachers[idx].id)) {
        _filterTeacher = _teachers[idx].id;
      } else {
        _filterTeacher = null;
      }
      _filterTeacherLocked = true;
    } else {
      _filterTeacherLocked = false;
      if (user != null &&
          user.isAdmin &&
          user.isTeacher &&
          !_defaultTeacherApplied) {
        final ownId = resolveOwnTeacherId(user, _teachers);
        if (ownId != null && _availableTeachers.any((t) => t.id == ownId)) {
          _filterTeacher = ownId;
          _defaultTeacherApplied = true;
        }
      }
    }
  }

  Future<void> _loadGrades() async {
    try {
      final activeIds = _activeStudents.map((s) => s.id).toList();
      final grades = await getGradesByStudents(activeIds);
      final map = <String, double?>{};
      for (final g in grades) {
        map[_gradeKey(g.studentId, g.level)] = g.score;
      }
      if (mounted) {
        setState(() {
          _gradeMap
            ..clear()
            ..addAll(map);
          _originalMap = Map.from(_gradeMap);
          _dirtyKeys.clear();
          _errorKeys.clear();
          _disposeCellCtrls();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setGrade(int studentId, String level, String value) {
    final key = _gradeKey(studentId, level);
    final parsed = value.isEmpty ? null : double.tryParse(value);
    setState(() {
      _gradeMap[key] = parsed;
      if (parsed != null && (parsed < 1 || parsed > 100)) {
        _errorKeys.add(key);
      } else {
        _errorKeys.remove(key);
      }
      final orig = _originalMap[key];
      if (parsed != orig) {
        _dirtyKeys.add(key);
      } else {
        _dirtyKeys.remove(key);
      }
    });
  }

  Future<void> _saveAll() async {
    for (final key in _dirtyKeys) {
      final parts = key.split('|');
      final studentId = int.parse(parts[0]);
      final level = parts.sublist(1).join('|');
      await upsertGrade(studentId, level, _gradeMap[key]);
    }
    _originalMap = Map.from(_gradeMap);
    setState(() => _dirtyKeys.clear());
    if (mounted) {
      AppSnack.success(context, 'Notas guardadas');
    }
  }

  double? _levelAvg(List<StudentRecord> filtered, String level) {
    final vals = filtered
        .map((s) => _gradeMap[_gradeKey(s.id, level)])
        .where((g) => g != null)
        .cast<double>()
        .toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  String _getSaturdayDate() {
    final now = DateTime.now();
    final day = now.weekday;
    int diff;
    if (day == 7) {
      diff = -1;
    } else {
      diff = day == 6 ? 0 : 6 - day;
    }
    final saturday = now.add(Duration(days: diff));
    return '${saturday.year}-${saturday.month.toString().padLeft(2, '0')}-${saturday.day.toString().padLeft(2, '0')}';
  }

  // ── Certificate generation ──

  Future<void> _handleCertClick() async {
    // Staff: ni el selector de profesor ni "generar para todos": solo sus
    // propios alumnos (a través de `_teacherStudents`).
    if (_isStaff) {
      _openCertificateModal(certForAll: false);
      return;
    }
    if (_filterTeacher == null) {
      final forAll = await showAppDialog<bool>(
        context,
        title: 'Generar certificados',
        subtitle: 'No has seleccionado un profesor',
        icon: Icons.workspace_premium_outlined,
        maxWidth: 400,
        content: const Text('¿Qué deseas hacer?'),
        actions: [
          TextButton(
            onPressed: () => closeAppDialog(context, false),
            child: const Text('Seleccionar profesor'),
          ),
          FilledButton(
            onPressed: () => closeAppDialog(context, true),
            child: const Text('Generar para todos'),
          ),
        ],
      );
      if (forAll == true) {
        _openCertificateModal(certForAll: true);
      } else if (forAll == false) {
        final teacherId = await _showTeacherPicker();
        if (teacherId != null) {
          setState(() => _filterTeacher = teacherId);
          _openCertificateModal(certForAll: false);
        }
      }
    } else {
      _openCertificateModal(certForAll: false);
    }
  }

  Future<int?> _showTeacherPicker() {
    final options = _teachers
        .where((t) => _activeStudents.any((s) => s.teacherId == t.id))
        .toList();
    return showAppDialog<int>(
      context,
      title: 'Seleccionar profesor',
      icon: Icons.person_search_outlined,
      maxWidth: 380,
      content: options.isEmpty
          ? const Text('No hay profesores con estudiantes activos.')
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final t in options)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.school_outlined, size: 20),
                    title: Text(_teacherName(t.id)),
                    onTap: () => closeAppDialog(context, t.id),
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Cancelar'),
        ),
      ],
    );
  }

  Future<void> _openCertificateModal({required bool certForAll}) async {
    String? templatePath;
    final savedTemplate = await getSetting('certificate_last_template');
    if (!mounted) return;
    if (savedTemplate != null && savedTemplate.isNotEmpty && File(savedTemplate).existsSync()) {
      templatePath = savedTemplate;
    }
    final certCandidates = certForAll
        ? _activeStudents
        : (_filterTeacher != null ? _teacherStudents : _activeStudents);
    final certLevels = _levelNames.where((l) {
      final graded = certCandidates
          .where((s) => _gradeMap[_gradeKey(s.id, l)] != null)
          .length;
      return certCandidates.isNotEmpty && graded * 2 >= certCandidates.length;
    }).toList();
    // Si los estudiantes están en 4.º nivel, el modal abre en 4.º nivel.
    String selectedLevel = _predominantLevel(certCandidates, certLevels);
    String format = 'pdf';
    String certDate = _getSaturdayDate();

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool generating = false;
        Map<String, dynamic>? result;
        String progressName = '';

        Future<void> handleGenerate(void Function(void Function()) setDState) async {
          setDState(() {
            generating = true;
            result = null;
            progressName = '';
          });
          try {
            final r = await _generateCertificates(
              templatePath: templatePath!,
              level: selectedLevel,
              date: certDate,
              format: format,
              certForAll: certForAll,
              onProgress: (current, total, name) {
                setDState(() => progressName = name);
              },
            );
            setDState(() {
              generating = false;
              result = r;
            });
            if (r['errors'] == 0 && ctx.mounted) {
              Navigator.of(ctx).pop();
            }
          } catch (e) {
            setDState(() {
              generating = false;
              result = {
                'success': 0,
                'errors': 1,
                'message': '❌ Ocurrió un error al generar los certificados: $e',
              };
            });
          }
        }

        return StatefulBuilder(
          builder: (ctx, setDState) {
            final gradedStudents = selectedLevel.isEmpty
                ? certCandidates
                : certCandidates
                    .where((s) => _gradeMap[_gradeKey(s.id, selectedLevel)] != null)
                    .toList();
            final studentCount = gradedStudents.length;
            final colors = AppColors.of(ctx);
            final theme = Theme.of(ctx);
            return AppDialogFrame(
            title: 'Generar certificados',
            subtitle: certForAll
                ? 'Todos los profesores'
                : 'Profesor: ${_teacherName(_filterTeacher)}',
            icon: Icons.workspace_premium_outlined,
            maxWidth: 440,
            content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Text(
                    'Generará un PowerPoint con $studentCount slides, una por estudiante. Use los placeholders en su plantilla: ((NOMBRE)), ((NOTA)), ((NIVEL)), ((PROFESOR)), ((FECHA)).\n\nFormato del texto según el placeholder: ((NOMBRE)) = PEDRO, ((nombre)) = pedro, ((Nombre)) = Pedro.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  DropdownButtonFormField<String>(
                    initialValue: selectedLevel,
                    decoration: const InputDecoration(labelText: 'Nivel'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Seleccionar nivel...')),
                      ...certLevels.map((l) => DropdownMenuItem(value: l, child: Text(l))),
                    ],
                    onChanged: (v) => setDState(() => selectedLevel = v!),
                  ),
                  if (certLevels.isEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'No hay niveles con al menos el 50% de estudiantes con nota.',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.warning),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    key: ValueKey(certDate),
                    initialValue: formatDate(certDate),
                    readOnly: true,
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.tryParse(certDate) ?? DateTime.now(),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) {
                        setDState(() => certDate =
                            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Fecha de entrega',
                      prefixIcon: Icon(Icons.calendar_today, size: 18),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(templatePath != null
                        ? templatePath!.split(Platform.pathSeparator).last
                        : 'Seleccionar plantilla PPTX...'),
                    subtitle: const Text('Plantilla de PowerPoint'),
                    leading: const Icon(Icons.file_present),
                    trailing: const Icon(Icons.folder_open),
                    onTap: () async {
                      final pick = await FilePicker.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['pptx'],
                      );
                      if (pick != null && pick.files.isNotEmpty) {
                        final path = pick.files.first.path;
                        setDState(() => templatePath = path);
                        if (path != null) {
                          await setSetting('certificate_last_template', path);
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: format,
                    decoration: const InputDecoration(labelText: 'Formato'),
                    items: const [
                      DropdownMenuItem(value: 'pdf', child: Text('PDF (.pdf)')),
                      DropdownMenuItem(value: 'pptx', child: Text('PowerPoint (.pptx)')),
                      DropdownMenuItem(value: 'png', child: Text('Imágenes (.png)')),
                    ],
                    onChanged: (v) => setDState(() => format = v!),
                  ),
                  if (format == 'pdf' || format == 'png')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpace.sm),
                        decoration: BoxDecoration(
                          color: colors.warningSurface,
                          borderRadius: AppRadius.inputBorder,
                          border: Border.all(color: colors.warning.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          'Exportar requiere tener PowerPoint instalado en tu sistema',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: colors.warning,
                          ),
                        ),
                      ),
                    ),
                  if (generating) ...[
                    const SizedBox(height: 16),
                    const Center(
                      child: SizedBox(
                        height: 28,
                        width: 28,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      progressName.isNotEmpty ? progressName : 'Generando certificados...',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (result != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(AppSpace.sm),
                      decoration: BoxDecoration(
                        color: result!['errors'] == 0
                            ? colors.successSurface
                            : (result!['success'] > 0 ? colors.warningSurface : colors.dangerSurface),
                        borderRadius: AppRadius.inputBorder,
                      ),
                      child: Text(
                        result!['errors'] == 0
                            ? '${result!['success']} certificado${result!['success'] != 1 ? "s" : ""} generado${result!['success'] != 1 ? "s" : ""} correctamente.'
                            : result!['success'] > 0
                                ? '${result!['success']} generados, ${result!['errors']} error${result!['errors'] != 1 ? "es" : ""}.'
                                : result!['message'] ?? 'Ocurrió un error al generar los certificados.',
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: generating ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: generating || selectedLevel.isEmpty || templatePath == null
                    ? null
                    : () => handleGenerate(setDState),
                child: Text(generating ? 'Generando...' : 'Generar certificados'),
              ),
            ],
          );
          },
        );
      },
    );

  }

  Future<Map<String, dynamic>> _generateCertificates({
    required String templatePath,
    required String level,
    required String date,
    required String format,
    required bool certForAll,
    required void Function(int current, int total, String name) onProgress,
  }) async {
    final students = (certForAll ? _activeStudents : _teacherStudents)
        .where((s) => _gradeMap[_gradeKey(s.id, level)] != null)
        .map((s) => CertificateStudent(
              name: s.name,
              grade: _gradeMap[_gradeKey(s.id, level)],
              level: level,
              teacherName: certForAll ? _teacherName(s.teacherId) : null,
            ))
        .toList();

    if (students.isEmpty) {
      return {'success': 0, 'errors': 1, 'message': 'No hay estudiantes para generar certificados.'};
    }

    final teacherName = certForAll
        ? 'General'
        : (_filterTeacher != null ? _teacherName(_filterTeacher) : 'Sin profesor');

    return await generateCertificates(
      templatePath: templatePath,
      students: students,
      teacherName: teacherName,
      deliveryDate: date,
      format: format,
      onProgress: onProgress,
    );
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filteredStudents;
    final levels = _levelNames;
    final errorCount = _errorKeys.length;
    final dirtyCount = _dirtyKeys.length;
    final filledCells = _filledCellsFor(filtered, levels);
    final totalCells = filtered.length * levels.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final isCompact = constraints.maxWidth < 1120;
        final hp = isMobile ? 12.0 : 24.0;

        return Scaffold(
          body: Stack(
            children: [
              Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hp,
                  isMobile ? AppSpace.sm : AppSpace.xl,
                  hp,
                  0,
                ),
                child: AppPageHeader(
                  title: 'Notas',
                  subtitle: '${filtered.length} estudiantes · ${levels.length} niveles',
                  icon: Icons.grade_outlined,
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                ),
              ),
              // Toolbar + filters
              Padding(
                padding: EdgeInsets.fromLTRB(hp, 0, hp, 0),
                child: isMobile
                  ? _buildMobileToolbar(theme, filtered, filledCells, totalCells, errorCount, dirtyCount)
                  : isCompact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _studentCountBadge(theme, filtered),
                            _filledBadge(theme, filledCells, totalCells),
                            if (errorCount > 0) _errorBadge(theme, errorCount),
                            if (dirtyCount > 0) _dirtyBadge(theme, dirtyCount),
                            FilledButton(
                              onPressed: dirtyCount > 0 && errorCount == 0 ? _saveAll : null,
                              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                              child: Text('Guardar ($dirtyCount)', style: const TextStyle(fontSize: 13)),
                            ),
                            if (_certificatesSupported)
                              FilledButton.tonalIcon(
                                onPressed: _handleCertClick,
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                                icon: const Icon(Icons.workspace_premium_outlined, size: 16),
                                label: const Text('Certificados', style: TextStyle(fontSize: 13)),
                              ),
                            SearchOverlayButton(
                              hintText: 'Buscar estudiante...',
                              initialQuery: _query,
                              onChanged: (v) {
                                _searchCtrl.text = v;
                                _searchCtrl.selection =
                                    TextSelection.collapsed(offset: v.length);
                              },
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: _buildFilterDropdowns(theme, false),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      spacing: 10,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: _searchField(theme)),
                        _studentCountBadge(theme, filtered),
                        _filledBadge(theme, filledCells, totalCells),
                        if (errorCount > 0) _errorBadge(theme, errorCount),
                        if (dirtyCount > 0) _dirtyBadge(theme, dirtyCount),
                        FilledButton(
                          onPressed: dirtyCount > 0 && errorCount == 0 ? _saveAll : null,
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                          child: Text('Guardar ($dirtyCount)', style: const TextStyle(fontSize: 13)),
                        ),
                        if (_certificatesSupported)
                          FilledButton.tonalIcon(
                            onPressed: _handleCertClick,
                            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                            icon: const Icon(Icons.workspace_premium_outlined, size: 16),
                            label: const Text('Certificados', style: TextStyle(fontSize: 13)),
                          ),
                        ..._buildFilterDropdowns(theme, false),
                      ],
                    ),
              ),
          SizedBox(height: isMobile ? 4 : 12),
          // Grade area
          Expanded(
            child: isMobile
                ? Column(
                    children: [
                      _buildLevelTabs(theme, levels),
                      const SizedBox(height: 4),
                      Expanded(
                        child: levels.isEmpty
                            ? const Center(child: Text('No hay niveles'))
                            : PageView.builder(
                                controller: _levelController(levels.length),
                                onPageChanged: (i) {
                                  final idx = i % levels.length;
                                  if (idx != _selectedLevelIndex) {
                                    setState(() => _selectedLevelIndex = idx);
                                  }
                                },
                                itemBuilder: (_, i) => _buildMobileGradeList(
                                  theme,
                                  filtered,
                                  levels,
                                  levelIndex: i % levels.length,
                                ),
                              ),
                      ),
                    ],
                  )
                : Padding(
                    padding: EdgeInsets.fromLTRB(hp, 0, hp, hp),
                    child: AppCard(
                      padding: EdgeInsets.zero,
                      child: _loading
                          ? const AppLoader(label: 'Cargando notas...')
                          : filtered.isEmpty
                              ? const AppEmptyState(
                                  icon: Icons.grade_outlined,
                                  title: 'No hay estudiantes activos',
                                  message: 'Registra o activa estudiantes para calificarlos.',
                                  compact: true,
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _gradeHeader(theme, levels),
                                    Divider(height: 1, color: theme.dividerColor),
                                    Expanded(
                                      child: ListView.builder(
                                        controller: _tableScroll,
                                        itemCount: filtered.length,
                                        itemExtent: _rowExtent,
                                        itemBuilder: (context, i) => _gradeRow(theme, filtered[i], i, levels),
                                      ),
                                    ),
                                    Divider(height: 1, color: theme.dividerColor),
                                    _gradeAverageRow(theme, filtered, levels),
                                  ],
                                ),
                    ),
                  ),
          ),
        ],
      ),
            ],
          ),
        );
    },
  );
}

  Widget _buildMobileToolbar(
    ThemeData theme,
    List<StudentRecord> filtered,
    int filledCells,
    int totalCells,
    int errorCount,
    int dirtyCount,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _studentCountBadge(theme, filtered),
                  _filledBadge(theme, filledCells, totalCells),
                  if (errorCount > 0) _errorBadge(theme, errorCount),
                  if (dirtyCount > 0) _dirtyBadge(theme, dirtyCount),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SearchOverlayButton(
              hintText: 'Buscar estudiante...',
              initialQuery: _query,
              onChanged: (v) {
                _searchCtrl.text = v;
                _searchCtrl.selection =
                    TextSelection.collapsed(offset: v.length);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: AppControlMetrics.controlHeight,
          child: FilledButton(
            onPressed: dirtyCount > 0 && errorCount == 0 ? _saveAll : null,
            child: Text('Guardar ($dirtyCount)', style: const TextStyle(fontSize: 13)),
          ),
        ),
        if (_certificatesSupported) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: AppControlMetrics.controlHeight,
            child: FilledButton.tonalIcon(
              onPressed: _handleCertClick,
              icon: const Icon(Icons.workspace_premium_outlined, size: 16),
              label: const Text('Certificados', style: TextStyle(fontSize: 13)),
            ),
          ),
        ],
        const SizedBox(height: 8),
        AppControlGrid(
          children: _buildFilterDropdowns(theme, true),
        ),
      ],
    );
  }

  Widget _searchField(ThemeData theme) {
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Buscar estudiante...',
        prefixIcon: const Icon(Icons.search, size: 18),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() => _query = '');
                },
              )
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        isDense: true,
      ),
      style: const TextStyle(fontSize: 13),
    );
  }

  Widget _studentCountBadge(ThemeData theme, List<StudentRecord> filtered) {
    return AppBadge(
      '${filtered.length} estudiante${filtered.length != 1 ? "s" : ""}',
      tone: AppTone.info,
      icon: Icons.people_outline,
    );
  }

  Widget _filledBadge(ThemeData theme, int filledCells, int totalCells) {
    return AppBadge(
      '$filledCells/$totalCells',
      tone: AppTone.success,
      icon: Icons.check_circle_outline,
    );
  }

  Widget _errorBadge(ThemeData theme, int errorCount) {
    return AppBadge(
      '$errorCount inválida${errorCount != 1 ? "s" : ""}',
      tone: AppTone.danger,
      icon: Icons.error_outline,
    );
  }

  Widget _dirtyBadge(ThemeData theme, int dirtyCount) {
    return AppBadge(
      '$dirtyCount cambio${dirtyCount != 1 ? "s" : ""}',
      tone: AppTone.primary,
      icon: Icons.edit_outlined,
    );
  }

  List<Widget> _buildFilterDropdowns(ThemeData theme, bool isMobile) {
    return [
      _filterDropdown<int>(
        value: _filterTeacher,
        label: 'Profesor',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _availableTeachers.map((t) => DropdownMenuItem(
          value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        )).toList(),
        onChanged: (v) => setState(() {
          _filterTeacher = v;
          _filterCurso = null;
          _filterLevel = '';
          _filterModality = '';
          final cursos = _availableCursos;
          final mods = _availableModalities;
          if (cursos.length == 1) _filterCurso = cursos[0].id;
          if (mods.length == 1) _filterModality = mods[0];
        }),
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
        items: _levelNames.map((l) => DropdownMenuItem(value: l, child: Text(l, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(),
        onChanged: (v) => setState(() => _filterLevel = v ?? ''),
      ),
      _filterDropdown<String>(
        value: _filterModality.isEmpty ? null : _filterModality,
        label: 'Modalidad',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _availableModalities.map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13)))).toList(),
        onChanged: (v) => setState(() => _filterModality = v ?? ''),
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
    final field = DropdownButtonFormField<T>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        isDense: true,
      ),
      items: [DropdownMenuItem<T>(value: null, child: const Text('Todos', style: TextStyle(fontSize: 13))), ...items],
      onChanged: disabled ? null : onChanged,
    );
    // `expanded`: el padre (Expanded/AppControlGrid) decide el ancho.
    if (expanded) return field;
    return SizedBox(width: 140, child: field);
  }

  Widget _buildLevelTabs(ThemeData theme, List<String> levels) {
    if (levels.isNotEmpty && _selectedLevelIndex >= levels.length) {
      _selectedLevelIndex = 0;
    }
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (int i = 0; i < levels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(levels[i], style: const TextStyle(fontSize: 12)),
                selected: i == _selectedLevelIndex,
                onSelected: (_) => _goToLevel(i),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMobileGradeList(
    ThemeData theme,
    List<StudentRecord> filtered,
    List<String> levels, {
    int? levelIndex,
  }) {
    final index = levelIndex ?? _selectedLevelIndex;
    if (levels.isEmpty || index >= levels.length) {
      return const Center(child: Text('No hay niveles'));
    }
    final selectedLevel = levels[index];
    return filtered.isEmpty
        ? const Center(child: Text('No hay estudiantes activos'))
        : ListView.builder(
            itemCount: filtered.length,
            itemExtent: 56,
            itemBuilder: (context, i) {
            final s = filtered[i];
            final key = _gradeKey(s.id, selectedLevel);
            final val = _gradeMap[key];
            final isError = _errorKeys.contains(key);
            return Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: theme.dividerColor)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Text('${i + 1}',
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withValues(alpha: 0.47), fontWeight: FontWeight.w500)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(s.name, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: theme.colorScheme.onSurface)),
                      ),
                      Text(_teacherName(s.teacherId),
                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.39))),
                      const SizedBox(width: 8),
                      _gradeStepper(key, val, isError),
                    ],
                  ),
                ),
              );
            },
          );
  }

  Widget _gradeStepper(String key, double? val, bool isError) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final isDirty = _dirtyKeys.contains(key);
    final borderColor = isError
        ? colors.danger
        : isDirty
            ? colors.warning
            : theme.colorScheme.outline;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: borderColor, width: isDirty ? 2 : 1),
        borderRadius: BorderRadius.circular(8),
        color: isDirty ? colors.warningSurface : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => _adjustGrade(key, val, -10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Icon(Icons.remove, size: 18, color: theme.colorScheme.onSurface),
            ),
          ),
          GestureDetector(
            onTap: () => _editGradeDialog(key, val),
            child: Container(
              constraints: const BoxConstraints(minWidth: 44),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                border: Border.symmetric(
                  vertical: BorderSide(color: borderColor),
                ),
              ),
              child: Text(
                val != null ? val.toInt().toString() : '—',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: isError
                      ? colors.danger
                      : val != null
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurface.withValues(alpha: 0.39),
                ),
              ),
            ),
          ),
          InkWell(
            onTap: () => _adjustGrade(key, val, 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Icon(Icons.add, size: 18, color: theme.colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  void _adjustGrade(String key, double? current, int delta) {
    final parts = key.split('|');
    final studentId = int.parse(parts[0]);
    final level = parts.sublist(1).join('|');
    final newVal = ((current ?? 0) + delta).clamp(1, 100).toDouble();
    _setGrade(studentId, level, newVal.toInt().toString());
  }

  Future<void> _editGradeDialog(String key, double? current) async {
    final parts = key.split('|');
    final studentId = int.parse(parts[0]);
    final level = parts.sublist(1).join('|');
    final value = current?.toInt().toString() ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _GradeEditDialog(initialValue: value, level: level),
    );
    if (result != null && mounted) {
      _setGrade(studentId, level, result);
    }
  }

  Widget _gradeRowLayout(Widget cNum, Widget cStudent, Widget cProf, List<Widget> levelCells) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(width: 36, child: cNum),
          Expanded(flex: 3, child: cStudent),
          Expanded(flex: 2, child: cProf),
          for (final c in levelCells)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: c,
              ),
            ),
        ],
      ),
    );
  }

  Widget _gradeHeader(ThemeData theme, List<String> levels) {
    return SizedBox(
      height: 44,
      child: _gradeRowLayout(
        const Text('#', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)),
        const Text('Estudiante', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)),
        const Text('Profesor', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)),
        levels.map((lv) {
          final isLevelFiltered = _filterLevel.isNotEmpty && lv == _filterLevel;
          return Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: isLevelFiltered ? AppColors.of(context).warningSurface : null,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(lv, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 10)),
          );
        }).toList(),
      ),
    );
  }

  Widget _gradeRowName(ThemeData theme, String name, bool focused) {
    final isDark = theme.brightness == Brightness.dark;
    if (!focused) {
      return Text(
        name,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      Colors.white.withValues(alpha: 0.12),
                      Colors.white.withValues(alpha: 0.04),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.55),
                      Colors.white.withValues(alpha: 0.18),
                    ],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.25)
                  : theme.colorScheme.primary.withValues(alpha: 0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.primary.withValues(alpha: 0.18),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Text(
            name,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : Colors.black,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _gradeRow(ThemeData theme, StudentRecord s, int i, List<String> levels) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: _gradeRowLayout(
        Text('${i + 1}', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w500)),
        _gradeRowName(theme, s.name, _focusedStudentId == s.id),
        Text(_teacherName(s.teacherId), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
        levels.map((lv) {
          final key = _gradeKey(s.id, lv);
          final val = _gradeMap[key];
          final isDirty = _dirtyKeys.contains(key);
          final isError = _errorKeys.contains(key);
          final isLevelFiltered = _filterLevel.isNotEmpty && lv == _filterLevel;
          final ctrl = _cellCtrl(key, val);
          final cellFn = _cellFocusNode(key);
          return TextField(
            focusNode: cellFn,
            controller: ctrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              hintText: '—',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(
                  color: isError
                      ? colors.danger
                      : isDirty
                          ? colors.warning
                          : theme.colorScheme.outlineVariant,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(
                  color: isError
                      ? colors.danger
                      : val != null
                          ? colors.success
                          : theme.colorScheme.outlineVariant,
                  width: val != null ? 2 : 1,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              isDense: true,
              filled: true,
              fillColor: isError
                  ? colors.dangerSurface
                  : isDirty
                      ? colors.warningSurface
                      : isLevelFiltered
                          ? colors.warningSurface
                          : val != null
                              ? colors.successSurface
                              : null,
            ),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isError ? colors.danger : theme.colorScheme.onSurface,
            ),
            onChanged: (v) => _setGrade(s.id, lv, v),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
          );
        }).toList(),
      ),
    );
  }

  Widget _gradeAverageRow(ThemeData theme, List<StudentRecord> filtered, List<String> levels) {
    final colors = AppColors.of(context);
    return Container(
      height: 44,
      color: theme.colorScheme.surfaceContainerLow,
      child: _gradeRowLayout(
        const SizedBox(),
        Text('Promedio',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            )),
        const SizedBox(),
        levels.map((lv) {
          final avg = _levelAvg(filtered, lv);
          final isLevelFiltered = _filterLevel.isNotEmpty && lv == _filterLevel;
          return Container(
            alignment: Alignment.center,
            color: isLevelFiltered ? colors.warningSurface : null,
            child: Text(avg != null ? avg.toStringAsFixed(0) : '—',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: avg != null ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                )),
          );
        }).toList(),
      ),
    );
  }
}

class _GradeEditDialog extends StatefulWidget {
  final String initialValue;
  final String level;
  const _GradeEditDialog({required this.initialValue, required this.level});

  @override
  State<_GradeEditDialog> createState() => _GradeEditDialogState();
}

class _GradeEditDialogState extends State<_GradeEditDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogFrame(
      title: 'Nota · ${widget.level}',
      subtitle: 'Ingresa una calificación de 1 a 100',
      icon: Icons.edit_outlined,
      maxWidth: 320,
      content: TextField(
        controller: _ctrl,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Nota (1-100)'),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('Aceptar')),
      ],
    );
  }
}
