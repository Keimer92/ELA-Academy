import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/certificate_service.dart';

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
  final _searchFocus = FocusNode();
  Timer? _searchDebounce;
  bool _searchExpanded = false;
  String _query = '';
  int? _filterTeacher;
  bool _filterTeacherLocked = false;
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
  int? _focusedStudentId;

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

  List<String> get _levelNames => _levels.map((l) => l.name).toList();

  List<StudentRecord> get _teacherStudents =>
      _filterTeacher != null
          ? _activeStudents.where((s) => s.teacherId == _filterTeacher).toList()
          : _activeStudents;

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

  List<CursoRecord> get _availableCursos =>
      _filterTeacher != null
          ? _cursos.where((c) => c.teacherId == _filterTeacher).toList()
          : _cursos;

  List<StudentRecord> get _filteredStudents {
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

  List<TeacherWithCount> get _availableTeachers =>
      _teachers.where((t) => _activeStudents.any((s) => s.teacherId == t.id)).toList();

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
    _searchFocus.dispose();
    _tableScroll.dispose();
    _disposeCellCtrls();
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notas guardadas'), behavior: SnackBarBehavior.floating),
      );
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
    if (_filterTeacher == null) {
      final forAll = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('🎓 Generar Certificados'),
          content: const Text('No has seleccionado un profesor. ¿Qué deseas hacer?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Seleccionar profesor'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Generar para todos'),
            ),
          ],
        ),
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
    return showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Seleccionar profesor'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (options.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay profesores con estudiantes activos.'),
            )
          else
            for (final t in options)
              SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(t.id),
                child: Text(_teacherName(t.id)),
              ),
        ],
      ),
    );
  }

  Future<void> _openCertificateModal({required bool certForAll}) async {
    String? templatePath;
    final savedTemplate = await getSetting('certificate_last_template');
    if (!mounted) return;
    if (savedTemplate != null && savedTemplate.isNotEmpty && File(savedTemplate).existsSync()) {
      templatePath = savedTemplate;
    }
    String selectedLevel = '';
    String format = 'pdf';
    final dateCtrl = TextEditingController(text: _getSaturdayDate());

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
              date: dateCtrl.text.trim(),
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
            final certCandidates = certForAll
                ? _activeStudents
                : (_filterTeacher != null ? _teacherStudents : _activeStudents);
            final certLevels = _levelNames.where((l) {
              final graded = certCandidates
                  .where((s) => _gradeMap[_gradeKey(s.id, l)] != null)
                  .length;
              return certCandidates.isNotEmpty && graded * 2 >= certCandidates.length;
            }).toList();
            final gradedStudents = selectedLevel.isEmpty
                ? certCandidates
                : certCandidates
                    .where((s) => _gradeMap[_gradeKey(s.id, selectedLevel)] != null)
                    .toList();
            final studentCount = gradedStudents.length;
            return AlertDialog(
            title: const Text('🎓 Generar certificados'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Text(
                    certForAll ? 'Todos los profesores' : 'Profesor: ${_teacherName(_filterTeacher)}',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Generará un PowerPoint con $studentCount slides, una por estudiante. Use los placeholders en su plantilla: ((NOMBRE)), ((NOTA)), ((NIVEL)), ((PROFESOR)), ((FECHA)).\n\nFormato del texto según el placeholder: ((NOMBRE)) = PEDRO, ((nombre)) = pedro, ((Nombre)) = Pedro.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 16),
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
                      style: TextStyle(fontSize: 12, color: Colors.orange.shade700),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: dateCtrl,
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
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.amber.shade200),
                        ),
                        child: const Text(
                          'ℹ️ Exportar requiere tener PowerPoint instalado en tu sistema',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFF92400E)),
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
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                  if (result != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: result!['errors'] == 0
                            ? Colors.green.shade50
                            : (result!['success'] > 0 ? Colors.amber.shade50 : Colors.red.shade50),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        result!['errors'] == 0
                            ? '✅ ${result!['success']} certificado${result!['success'] != 1 ? "s" : ""} generado${result!['success'] != 1 ? "s" : ""} correctamente.'
                            : result!['success'] > 0
                                ? '⚠️ ${result!['success']} generados, ${result!['errors']} error${result!['errors'] != 1 ? "es" : ""}.'
                                : result!['message'] ?? '❌ Ocurrió un error al generar los certificados.',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ),
            actions: [
              TextButton(
                onPressed: generating ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  disabledBackgroundColor: Theme.of(ctx).colorScheme.onSurface.withValues(alpha: 0.12),
                  disabledForegroundColor: Theme.of(ctx).colorScheme.onSurface.withValues(alpha: 0.38),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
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

    await Future<void>.delayed(const Duration(milliseconds: 400));
    dateCtrl.dispose();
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
              // Toolbar + filters
              Padding(
                padding: EdgeInsets.fromLTRB(hp, isMobile ? 8 : 20, hp, 0),
                child: isCompact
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
                            if (defaultTargetPlatform == TargetPlatform.windows)
                              FilledButton.tonalIcon(
                                onPressed: _handleCertClick,
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                                icon: const Icon(Icons.workspace_premium_outlined, size: 16),
                                label: const Text('Certificados', style: TextStyle(fontSize: 13)),
                              ),
                            InkWell(
                              onTap: () {
                                setState(() => _searchExpanded = true);
                                _searchFocus.requestFocus();
                              },
                              child: Container(
                                width: 40, height: 40,
                                decoration: BoxDecoration(
                                  border: Border.all(color: theme.dividerColor),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.search, size: 20),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: _buildFilterDropdowns(theme, true),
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
                        if (defaultTargetPlatform == TargetPlatform.windows)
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
                      Expanded(child: _buildMobileGradeList(theme, filtered, levels)),
                    ],
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: hp),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : filtered.isEmpty
                              ? const Center(child: Text('No hay estudiantes activos'))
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
              if (isCompact && _searchExpanded)
                Positioned(
                  top: 0, left: 0, right: 0,
                  child: Material(
                    elevation: 4,
                    child: SafeArea(
                      bottom: false,
                      child: SizedBox(
                        height: 52,
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back),
                              onPressed: () {
                                setState(() => _searchExpanded = false);
                                _searchCtrl.clear();
                                _query = '';
                              },
                            ),
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                focusNode: _searchFocus,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  hintText: 'Buscar estudiante...',
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                                style: const TextStyle(fontSize: 15),
                              ),
                            ),
                            if (_query.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
    },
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.people_outline, size: 15, color: Colors.blue.shade700),
          const SizedBox(width: 5),
          Text('${filtered.length}',
              style: TextStyle(color: Colors.blue.shade700, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _filledBadge(ThemeData theme, int filledCells, int totalCells) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 15, color: Colors.green.shade700),
          const SizedBox(width: 5),
          Text('$filledCells/$totalCells',
              style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _errorBadge(ThemeData theme, int errorCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        border: Border.all(color: Colors.red.shade300),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 15, color: Colors.red.shade700),
          const SizedBox(width: 5),
          Text('$errorCount inválida${errorCount != 1 ? "s" : ""}',
              style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _dirtyBadge(ThemeData theme, int dirtyCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.edit_outlined, size: 15, color: theme.colorScheme.primary),
          const SizedBox(width: 5),
          Text('$dirtyCount cambio${dirtyCount != 1 ? "s" : ""}',
              style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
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
    final width = expanded ? 165.0 : 140.0;
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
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
      ),
    );
  }

  Widget _buildLevelTabs(ThemeData theme, List<String> levels) {
    if (_selectedLevelIndex >= levels.length) _selectedLevelIndex = 0;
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
                onSelected: (_) => setState(() => _selectedLevelIndex = i),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMobileGradeList(ThemeData theme, List<StudentRecord> filtered, List<String> levels) {
    if (levels.isEmpty || _selectedLevelIndex >= levels.length) {
      return const Center(child: Text('No hay niveles'));
    }
    final selectedLevel = levels[_selectedLevelIndex];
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
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(120), fontWeight: FontWeight.w500)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(s.name, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: theme.colorScheme.onSurface)),
                      ),
                      Text(_teacherName(s.teacherId),
                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(100))),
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
    final isDirty = _dirtyKeys.contains(key);
    final borderColor = isError
        ? Colors.red
        : isDirty
            ? Colors.amber.shade600
            : theme.colorScheme.outline;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: borderColor, width: isDirty ? 2 : 1),
        borderRadius: BorderRadius.circular(8),
        color: isDirty ? Colors.amber.shade50 : null,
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
                  color: isError ? Colors.red : val != null ? theme.colorScheme.onSurface : theme.colorScheme.onSurface.withAlpha(100),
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
              color: isLevelFiltered ? Colors.amber.shade100 : null,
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
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: _gradeRowLayout(
        Text('${i + 1}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500)),
        _gradeRowName(theme, s.name, _focusedStudentId == s.id),
        Text(_teacherName(s.teacherId), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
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
                  color: isError ? Colors.red : isDirty ? Colors.amber : Colors.grey.shade300,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(
                  color: isError ? Colors.red : val != null ? Colors.green : Colors.grey.shade300,
                  width: val != null ? 2 : 1,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              isDense: true,
              filled: true,
              fillColor: isError
                  ? Colors.red.shade50
                  : isDirty
                      ? Colors.amber.shade50
                      : isLevelFiltered
                          ? Colors.amber.shade50
                          : val != null
                              ? Colors.green.shade50
                              : null,
            ),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isError ? Colors.red : Colors.black87,
            ),
            onChanged: (v) => _setGrade(s.id, lv, v),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
          );
        }).toList(),
      ),
    );
  }

  Widget _gradeAverageRow(ThemeData theme, List<StudentRecord> filtered, List<String> levels) {
    return Container(
      height: 44,
      color: Colors.grey.shade50,
      child: _gradeRowLayout(
        const SizedBox(),
        const Text('Promedio', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Colors.grey)),
        const SizedBox(),
        levels.map((lv) {
          final avg = _levelAvg(filtered, lv);
          final isLevelFiltered = _filterLevel.isNotEmpty && lv == _filterLevel;
          return Container(
            alignment: Alignment.center,
            color: isLevelFiltered ? Colors.amber.shade50 : null,
            child: Text(avg != null ? avg.toStringAsFixed(0) : '—',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: avg != null ? theme.colorScheme.primary : Colors.grey,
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
    return AlertDialog(
      title: Text('Nota — ${widget.level}'),
      content: TextField(
        controller: _ctrl,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Nota (1-100)',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('Aceptar')),
      ],
    );
  }
}
