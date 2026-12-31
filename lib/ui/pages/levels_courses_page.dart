import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/analytics.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../components/confirm_dialog.dart';
import '../design/app_badge.dart';
import '../design/app_card.dart';
import '../design/app_control_layout.dart';
import '../design/app_dialog.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_page_header.dart';
import '../design/app_row_actions.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Niveles + Cursos en una sola pantalla.
///
/// Los niveles son de solo lectura: son los 10 niveles por defecto. Un curso es
/// una generación por modalidad (año inicio/fin) que abarca todos los niveles;
/// cada estudiante lleva su nivel dentro del curso.
class LevelsCoursesPage extends ConsumerStatefulWidget {
  const LevelsCoursesPage({super.key});

  @override
  ConsumerState<LevelsCoursesPage> createState() => _LevelsCoursesPageState();
}

class _LevelsCoursesPageState extends ConsumerState<LevelsCoursesPage> {
  List<LevelRecord> _levels = [];
  List<ModalityRecord> _modalities = [];
  List<CursoRecord> _cursos = [];
  List<StudentRecord> _students = [];
  List<TeacherWithCount> _teachers = [];
  int _cycleMonths = 3;
  int _durationYears = 3;
  bool _loading = true;
  bool _seeded = false;

  CursoRecord? _editingCurso;
  final _formKey = GlobalKey<FormState>();
  final _cursosScrollCtrl = ScrollController();
  final _startCtrl = TextEditingController();
  final _endCtrl = TextEditingController();
  final Set<int> _newEnroll = {};
  String? _formModality;
  int? _formStartYear;
  int? _formEndYear;

  /// Panel visible en móvil: 0 = Cursos, 1 = Niveles. El PageView es infinito,
  /// así que se desliza de uno a otro sin tope en ninguna dirección.
  int _section = 0;
  static const int _loopStart = 2000;
  late final PageController _pageCtrl = PageController(initialPage: _loopStart);

