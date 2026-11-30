import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../components/confirm_dialog.dart';

/// Niveles + Cursos en una sola pantalla.
///
/// Los niveles son de solo lectura: son los 10 niveles por defecto y los cursos
/// se crean siempre a partir de ellos. Los cursos (grupo por nivel + modalidad)
/// sí se crean, editan, activan, cierran y matriculan desde aquí.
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
  bool _loading = true;
  bool _seeded = false;

  CursoRecord? _editingCurso;
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _startCtrl = TextEditingController();
  final _endCtrl = TextEditingController();
  bool _nameAuto = true;
  String _lastAutoName = '';
  final Set<int> _newEnroll = {};
  String? _formLevel;
  String? _formModality;
  int? _formStartYear;
  int? _formEndYear;

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _nameCtrl.addListener(() {
      if (_nameCtrl.text != _lastAutoName) _nameAuto = false;
    });
    _load();
  }

  @override
  void dispose() {
    dataChangeCallbacks.remove(_onDataChange);
    _nameCtrl.dispose();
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
    ]);
    if (!mounted) return;
    setState(() {
      _cursos = results[0] as List<CursoRecord>;
      _levels = results[1] as List<LevelRecord>;
      _modalities = results[2] as List<ModalityRecord>;
      _students = (results[3] as List<StudentRecord>)
          .where((s) => s.status != 'inactive')
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _loading = false;
    });
    if (!_seeded && _editingCurso == null) {
      _seeded = true;
      _startNewCurso();
    }
  }

  // ── Datos derivados ──

  CursoRecord? _activeCursoForLevel(String? level) {
    if (level == null) return null;
    for (final c in _cursos) {
      if (c.status == 'active' && c.level == level) return c;
    }
    return null;
  }

  int _enrolledIn(CursoRecord c) =>
      _students.where((s) => s.cursoId == c.id).length;

  bool _matchesForm(StudentRecord s) =>
      (_formLevel == null || s.level == null || s.level == _formLevel) &&
      (_formModality == null || s.modality == null || s.modality == _formModality);

  List<StudentRecord> get _unassigned =>
      _students.where((s) => s.cursoId == null && _matchesForm(s)).toList();

  /// Alumnos candidatos a un curso: mismo nivel y modalidad.
  List<StudentRecord> _candidatesFor(CursoRecord c) => _students
      .where((s) =>
          (c.level == null || s.level == null || s.level == c.level) &&
          (c.modality == null || s.modality == null || s.modality == c.modality))
      .toList();

  // ── Formulario ──

  void _syncAutoName() {
    final s = _formStartYear;
    final e = _formEndYear;
    if (s == null || e == null) return;
    final auto = 'Curso $s - $e';
    _lastAutoName = auto;
    if (_nameAuto) {
      _nameCtrl.text = auto;
      _nameCtrl.selection = TextSelection.collapsed(offset: auto.length);
    }
  }

  void _startNewCurso() {
    final currentYear = DateTime.now().year;
    setState(() {
      _editingCurso = null;
      _nameAuto = true;
      _lastAutoName = '';
      _formLevel = _levels.isNotEmpty ? _levels.first.name : null;
      _formModality = _modalities.isNotEmpty ? _modalities.first.name : null;
      _formStartYear = currentYear;
      _formEndYear = currentYear + 2;
      _startCtrl.text = currentYear.toString();
      _endCtrl.text = (currentYear + 2).toString();
      _newEnroll
        ..clear()
        ..addAll(_unassigned.map((s) => s.id));
      _syncAutoName();
    });
  }

  void _startEditCurso(CursoRecord c) {
    setState(() {
      _editingCurso = c;
      _nameAuto = false;
      _lastAutoName = '';
      _nameCtrl.text = c.name;
      _formLevel = c.level;
      _formModality = c.modality;
      _formStartYear = c.startYear;
      _formEndYear = c.endYear;
      _startCtrl.text = c.startYear?.toString() ?? '';
      _endCtrl.text = c.endYear?.toString() ?? '';
      _newEnroll.clear();
    });
  }

  Future<void> _saveCurso() async {
    if (!_formKey.currentState!.validate()) return;
    if (_formLevel == null || _formModality == null) {
      _snack('Selecciona nivel y modalidad');
      return;
    }
    final name = _nameCtrl.text.trim();
    if (_editingCurso != null) {
      await updateCurso(_editingCurso!.id,
        name: name,
        level: _formLevel,
        modality: _formModality,
        startYear: _formStartYear,
        endYear: _formEndYear,
      );
    } else {
      final newId = await createCurso(
        name: name,
        level: _formLevel,
        modality: _formModality,
        startYear: _formStartYear,
        endYear: _formEndYear,
      );
      await setCursoActive(newId);
      for (final id in _newEnroll) {
        await setStudentCurso(id, newId);
      }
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
    final ok = await ConfirmDialog.show(context,
      title: 'Eliminar curso',
      message: '¿Eliminar permanentemente el curso "${c.name}"?\nLos estudiantes quedarán sin curso asignado.',
      confirmText: 'Eliminar',
    );
    if (ok == true) {
      await deleteCurso(c.id);
      await _load();
    }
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

  Future<void> _manageCursoStudents(CursoRecord c) async {
    final candidates = _candidatesFor(c);
    final selected = await _showEnrollPicker(
      title: 'Estudiantes · ${c.name}',
      students: candidates,
      initial: {for (final s in candidates) if (s.cursoId == c.id) s.id},
      showCurrentCourse: true,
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

  Future<Set<int>?> _showEnrollPicker({
    required String title,
    required List<StudentRecord> students,
    required Set<int> initial,
    bool showCurrentCourse = false,
  }) {
    final selected = {...initial};
    return showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cursoNames = {for (final c in _cursos) c.id: c.name};
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              child: students.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No hay estudiantes disponibles para matricular.'),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text('${selected.length} de ${students.length}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            const Spacer(),
                            TextButton(
                              onPressed: () => setD(() {
                                if (selected.length == students.length) {
                                  selected.clear();
                                } else {
                                  selected
                                    ..clear()
                                    ..addAll(students.map((s) => s.id));
                                }
                              }),
                              child: Text(selected.length == students.length ? 'Ninguno' : 'Todos',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        const Divider(height: 1),
                        Flexible(
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: students.length,
                            itemBuilder: (_, i) {
                              final s = students[i];
                              final other = showCurrentCourse && s.cursoId != null && !initial.contains(s.id)
                                  ? cursoNames[s.cursoId]
                                  : null;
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
                                subtitle: other != null
                                    ? Text('Actualmente en $other', style: const TextStyle(fontSize: 11))
                                    : null,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        if (_loading) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return Scaffold(
          body: isMobile
              ? ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _sectionHeader(theme, 'Niveles', 'Solo lectura'),
                    ..._levels.map((l) => _levelRow(theme, l, compact: true)),
                    const SizedBox(height: 12),
                    _sectionHeader(theme, 'Cursos', '${_cursos.length}'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      child: _buildForm(theme, isMobile: true),
                    ),
                    if (_editingCurso == null && _unassigned.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Row(
                          children: [
                            Icon(Icons.groups_outlined,
                                size: 18, color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${_newEnroll.length} de ${_unassigned.length} sin curso se matricularán',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: _pickEnrollForNew,
                              child: const Text('Elegir', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                    ..._cursos.map((c) => _cursoRow(theme, c, compact: true)),
                    if (_cursos.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Sin cursos registrados',
                            style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(140))),
                      ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: constraints.maxWidth < 900 ? 240 : 300,
                        child: _buildLevelsCard(theme),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _buildCursosCard(theme)),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _sectionHeader(ThemeData theme, String title, String badge) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      child: Row(
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(width: 8),
          Text(badge,
              style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(140))),
        ],
      ),
    );
  }

  Widget _buildLevelsCard(ThemeData theme) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(
              children: [
                Icon(Icons.layers_outlined, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                const Text('Niveles', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('Solo lectura',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant)),
                ),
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: Text(
              '${_levels.length} niveles · los cursos se crean a partir de ellos',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _levelRow(ThemeData theme, LevelRecord l, {bool compact = false}) {
    final active = _activeCursoForLevel(l.name);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: EdgeInsets.fromLTRB(compact ? 12 : 20, 10, compact ? 12 : 20, 10),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('${l.displayOrder}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: theme.colorScheme.primary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(l.name,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                overflow: TextOverflow.ellipsis),
          ),
          if (active != null)
            Tooltip(
              message: active.name,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('Activo',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.green.shade700)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCursosCard(ThemeData theme) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  Icon(Icons.class_outlined, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('Cursos', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(width: 8),
                  Text('${_cursos.length}',
                      style: TextStyle(
                          fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(140))),
                  if (_unassigned.isNotEmpty && c.maxWidth > 420) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_unassigned.length} sin curso',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.orange.shade800),
                      ),
                    ),
                  ],
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _startNewCurso,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Nuevo Curso', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: _buildForm(theme),
                ),
                if (_editingCurso == null && _students.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.groups_outlined,
                              size: 18, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _unassigned.isEmpty
                                  ? 'Todos los estudiantes ya tienen curso'
                                  : '${_newEnroll.length} de ${_unassigned.length} sin curso se matricularán',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_unassigned.isNotEmpty)
                            TextButton(
                              onPressed: _pickEnrollForNew,
                              child: const Text('Elegir', style: TextStyle(fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                  ),
                Divider(height: 1, color: theme.dividerColor),
                if (_cursos.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text('Sin cursos registrados',
                          style:
                              TextStyle(color: theme.colorScheme.onSurface.withAlpha(140))),
                    ),
                  ),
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
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        );

    return Form(
      key: _formKey,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: isMobile ? double.infinity : 220,
            child: TextFormField(
              controller: _nameCtrl,
              decoration: deco('Nombre del curso'),
              validator: (v) => v == null || v.trim().isEmpty ? 'Requerido' : null,
            ),
          ),
          SizedBox(
            width: isMobile ? double.infinity : 180,
            child: DropdownButtonFormField<String>(
              initialValue: _levels.any((l) => l.name == _formLevel) ? _formLevel : null,
              decoration: deco('Nivel'),
              items: _levels
                  .map((l) => DropdownMenuItem(value: l.name, child: Text(l.name)))
                  .toList(),
              onChanged: (v) => setState(() {
                _formLevel = v;
                _newEnroll
                  ..clear()
                  ..addAll(_unassigned.map((s) => s.id));
              }),
            ),
          ),
          SizedBox(
            width: isMobile ? double.infinity : 160,
            child: DropdownButtonFormField<String>(
              initialValue:
                  _modalities.any((m) => m.name == _formModality) ? _formModality : null,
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
            ),
          ),
          SizedBox(
            width: 88,
            child: TextFormField(
              controller: _startCtrl,
              decoration: deco('Inicio'),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {
                _formStartYear = int.tryParse(v);
                _syncAutoName();
              }),
            ),
          ),
          SizedBox(
            width: 88,
            child: TextFormField(
              controller: _endCtrl,
              decoration: deco('Fin'),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {
                _formEndYear = int.tryParse(v);
                _syncAutoName();
              }),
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
    final meta = [
      if (c.level != null) c.level!,
      if (c.modality != null) c.modality!,
      '${c.startYear ?? '?'} - ${c.endYear ?? '?'}',
      '$enrolled estudiante${enrolled == 1 ? '' : 's'}',
    ].join('  ·  ');

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: EdgeInsets.fromLTRB(compact ? 12 : 20, 8, compact ? 4 : 12, 8),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? Colors.green.shade500 : theme.colorScheme.outlineVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(c.name,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: isActive ? Colors.green.shade50 : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(isActive ? 'Activo' : 'Cerrado',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isActive ? Colors.green.shade700 : Colors.grey.shade600)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(meta,
                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(150)),
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (compact)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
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
                const PopupMenuItem(value: 'enroll', child: Text('Matricular estudiantes')),
                const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isActive)
                  IconButton(
                    icon: Icon(Icons.lock_outline, size: 16, color: Colors.orange.shade600),
                    tooltip: 'Cerrar curso',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _closeCurso(c),
                  )
                else
                  IconButton(
                    icon: Icon(Icons.check_circle_outline, size: 16, color: Colors.green.shade600),
                    tooltip: 'Activar',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _activateCurso(c.id),
                  ),
                IconButton(
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                  tooltip: 'Matricular estudiantes',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _manageCursoStudents(c),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  tooltip: 'Editar',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _startEditCurso(c),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 16),
                  tooltip: 'Eliminar',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _deleteCurso(c),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