  /// Al cambiar el ancho (rotar o simular otra densidad) el `PageView`
  /// recalcula la página desde los píxeles y puede saltar de panel.
  double? _lastWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.sizeOf(context).width;
    if (_lastWidth != null && _lastWidth != width) {
      final page = (_pageCtrl.hasClients
              ? (_pageCtrl.page ?? _loopStart.toDouble())
              : _loopStart.toDouble())
          .round();
      final target = page - (page % 2) + _section;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageCtrl.hasClients) _pageCtrl.jumpToPage(target);
      });
    }
    _lastWidth = width;
  }

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  @override
  void dispose() {
    dataChangeCallbacks.remove(_onDataChange);
    _pageCtrl.dispose();
    _cursosScrollCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      getAllCursos(),
      getLevels(),
      getModalities(),
      getAllStudents(),
      getTeachers(),
      getLevelCycleMonths(),
      getCourseDurationYears(),
    ]);
    if (!mounted) return;
    final cycle = results[5] as int;
    final duration = results[6] as int;
    final user = ref.read(authStateProvider);
    // Staff no docente: -1 no coincide con ningún estudiante, así que no ve datos
    // de otros profesores.
    final staffTeacherId =
        (user != null && !user.isAdmin) ? (user.teacherId ?? -1) : null;
    setState(() {
      _cursos = results[0] as List<CursoRecord>;
      _levels = results[1] as List<LevelRecord>;
      _modalities = results[2] as List<ModalityRecord>;
      _students = (results[3] as List<StudentRecord>)
          .where((s) => s.status != 'inactive')
          .where((s) => staffTeacherId == null || s.teacherId == staffTeacherId)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _teachers = results[4] as List<TeacherWithCount>;
      _cycleMonths = cycle;
      _durationYears = duration;
      _loading = false;
    });
    if (!_seeded && _editingCurso == null) {
      _seeded = true;
      _startNewCurso();
    }
  }

  /// Profesor propio de una cuenta admin que además es profesor: sus
  /// desplegables de profesor arrancan en él, sin quitarle acceso a los demás.
  int? get _defaultTeacherId {
    final user = ref.read(authStateProvider);
    if (user == null || !user.isAdmin || !user.isTeacher) return null;
    return resolveOwnTeacherId(user, _teachers);
  }

  // ── Datos derivados ──

  int _studentsAtLevel(String level) =>
      _students.where((s) => s.level == level).length;

  int _enrolledIn(CursoRecord c) =>
      _students.where((s) => s.cursoId == c.id).length;

  bool _matchesForm(StudentRecord s) =>
      _formModality == null || s.modality == null || s.modality == _formModality;

  List<StudentRecord> get _unassigned =>
      _students.where((s) => s.cursoId == null && _matchesForm(s)).toList();

  List<StudentRecord> _studentsIn(CursoRecord c) =>
      _students.where((s) => s.cursoId == c.id).toList();

  DateTime? _levelStart(StudentRecord s) {
    final raw = s.levelStartedAt ?? s.enrollmentDate ?? s.createdAt;
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    return parsed?.toLocal() ??
        DateTime.tryParse(raw.length >= 10 ? raw.substring(0, 10) : raw);
  }

  /// El estudiante ya cumplió la cadencia (3 meses por defecto) en su nivel actual.
  bool _isDueForPromotion(StudentRecord s) {
    final start = _levelStart(s);
    if (start == null) return false;
    final due = DateTime(start.year, start.month + _cycleMonths, start.day);
    return !DateTime.now().isBefore(due);
  }

  List<StudentRecord> _dueIn(CursoRecord c) =>
      _studentsIn(c).where(_isDueForPromotion).toList();

  /// Niveles realmente presentes en el curso (pueden ser varios si los
  /// profesores avanzan a distinto ritmo).
  List<String> _levelsIn(CursoRecord c) {
    final seen = <String>{};
    for (final s in _studentsIn(c)) {
      final l = s.level;
      if (l != null && l.isNotEmpty) seen.add(l);
    }
    return _levels.where(seen.contains).map((l) => l.name).toList();
  }

  /// Profesores con estudiantes en el curso, cuántos lleva cada uno y en qué
  /// niveles están (pueden ser varios si avanza a distinto ritmo).
  List<(String, int, List<String>)> _teachersIn(CursoRecord c) {
    final counts = <int?, int>{};
    final levels = <int?, Set<String>>{};
    for (final s in _studentsIn(c)) {
      counts[s.teacherId] = (counts[s.teacherId] ?? 0) + 1;
      final l = s.level;
      if (l != null && l.isNotEmpty) {
        levels.putIfAbsent(s.teacherId, () => <String>{}).add(l);
      }
    }
    final names = {for (final t in _teachers) t.id: t.name};
    final order = {for (var i = 0; i < _levels.length; i++) _levels[i].name: i};
    List<String> levelsOf(int? id) {
      final set = levels[id];
      if (set == null || set.isEmpty) return const [];
      return set.toList()
        ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    }

    return counts.entries
        .map((e) => (
              e.key == null
                  ? 'Sin profesor'
                  : (names[e.key] ?? 'Profesor #${e.key}'),
              e.value,
              levelsOf(e.key),
            ))
        .toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  String _nextLevelAfter(String? current) {
    final idx = _levels.indexWhere((l) => l.name == current);
    if (idx < 0) return _levels.isEmpty ? '' : _levels.first.name;
    return _levels[(idx + 1).clamp(0, _levels.length - 1)].name;
  }

  // ── Formulario ──

  /// El nombre del curso no se escribe: se deriva de la modalidad y los años.
  String get _autoName =>
      'Curso ${_formModality ?? '?'} ${_formStartYear ?? '?'} - ${_formEndYear ?? '?'}';

  void _startNewCurso() {
    final year = DateTime.now().year;
    // 3 años calendario = 2026, 2027, 2028 → el fin es inicio + 2.
    final end = year + _durationYears - 1;
    setState(() {
      _editingCurso = null;
      _formModality = _modalities.isNotEmpty ? _modalities.first.name : null;
      _formStartYear = year;
      _formEndYear = end;
      _startCtrl.text = year.toString();
      _endCtrl.text = end.toString();
      _newEnroll
        ..clear()
        ..addAll(_unassigned.map((s) => s.id));
    });
  }

  void _startEditCurso(CursoRecord c) {
    setState(() {
      _editingCurso = c;
      _formModality = c.modality;
      _formStartYear = c.startYear;
      _formEndYear = c.endYear;
      _startCtrl.text = c.startYear?.toString() ?? '';
      _endCtrl.text = c.endYear?.toString() ?? '';
      _newEnroll.clear();
    });
    // El formulario está arriba de la lista de cursos: sin esto, al pulsar
    // «Editar» desde una fila inferior no se ve ningún cambio. En móvil,
    // además, hay que volver al panel de Cursos si el usuario está en Niveles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_section != 0) _goToSection(0);
      if (_cursosScrollCtrl.hasClients) {
        _cursosScrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _saveCurso() async {
    if (!_formKey.currentState!.validate()) return;
    if (_formModality == null) {
      _snack('Selecciona la modalidad');
      return;
    }
    if (_formEndYear == null || _formStartYear == null) {
      _snack('Revisa los años de inicio y fin');
      return;
    }
    // 3 años calendario = 2026-2028: el fin es inicio + (duración - 1).
    if (_formEndYear! - _formStartYear! != _durationYears - 1) {
      _snack('Un curso dura $_durationYears años (ej. $_formStartYear-${_formStartYear! + _durationYears - 1})');
      return;
    }
    final duplicate = await cursoDuplicado(
      modality: _formModality,
      startYear: _formStartYear,
      endYear: _formEndYear,
      excludeId: _editingCurso?.id,
    );
    if (!mounted) return;
    if (duplicate) {
      _snack('Ya existe un curso con esa modalidad y esos años');
      return;
    }
    final name = _autoName;
    if (_editingCurso != null) {
      await updateCurso(_editingCurso!.id,
        name: name,
        modality: _formModality,
        startYear: _formStartYear,
        endYear: _formEndYear,
      );
      if (mounted) _snack('Curso "$name" actualizado');
    } else {
      final newId = await createCurso(
        name: name,
        modality: _formModality,
        startYear: _formStartYear,
        endYear: _formEndYear,
      );
      await setCursoActive(newId);
      for (final id in _newEnroll) {
        await setStudentCurso(id, newId);
      }
      Analytics.capture('course_created', {
        'enrolled_count': _newEnroll.length,
      });
      if (mounted) _snack('Curso "$name" creado');
    }
    await _load();
    _startNewCurso();
  }

  Future<void> _activateCurso(int cursoId) async {
    await setCursoActive(cursoId);
    await _load();
  }

  Future<void> _closeCurso(CursoRecord c) async {
    final ok = await ConfirmDialog.show(context,
      title: 'Cerrar curso',
      message: '¿Cerrar el curso "${c.name}"?\nLos estudiantes seguirán asignados a él; podrás moverlos a otro curso con la opción Matricular.',
      confirmText: 'Cerrar',
    );
    if (ok == true) {
      await closeCurso(c.id);
      await _load();
    }
  }

  Future<void> _deleteCurso(CursoRecord c) async {
    final activos = await countActiveStudentsInCurso(c.id);
    if (!mounted) return;
    if (activos > 0) {
      await showAppDialog<void>(
        context,
        title: 'No se puede eliminar',
        subtitle: c.name,
        icon: Icons.block_outlined,
        destructive: true,
        maxWidth: 420,
        content: Text(
          'Este curso tiene $activos estudiante(s) activo(s). '
          'Muévelos a otro curso o retíralos antes de eliminarlo.',
        ),
        actions: [
          TextButton(
            onPressed: () => closeAppDialog(context),
            child: const Text('Entendido'),
          ),
          FilledButton(
            onPressed: () {
              closeAppDialog(context);
              _manageCursoStudents(c);
            },
            child: const Text('Matricular estudiantes'),
          ),
        ],
      );
      return;
    }
    final ok = await ConfirmDialog.show(context,
      title: 'Eliminar curso',
      message: '¿Eliminar permanentemente el curso "${c.name}"?\nLos estudiantes retirados o graduados quedarán sin curso asignado.',
      confirmText: 'Eliminar',
    );
    if (ok != true) return;
    try {
      await deleteCurso(c.id);
    } on StateError catch (e) {
      if (mounted) _snack(e.message);
    }
    await _load();
  }

  Future<void> _pickEnrollForNew() async {
    final selected = await _showEnrollPicker(
      title: 'Matricular en el curso nuevo',
      students: _unassigned,
      initial: _newEnroll,
    );
    if (selected == null) return;
    setState(() {
      _newEnroll
        ..clear()
        ..addAll(selected);
    });
  }

  Future<void> _showLevelDialog(CursoRecord c, {bool promote = false}) async {
    final inCourse = _studentsIn(c);
    if (inCourse.isEmpty) {
      _snack('Este curso todavía no tiene estudiantes');
      return;
    }
    final teacherIds = <int>{
      for (final s in inCourse)
        if (s.teacherId != null) s.teacherId!,
    };
    final teacherNames = {for (final t in _teachers) t.id: t.name};
    final ownId = _defaultTeacherId;
    var teacherSel =
        (ownId != null && teacherIds.contains(ownId)) ? ownId : -1;

    // Nivel efectivo de cada estudiante: refleja lo aplicado sin cerrar el modal.
    final levelsById = <int, String?>{for (final s in inCourse) s.id: s.level};

    List<StudentRecord> filtered() => teacherSel == -1
        ? inCourse
        : inCourse.where((s) => s.teacherId == teacherSel).toList();

    String groupLevel() {
      final counts = <String, int>{};
      for (final s in filtered()) {
        final l = levelsById[s.id];
        if (l != null && l.isNotEmpty) counts[l] = (counts[l] ?? 0) + 1;
      }
      if (counts.isEmpty) {
        return _levels.isEmpty ? '' : _levels.first.name;
      }
      return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    }

    var target = _nextLevelAfter(groupLevel());
    var busy = false;
    String? status;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final list = filtered();
          final changing =
              list.where((s) => levelsById[s.id] != target).length;

          Future<void> apply() async {
            if (busy) return;
            final ids = list.map((s) => s.id).toList();
            if (ids.isEmpty) return;
            setD(() => busy = true);
            await setStudentsLevel(ids, target);
            if (!ctx.mounted) return;
            setD(() {
              for (final id in ids) {
                levelsById[id] = target;
              }
              status = '${ids.length} estudiante(s) en $target';
              busy = false;
            });
          }

          return AppDialogFrame(
            title: promote ? 'Promover nivel' : 'Nivel del grupo',
            subtitle: c.name,
            icon: Icons.trending_up_rounded,
            maxWidth: 440,
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'El curso agrupa la generación; el nivel lo lleva cada estudiante.',
                    style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  if (teacherIds.length > 1) ...[
                    DropdownButtonFormField<int>(
                      initialValue: teacherSel,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Profesor',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: -1, child: Text('Todos los profesores')),
                        ...teacherIds.map((id) => DropdownMenuItem(
                              value: id,
                              child: Text(teacherNames[id] ?? 'Profesor'),
                            )),
                      ],
                      onChanged: (v) => setD(() {
                        teacherSel = v ?? -1;
                        target = _nextLevelAfter(groupLevel());
                        status = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    // El nivel destino se recalcula al cambiar de profesor; la
                    // clave fuerza a reflejar el valor nuevo en el desplegable.
                    key: ValueKey('nivel_$target'),
                    initialValue: _levels.any((l) => l.name == target) ? target : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Nivel destino',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: _levels
                        .map((l) => DropdownMenuItem(value: l.name, child: Text(l.name)))
                        .toList(),
                    onChanged: (v) => setD(() {
                      if (v != null) {
                        target = v;
                        status = null;
                      }
                    }),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    changing == 0
                        ? '${list.length} estudiante(s) ya están en $target (se reinicia el contador)'
                        : '$changing de ${list.length} estudiante(s) pasarán a $target',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        AppIcon(
                          Icons.check_circle_outline,
                          size: 15,
                          color: AppColors.of(ctx).success,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            status!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.of(ctx).success,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: busy ? null : apply,
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(promote ? 'Promover' : 'Aplicar'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _manageCursoStudents(CursoRecord c) async {
    // Solo estudiantes sin curso o ya inscritos en este curso. Para mover a alguien
    // desde otro curso primero hay que desmatricularlo allí.
    final candidates = _students
        .where((s) => s.cursoId == null || s.cursoId == c.id)
        .toList();
    final selected = await _showEnrollPicker(
      title: 'Estudiantes · ${c.name}',
      students: candidates,
      initial: {for (final s in candidates) if (s.cursoId == c.id) s.id},
      showCurrentCourse: true,
      courseModality: c.modality,
    );
    if (selected == null) return;
    for (final s in candidates) {
      final was = s.cursoId == c.id;
      final nowIn = selected.contains(s.id);
      if (was != nowIn) {
        await setStudentCurso(s.id, nowIn ? c.id : null);
      }
    }
    await _load();
  }

  /// Transfiere el grupo de un profesor (no todo el curso) a otro curso.
  Future<void> _transferCurso(CursoRecord c) async {
    final source = _studentsIn(c);
    if (source.isEmpty) {
      _snack('Este curso no tiene estudiantes');
      return;
    }
    final others = _cursos.where((o) => o.id != c.id).toList()
      ..sort((a, b) {
        final aActive = a.status == 'active' ? 0 : 1;
        final bActive = b.status == 'active' ? 0 : 1;
        if (aActive != bActive) return aActive - bActive;
        return (b.startYear ?? 0).compareTo(a.startYear ?? 0);
      });
    if (others.isEmpty) {
      _snack('No hay otro curso para transferir');
      return;
    }
    final teacherNames = {for (final t in _teachers) t.id: t.name};
    final ids = <int>{
      for (final s in source)
        if (s.teacherId != null) s.teacherId!,
    };
    final hasNoTeacher = source.any((s) => s.teacherId == null);
    // 0 = sin profesor; los ids reales son > 0.
    final options = <int>[if (hasNoTeacher) 0, ...ids];
    final ownId = _defaultTeacherId;
    int? teacherSel = options.length == 1
        ? options.first
        : (ownId != null && options.contains(ownId) ? ownId : null);
    int? destId;

    final picked = await showAppDialog<(int, int)>(
      context,
      title: 'Transferir grupo',
      subtitle: 'Desde ${c.name}',
      icon: Icons.swap_horiz_rounded,
      maxWidth: 460,
      content: StatefulBuilder(
        builder: (ctx, setD) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              initialValue: teacherSel,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Profesor',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: options.map((id) {
                final name = id == 0
                    ? 'Sin profesor'
                    : (teacherNames[id] ?? 'Profesor #$id');
                final count = source
                    .where((s) =>
                        id == 0 ? s.teacherId == null : s.teacherId == id)
                    .length;
                return DropdownMenuItem(
                  value: id,
                  child: Text(
                    '$name · $count est',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (v) => setD(() => teacherSel = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: destId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Curso destino',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: others
                  .map((o) => DropdownMenuItem(
                        value: o.id,
                        child: Text(
                          '${o.name}'
                          '${o.status == 'active' ? '' : ' (cerrado)'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (v) => setD(() => destId = v),
            ),
            const SizedBox(height: 10),
            Text(
              'Se transfiere solo el grupo del profesor elegido.',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: teacherSel == null || destId == null
              ? null
              : () => closeAppDialog(context, (destId!, teacherSel!)),
          child: const Text('Continuar'),
        ),
      ],
    );
    if (picked == null) return;
    final (destIdSel, teacherIdSel) = picked;
    final dest = others.firstWhere((o) => o.id == destIdSel);
    final group = source
        .where((s) =>
            teacherIdSel == 0 ? s.teacherId == null : s.teacherId == teacherIdSel)
        .toList();
    if (group.isEmpty) return;
    final selected = await _showEnrollPicker(
      title: 'Transferir a ${dest.name}',
      students: group,
      initial: {for (final s in group) s.id},
      courseModality: dest.modality,
    );
    if (selected == null || selected.isEmpty) return;
    for (final s in group) {
      if (selected.contains(s.id)) {
        await setStudentCurso(s.id, dest.id);
      }
    }
    if (!mounted) return;
    _snack('${selected.length} estudiante(s) transferido(s) a ${dest.name}');
    await _load();
  }

  Future<Set<int>?> _showEnrollPicker({
    required String title,
    required List<StudentRecord> students,
    required Set<int> initial,
    bool showCurrentCourse = false,
    String? courseModality,
  }) {
    final selected = {...initial};
    var query = '';
    // -1 = todos, 0 = sin profesor, > 0 = id del profesor.
    final ownId = _defaultTeacherId;
    var teacherSel =
        (ownId != null && students.any((s) => s.teacherId == ownId))
            ? ownId
            : -1;
    return showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cursoNames = {for (final c in _cursos) c.id: c.name};
          final teacherNames = {for (final t in _teachers) t.id: t.name};
          final teacherIds = students
              .map((s) => s.teacherId)
              .whereType<int>()
              .toSet();
          final hasNoTeacher = students.any((s) => s.teacherId == null);
          final teacherOptions = teacherIds.length + (hasNoTeacher ? 1 : 0);
          // Con un solo profesor el desplegable no aporta, pero su nombre debe
          // verse igual: se muestra como encabezado.
          final onlyTeacherName = teacherOptions == 1
              ? (hasNoTeacher
                  ? 'Sin profesor'
                  : teacherNames[teacherIds.first])
              : null;
          final showTeacherFilter = teacherOptions > 1;
          final byTeacher = switch (teacherSel) {
            0 => students.where((s) => s.teacherId == null).toList(),
            > 0 => students.where((s) => s.teacherId == teacherSel).toList(),
            _ => students,
          };
          final q = query.trim().toLowerCase();
          final visible = q.isEmpty
              ? byTeacher
              : byTeacher
                  .where((s) => s.name.toLowerCase().contains(q))
                  .toList();
          final allVisibleSelected =
              visible.isNotEmpty && visible.every((s) => selected.contains(s.id));
          return AppDialogFrame(
            title: title,
            subtitle: '${students.length} estudiantes disponibles',
            icon: Icons.groups_outlined,
            maxWidth: 440,
            content: students.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No hay estudiantes disponibles para matricular.'),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (onlyTeacherName != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(ctx)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.10),
                                borderRadius: AppRadius.inputBorder,
                              ),
                              child: Row(
                                children: [
                                  AppIcon(
                                    Icons.school_outlined,
                                    size: 16,
                                    color: Theme.of(ctx).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Profesor: $onlyTeacherName',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Theme.of(ctx).colorScheme.primary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${students.length} est',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(ctx)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (courseModality != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Al matricular, el estudiante pasa a la modalidad del curso ($courseModality).',
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            Text('${selected.length} de ${students.length}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            const Spacer(),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: visible.isEmpty
                                  ? null
                                  : () => setD(() {
                                        if (allVisibleSelected) {
                                          for (final s in visible) {
                                            selected.remove(s.id);
                                          }
                                        } else {
                                          for (final s in visible) {
                                            selected.add(s.id);
                                          }
                                        }
                                      }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: Checkbox(
                                        tristate: true,
                                        value: visible.isEmpty
                                            ? false
                                            : allVisibleSelected
                                                ? true
                                                : visible.any(
                                                        (s) => selected.contains(s.id))
                                                    ? null
                                                    : false,
                                        onChanged: visible.isEmpty
                                            ? null
                                            : (_) => setD(() {
                                                  if (allVisibleSelected) {
                                                    for (final s in visible) {
                                                      selected.remove(s.id);
                                                    }
                                                  } else {
                                                    for (final s in visible) {
                                                      selected.add(s.id);
                                                    }
                                                  }
                                                }),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Text('Todos',
                                        style: TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (showTeacherFilter) ...[
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: DropdownButtonFormField<int>(
                              initialValue: teacherSel,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Profesor',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: -1,
                                  child: Text('Todos los profesores'),
                                ),
                                if (hasNoTeacher)
                                  const DropdownMenuItem(
                                    value: 0,
                                    child: Text('Sin profesor'),
                                  ),
                                ...teacherIds.map((id) => DropdownMenuItem(
                                      value: id,
                                      child: Text(
                                        teacherNames[id] ?? 'Profesor #$id',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    )),
                              ],
                              onChanged: (v) => setD(() => teacherSel = v ?? -1),
                            ),
                          ),
                        ],
                        const Divider(height: 1),
                        TextField(
                          decoration: const InputDecoration(
                            hintText: 'Buscar estudiante…',
                            prefixIcon: AppIcon(Icons.search, size: 18),
                            isDense: true,
                            border: InputBorder.none,
                          ),
                          style: const TextStyle(fontSize: 13),
                          onChanged: (v) => setD(() => query = v),
                        ),
                        const Divider(height: 1),
                        SizedBox(
                          height: 300,
                          child: visible.isEmpty
                              ? const Center(
                                  child: Text('Sin coincidencias',
                                      style: TextStyle(fontSize: 12)),
                                )
                              : ListView.builder(
                                  itemCount: visible.length,
                                  itemBuilder: (_, i) {
                                    final s = visible[i];
                                    final other = showCurrentCourse &&
                                            s.cursoId != null &&
                                            !initial.contains(s.id)
                                        ? cursoNames[s.cursoId]
                                        : null;
                                    final teacherLabel = s.teacherId == null
                                        ? 'Sin profesor'
                                        : (teacherNames[s.teacherId] ??
                                            'Profesor #${s.teacherId}');
                                    final modalityMismatch = courseModality != null &&
                                        s.modality != null &&
                                        s.modality!.isNotEmpty &&
                                        s.modality != courseModality;
                                    final subtitleParts = [
                                      // Con un solo profesor ya se muestra
                                      // arriba; en listas mixtas va por fila.
                                      if (showTeacherFilter) teacherLabel,
                                      if (s.level != null && s.level!.isNotEmpty)
                                        s.level!,
                                      if (modalityMismatch)
                                        '${s.modality} → $courseModality',
                                      if (other != null) 'Actualmente en $other',
                                    ];
                                    return CheckboxListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity: ListTileControlAffinity.leading,
                                      value: selected.contains(s.id),
                                      onChanged: (v) => setD(() {
                                        if (v == true) {
                                          selected.add(s.id);
                                        } else {
                                          selected.remove(s.id);
                                        }
                                      }),
                                      title: Text(s.name, style: const TextStyle(fontSize: 13)),
                                      subtitle: subtitleParts.isEmpty
                                          ? null
                                          : Text(
                                              subtitleParts.join(' · '),
                                              style: const TextStyle(fontSize: 11),
                                            ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(selected),
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    AppSnack.info(context, message);
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        if (_loading) {
          return const Scaffold(body: AppLoader(label: 'Cargando cursos...'));
        }
        final subtitle =
            '${_levels.length} niveles · ${_cursos.length} cursos';

        if (isMobile) {
          return Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.md,
                    AppSpace.lg,
                    AppSpace.sm,
                  ),
                  child: AppPageHeader(
                    title: 'Niveles y cursos',
                    subtitle: subtitle,
                    icon: Icons.layers_outlined,
                    padding: EdgeInsets.zero,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                  child: _sectionSwitcher(theme),
                ),
                const SizedBox(height: AppSpace.sm),
                Expanded(
                  child: PageView.builder(
                    controller: _pageCtrl,
                    onPageChanged: (i) =>
                        setState(() => _section = i.isEven ? 0 : 1),
                    itemBuilder: (_, i) => i.isEven
                        ? _buildCursosPane(theme)
                        : _buildLevelsPane(theme),
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppPageHeader(
                  title: 'Niveles y cursos',
                  subtitle: subtitle,
                  icon: Icons.layers_outlined,
                  padding: const EdgeInsets.only(bottom: AppSpace.lg),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: constraints.maxWidth < 900 ? 250 : 300,
                        child: _buildLevelsCard(theme),
                      ),
                      const SizedBox(width: AppSpace.lg),
                      Expanded(child: _buildCursosCard(theme)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Paneles móviles (carrusel infinito Cursos ↔ Niveles) ──

  Widget _buildCursosPane(ThemeData theme) {
    return ListView(
      controller: _cursosScrollCtrl,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      children: [
        SectionCard(
          title: 'Cursos',
          subtitle: _editingCurso == null
              ? 'Crea el próximo curso'
              : 'Editando ${_editingCurso!.name}',
          icon: Icons.class_outlined,
          padding: const EdgeInsets.all(AppSpace.md),
          child: _buildForm(theme, isMobile: true),
        ),
        if (_editingCurso == null && _unassigned.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          _enrollHint(theme),
        ],
        const SizedBox(height: AppSpace.lg),
        if (_cursos.isEmpty)
          AppCard(
            padding: EdgeInsets.zero,
            child: AppEmptyState(
              icon: Icons.class_outlined,
              title: 'Sin cursos registrados',
              message: 'Crea el primer curso con el formulario de arriba.',
              compact: true,
            ),
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final c in _cursos) _cursoRow(theme, c, compact: true),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildLevelsPane(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      children: [
        SectionCard(
          title: 'Niveles',
          subtitle: 'Solo lectura · ${_levels.length} niveles',
          icon: Icons.layers_outlined,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final l in _levels) _levelRow(theme, l, compact: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionSwitcher(ThemeData theme) {
    return Container(
      height: AppControlMetrics.pillHeight,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          _sectionTab(theme, 0, 'Cursos', Icons.class_outlined, _cursos.length),
          _sectionTab(theme, 1, 'Niveles', Icons.layers_outlined, _levels.length),
        ],
      ),
    );
  }

  Widget _sectionTab(
    ThemeData theme,
    int section,
    String label,
    IconData icon,
    int count,
  ) {
    final cs = theme.colorScheme;
    final active = _section == section;
    final color = active ? cs.primary : cs.onSurfaceVariant;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _goToSection(section),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? cs.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
              const SizedBox(width: 6),
              AppBadge.neutral('$count', dense: true),
            ],
          ),
        ),
      ),
    );
  }

  /// Lleva el carrusel al panel indicado, conservando el desliz horizontal.
  void _goToSection(int section) {
    if (_section == section || !_pageCtrl.hasClients) return;
    final current = (_pageCtrl.page ?? _loopStart.toDouble()).round();
    _pageCtrl.animateToPage(
      current + (section - (current % 2)),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _enrollHint(ThemeData theme) {
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: AppRadius.inputBorder,
      ),
      child: Row(
        children: [
          AppIcon(Icons.groups_outlined, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              _unassigned.isEmpty
                  ? 'Todos los estudiantes ya tienen curso'
                  : '${_newEnroll.length} de ${_unassigned.length} sin curso se matricularán',
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (_unassigned.isNotEmpty)
            TextButton(
              onPressed: _pickEnrollForNew,
              child: const Text('Elegir', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _buildLevelsCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                AppIcon(Icons.layers_outlined, size: 18, color: cs.primary),
                const SizedBox(width: AppSpace.sm),
                Text(
                  'Niveles',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                AppBadge.neutral('Solo lectura', dense: true),
              ],
            ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final l in _levels) _levelRow(theme, l),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.md,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: Text(
              '${_levels.length} niveles · los cursos se crean a partir de ellos',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _levelRow(ThemeData theme, LevelRecord l, {bool compact = false}) {
    final count = _studentsAtLevel(l.name);
    final cs = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: EdgeInsets.fromLTRB(
        compact ? AppSpace.md : AppSpace.lg,
        10,
        compact ? AppSpace.md : AppSpace.lg,
        10,
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${l.displayOrder}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: cs.primary,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              l.name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (count > 0)
            Tooltip(
              message: '$count estudiante${count == 1 ? '' : 's'} en este nivel',
              child: AppBadge.neutral('$count', dense: true),
            ),
        ],
      ),
    );
  }

  Widget _buildCursosCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.md,
              AppSpace.md,
              AppSpace.sm,
            ),
            child: Row(
              children: [
                AppIcon(Icons.class_outlined, size: 18, color: cs.primary),
                const SizedBox(width: AppSpace.sm),
                Text(
                  'Cursos',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                AppBadge.neutral('${_cursos.length}', dense: true),
                if (_unassigned.isNotEmpty) ...[
                  const SizedBox(width: AppSpace.xs),
                  AppBadge.warning('${_unassigned.length} sin curso', dense: true),
                ],
                const Spacer(),
                if (_editingCurso != null)
                  AppBadge.warning('Editando ${_editingCurso!.name}', dense: true),
              ],
            ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          Expanded(
            child: ListView(
              controller: _cursosScrollCtrl,
              padding: EdgeInsets.zero,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.lg,
                    AppSpace.lg,
                    AppSpace.sm,
                  ),
                  child: _buildForm(theme),
                ),
                if (_editingCurso == null && _students.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg,
                      0,
                      AppSpace.lg,
                      AppSpace.sm,
                    ),
                    child: _enrollHint(theme),
                  ),
                Divider(height: 1, color: theme.dividerColor),
                if (_cursos.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpace.xl),
                    child: AppEmptyState(
                      icon: Icons.class_outlined,
                      title: 'Sin cursos registrados',
                      message: 'Crea el primer curso con el formulario de arriba.',
                      compact: true,
                    ),
                  )
                else
                  for (final c in _cursos) _cursoRow(theme, c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(ThemeData theme, {bool isMobile = false}) {
    final isEditing = _editingCurso != null;
    InputDecoration deco(String label) => InputDecoration(labelText: label);

    final modality = DropdownButtonFormField<String>(
      initialValue:
          _modalities.any((m) => m.name == _formModality) ? _formModality : null,
      isExpanded: true,
      decoration: deco('Modalidad'),
      items: _modalities
          .map((m) => DropdownMenuItem(value: m.name, child: Text(m.name)))
          .toList(),
      onChanged: (v) => setState(() {
        _formModality = v;
        _newEnroll
          ..clear()
          ..addAll(_unassigned.map((s) => s.id));
      }),
    );
    final startField = TextFormField(
      controller: _startCtrl,
      decoration: deco('Inicio'),
      keyboardType: TextInputType.number,
      validator: (v) =>
          int.tryParse((v ?? '').trim()) == null ? 'Año inválido' : null,
      onChanged: (v) => setState(() => _formStartYear = int.tryParse(v.trim())),
    );
    final endField = TextFormField(
      controller: _endCtrl,
      decoration: deco('Fin'),
      keyboardType: TextInputType.number,
      validator: (v) =>
          int.tryParse((v ?? '').trim()) == null ? 'Año inválido' : null,
      onChanged: (v) => setState(() => _formEndYear = int.tryParse(v.trim())),
    );
    final autoNameRow = Row(
      children: [
        Flexible(child: AppBadge.neutral(_autoName, dense: true)),
        const SizedBox(width: AppSpace.sm),
        Tooltip(
          message:
              'Un curso dura $_durationYears años (ej. 2026-${2026 + _durationYears - 1}) y abarca los ${_levels.length} niveles',
          child: AppIcon(
            Icons.info_outline,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (isMobile) {
      return Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(flex: 2, child: modality),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: startField),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: endField),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            autoNameRow,
            const SizedBox(height: AppSpace.md),
            SizedBox(
              width: double.infinity,
              height: AppControlMetrics.controlHeight,
              child: FilledButton(
                onPressed: _saveCurso,
                child: Text(isEditing ? 'Actualizar' : 'Crear Curso'),
              ),
            ),
            if (isEditing) ...[
              const SizedBox(height: AppSpace.xs),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _startNewCurso,
                  child: const Text('Cancelar'),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Form(
      key: _formKey,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: appDropdownWidth(
              context,
              _modalities.map((m) => m.name),
              style: theme.textTheme.titleMedium,
              extra: 72,
            ),
            child: modality,
          ),
          SizedBox(width: 88, child: startField),
          SizedBox(width: 88, child: endField),
          AppBadge.neutral(_autoName, dense: true),
          Tooltip(
            message:
                'Un curso dura $_durationYears años (ej. 2026-${2026 + _durationYears - 1}) y abarca los ${_levels.length} niveles',
            child: AppIcon(
              Icons.info_outline,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FilledButton(
            onPressed: _saveCurso,
            child: Text(isEditing ? 'Actualizar' : 'Crear Curso'),
          ),
          if (isEditing)
            TextButton(
              onPressed: _startNewCurso,
              child: const Text('Cancelar'),
            ),
        ],
      ),
    );
  }

  Widget _cursoRow(ThemeData theme, CursoRecord c, {bool compact = false}) {
    final isActive = c.status == 'active';
    final enrolled = _enrolledIn(c);
    final levels = _levelsIn(c);
    final due = _dueIn(c).length;
    final teacherRows = _teachersIn(c);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final meta = [
      if (levels.isNotEmpty) levels.join(', '),
      '${c.startYear ?? '?'} - ${c.endYear ?? '?'}',
      '$enrolled estudiante${enrolled == 1 ? '' : 's'}',
    ].join('  ·  ');

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: EdgeInsets.fromLTRB(
        compact ? AppSpace.md : AppSpace.lg,
        10,
        compact ? AppSpace.xs : AppSpace.sm,
        10,
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? colors.success : cs.outlineVariant,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        c.name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    AppBadge(
                      isActive ? 'Activo' : 'Cerrado',
                      tone: isActive ? AppTone.success : AppTone.neutral,
                      dense: true,
                    ),
                    if (due > 0) ...[
                      const SizedBox(width: AppSpace.xs),
                      Tooltip(
                        message:
                            '$due estudiante(s) llevan $_cycleMonths meses o más en su nivel',
                        child: AppBadge.warning(
                          '$due por promover',
                          dense: true,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (teacherRows.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final t in teacherRows)
                        Container(
                          constraints: const BoxConstraints(maxWidth: 300),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.neutralSurface,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(
                                Icons.person_outline,
                                size: 11,
                                color: colors.neutral,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: t.$1,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(
                                        text:
                                            ' · ${t.$2} est · ${t.$3.isEmpty ? 'Sin nivel' : t.$3.join(', ')}',
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.neutral,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (compact)
            PopupMenuButton<String>(
              icon: const AppIcon(Icons.more_vert, size: 18),
              tooltip: 'Acciones',
              onSelected: (v) {
                switch (v) {
                  case 'toggle':
                    if (isActive) {
                      _closeCurso(c);
                    } else {
                      _activateCurso(c.id);
                    }
                  case 'enroll':
                    _manageCursoStudents(c);
                  case 'transfer':
                    _transferCurso(c);
                  case 'level':
                    _showLevelDialog(c);
                  case 'promote':
                    _showLevelDialog(c, promote: true);
                  case 'edit':
                    _startEditCurso(c);
                  case 'delete':
                    _deleteCurso(c);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(isActive ? 'Cerrar curso' : 'Activar curso'),
                ),
                const PopupMenuItem(value: 'level', child: Text('Nivel del grupo…')),
                const PopupMenuItem(value: 'promote', child: Text('Promover al siguiente nivel')),
                const PopupMenuItem(value: 'enroll', child: Text('Matricular estudiantes')),
                const PopupMenuItem(value: 'transfer', child: Text('Transferir a otro curso…')),
                const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            )
          else
            AppRowActions(
              maxInline: 5,
              actions: [
                AppRowAction(
                  icon: Icons.edit_outlined,
                  tooltip: 'Editar',
                  onPressed: () => _startEditCurso(c),
                ),
                AppRowAction(
                  icon: Icons.trending_up_rounded,
                  tooltip: 'Nivel del grupo',
                  onPressed: () => _showLevelDialog(c),
                ),
                isActive
                    ? AppRowAction(
                        icon: Icons.lock_outline,
                        tooltip: 'Cerrar curso',
                        onPressed: () => _closeCurso(c),
                      )
                    : AppRowAction(
                        icon: Icons.check_circle_outline,
                        tooltip: 'Activar',
                        onPressed: () => _activateCurso(c.id),
                      ),
                AppRowAction(
                  icon: Icons.person_add_alt_1_outlined,
                  tooltip: 'Matricular estudiantes',
                  onPressed: () => _manageCursoStudents(c),
                ),
                AppRowAction(
                  icon: Icons.swap_horiz_rounded,
                  tooltip: 'Transferir a otro curso',
                  onPressed: () => _transferCurso(c),
                ),
                AppRowAction(
                  icon: Icons.delete_outline,
                  tooltip: 'Eliminar',
                  onPressed: () => _deleteCurso(c),
                  isDestructive: true,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
