import 'dart:async';
import 'dart:io';
import 'package:excel/excel.dart' hide Border;
import 'package:excel/excel.dart' as xl;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../../database/database.dart';
import '../../services/analytics.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/whatsapp_provider.dart';
import '../components/country_phone_field.dart';
import '../components/search_overlay_button.dart';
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
import '../../utils/date_format.dart';
import '../design/app_icons.dart';

class _NameCapitalizer extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final trailing = text.length - text.trimRight().length;
    final core = text.substring(0, text.length - trailing);
    final formatted = capitalizeName(core) + text.substring(text.length - trailing);
    if (formatted == newValue.text) return newValue;
    final offset =
        (formatted.length - text.length + newValue.selection.end).clamp(0, formatted.length).toInt();
    return newValue.copyWith(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
      composing: TextRange.empty,
    );
  }
}

class ExcelImportRow {
  final int row;
  final Map<String, String> data;
  final List<String> studentErrors;
  final bool hasPayment;
  final List<String> paymentErrors;

  ExcelImportRow({
    required this.row,
    required this.data,
    this.studentErrors = const [],
    this.hasPayment = false,
    this.paymentErrors = const [],
  });

  bool get isValid => studentErrors.isEmpty;
}

class StudentsPage extends ConsumerStatefulWidget {
  const StudentsPage({super.key});

  @override
  ConsumerState<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends ConsumerState<StudentsPage> {
  List<StudentRecord> _allStudents = [];
  List<TeacherWithCount> _teachers = [];
  List<LevelRecord> _levels = [];
  List<CursoRecord> _cursos = [];
  bool _loading = true;
  String _query = '';
  String _statusFilter = 'active';
  String? _filterTeacher;
  String? _filterLevel;
  String? _filterCurso;
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  final _selectedIds = <int>{};
  bool _filterTeacherLocked = false;
  bool _hasTeacherMatch = true;
  bool _defaultTeacherApplied = false;
  GoRouter? _router;

  @override
  void initState() {
    super.initState();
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
  }

  void _onRouteChanged() {
    final loc = _router?.routeInformationProvider.value.uri.toString() ?? '';
    if (loc.startsWith('/students') && mounted) {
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
    final next = id.toString();
    if (_filterTeacher == next &&
        _filterCurso == null &&
        _filterLevel == null) {
      return;
    }
    setState(() {
      _filterTeacher = next;
      _filterCurso = null;
      _filterLevel = null;
      _selectedIds.clear();
    });
  }

  void _onSearchChanged(String v) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && _query != v) {
        setState(() => _query = v);
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _router?.routeInformationProvider.removeListener(_onRouteChanged);
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  Map<int, String> get _teacherMap =>
      {for (final t in _teachers) t.id: t.name};

  Map<int, String> get _cursoMap =>
      {for (final c in _cursos) c.id: c.name};

  /// Modalidad del curso: el estudiante la hereda, no se elige aparte.
  String? modalityOf(int? cursoId) => _cursos
      .cast<CursoRecord?>()
      .firstWhere((c) => c?.id == cursoId, orElse: () => null)
      ?.modality;

  List<StudentRecord> get _filtered {
    if (_filterTeacherLocked && !_hasTeacherMatch) return [];
    var items = _allStudents;
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      items = items.where((s) => s.name.toLowerCase().contains(q)).toList();
    }
    if (_statusFilter != 'all') {
      items = items.where((s) => s.status == _statusFilter).toList();
    }
    if (_filterTeacher != null) {
      final tId = int.tryParse(_filterTeacher!);
      if (tId != null) items = items.where((s) => s.teacherId == tId).toList();
    }
    if (_filterLevel != null) {
      items = items.where((s) => s.level == _filterLevel).toList();
    }
    if (_filterCurso != null) {
      final cursoId = int.tryParse(_filterCurso!);
      if (cursoId != null) items = items.where((s) => s.cursoId == cursoId).toList();
    }
    return items;
  }

  bool get _hasSelection => _selectedIds.isNotEmpty;

  bool get _isStaff {
    final u = ref.read(authStateProvider);
    return u != null && !u.isAdmin;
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
        final teachers = results[1] as List<TeacherWithCount>;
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
          _allStudents = results[0] as List<StudentRecord>;
          _teachers = teachers;
          _levels = results[2] as List<LevelRecord>;
          _cursos = results[3] as List<CursoRecord>;
          if (isStaff) {
            _filterTeacher = lockedTeacher?.toString();
            _filterTeacherLocked = true;
            _hasTeacherMatch = hasMatch;
          } else if (isAdminTeacher &&
              !_defaultTeacherApplied &&
              ownTeacherId != null) {
            _filterTeacher = ownTeacherId.toString();
            _defaultTeacherApplied = true;
          }
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggleSelectAll() {
    final filtered = _filtered;
    setState(() {
      if (_selectedIds.length == filtered.length) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(filtered.map((s) => s.id));
      }
    });
  }

  void _toggleSelect(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  // ── Create / Edit ──

  Future<void> _create() async {
    final result = await _showForm(null);
    if (result == null) return;
    await createStudent(
      name: result['name']!,
      email: result['email'],
      phone: result['phone'],
      birthDate: result['birthDate'],
      enrollmentDate: result['enrollmentDate'],
      teacherId: result['teacherId'],
      level: result['level'],
      modality: result['modality'],
      gender: result['gender'],
      cursoId: result['cursoId'],
      status: 'active',
    );
    Posthog().capture(eventName: 'student_created');
    if (mounted) _showSnack('Estudiante creado');
    await _load();
  }

  Future<void> _edit(StudentRecord s) async {
    final result = await _showForm(s);
    if (result != null) {
      await updateStudent(
        s.id,
        name: result['name']!,
        email: result['email'],
        phone: result['phone'],
        birthDate: result['birthDate'],
        enrollmentDate: result['enrollmentDate'],
        teacherId: result['teacherId'],
        level: result['level'],
        modality: result['modality'],
        gender: result['gender'],
        cursoId: result['cursoId'],
        status: s.status,
      );
      if (mounted) _showSnack('Estudiante actualizado');
      await _load();
    }
  }

  Future<Map<String, dynamic>?> _showForm(StudentRecord? initial) async {
    final nameCtrl = TextEditingController(text: capitalizeName(initial?.name ?? ''));
    final emailCtrl = TextEditingController(text: initial?.email ?? '');
    final phoneCtrl = TextEditingController(text: phoneLocalPart(initial?.phone));
    Country selectedCountry = countryFromPhone(initial?.phone);
    String birthIso = initial?.birthDate ?? '';
    final today = DateTime.now();
    String enrollmentIso = (initial?.enrollmentDate ?? '').trim().isNotEmpty
        ? initial!.enrollmentDate!.trim()
        : '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    int? teacherId = initial?.teacherId;
    int? cursoId = initial?.cursoId;
    String? level = initial?.level;
    bool showAllTeachers = false;
    String gender = initial?.gender ?? 'Masculino';
    final formKey = GlobalKey<FormState>();
    final isEdit = initial != null;
    final currentUser = ref.read(authStateProvider);
    final isStaff = currentUser != null && !currentUser.isAdmin;
    final isAdminTeacher = currentUser != null &&
        currentUser.isAdmin &&
        currentUser.isTeacher;
    int? ownTeacherId;
    if (isStaff || isAdminTeacher) {
      ownTeacherId = resolveOwnTeacherId(currentUser, _teachers);
    }
    if (!isEdit && ownTeacherId != null) {
      teacherId = ownTeacherId;
    }
    if (!mounted) return null;

    final history = isEdit ? await getStudentCursoHistory(initial.id) : <StudentCursoHistoryRecord>[];
    if (!mounted) return null;
    final teacherHistory =
        isEdit ? await getStudentTeacherHistory(initial.id) : <StudentTeacherHistoryRecord>[];
    if (!mounted) return null;

    // La modalidad se hereda del curso elegido.
    String? modality = modalityOf(cursoId) ?? initial?.modality;

    /// Profesores disponibles para el curso: los que ya dan clase en él,
    /// los que aún no tienen ningún estudiante (para poder asignarles su primer
    /// grupo) y el propio profesor si la cuenta es de profesor. Si el curso
    /// todavía no tiene estudiantes se ofrece el catálogo completo.
    List<TeacherWithCount> teachersIn(int? cId, {bool all = false}) {
      if (cId == null || all) return _teachers;
      final ids = _allStudents
          .where((s) =>
              s.cursoId == cId && s.status != 'inactive' && s.teacherId != null)
          .map((s) => s.teacherId!)
          .toSet();
      if (ids.isEmpty) return _teachers;
      return _teachers
          .where((t) =>
              ids.contains(t.id) ||
              t.studentCount == 0 ||
              (ownTeacherId != null && t.id == ownTeacherId))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    /// Nivel que el profesor tiene actualmente con sus estudiantes del curso.
    String? levelOf(int? cId, int? tId) {
      if (cId == null || tId == null) return null;
      final counts = <String, int>{};
      for (final s in _allStudents) {
        if (s.cursoId != cId || s.teacherId != tId) continue;
        final l = s.level;
        if (l != null && l.isNotEmpty) counts[l] = (counts[l] ?? 0) + 1;
      }
      if (counts.isEmpty) return null;
      return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    }

    if (isEdit &&
        teacherId != null &&
        !teachersIn(cursoId).any((t) => t.id == teacherId)) {
      showAllTeachers = true;
    }

    final staffLocked = isStaff && !isEdit;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AppDialogFrame(
          title: isEdit ? 'Editar estudiante' : 'Nuevo estudiante',
          subtitle: isEdit
              ? 'Actualiza los datos del estudiante'
              : 'Registra al estudiante y asígnalo a un curso',
          icon: isEdit ? Icons.edit_outlined : Icons.person_add_alt_1_rounded,
          maxWidth: 500,
          content: Form(
            key: formKey,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    autofocus: true,
                    inputFormatters: [_NameCapitalizer()],
                    decoration: const InputDecoration(
                      labelText: 'Nombre completo',
                      prefixIcon: AppIcon(Icons.person_outline, size: 20),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty ? 'Requerido' : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      prefixIcon: AppIcon(Icons.email_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CountryPhoneField(
                    controller: phoneCtrl,
                    country: selectedCountry,
                    hint: '8888 8888',
                    onCountryChanged: (c) => setDState(() => selectedCountry = c),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: ValueKey(birthIso),
                    initialValue: birthIso.isEmpty ? '' : formatDate(birthIso),
                    readOnly: true,
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.tryParse(birthIso) ?? DateTime(2000),
                        firstDate: DateTime(1900),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) {
                        setDState(() => birthIso =
                            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Fecha de nacimiento',
                      prefixIcon: AppIcon(Icons.cake_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: ValueKey('enroll_$enrollmentIso'),
                    initialValue: enrollmentIso.isEmpty ? '' : formatDate(enrollmentIso),
                    readOnly: true,
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.tryParse(enrollmentIso) ?? DateTime.now(),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(DateTime.now().year + 2, 12, 31),
                      );
                      if (d != null) {
                        setDState(() => enrollmentIso =
                            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Fecha de inscripción',
                      helperText: 'Desde este mes el sistema empieza a cobrar',
                      prefixIcon: AppIcon(Icons.event_available_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Cascada: Curso → Profesor → Nivel. La modalidad la pone
                  // el curso, así que no se elige aparte.
                  DropdownButtonFormField<int>(
                    key: ValueKey('curso_$cursoId'),
                    isExpanded: true,
                    initialValue: _cursos.any((c) => c.id == cursoId) ? cursoId : null,
                    decoration: InputDecoration(
                      labelText: 'Curso',
                      prefixIcon: const AppIcon(Icons.class_outlined, size: 20),
                      helperText: modality == null
                          ? 'Sin curso: la modalidad la define el curso'
                          : 'Modalidad del curso: $modality',
                    ),
                    items: _cursos
                        .where((c) => c.status == 'active' || c.id == cursoId)
                        .map((c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setDState(() {
                      cursoId = v;
                      modality = modalityOf(v);
                      if (!staffLocked) {
                        final allowed = teachersIn(v, all: showAllTeachers)
                            .map((t) => t.id)
                            .toSet();
                        if (teacherId == null || !allowed.contains(teacherId)) {
                          teacherId =
                              allowed.length == 1 ? allowed.first : null;
                        }
                      }
                      final auto = levelOf(cursoId, teacherId);
                      if (auto != null) level = auto;
                    }),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    key: ValueKey(
                        'teacher_$cursoId$teacherId$showAllTeachers'),
                    isExpanded: true,
                    initialValue: teachersIn(cursoId, all: showAllTeachers)
                            .any((t) => t.id == teacherId)
                        ? teacherId
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Profesor',
                      prefixIcon: const AppIcon(Icons.school_outlined, size: 20),
                      helperText: cursoId == null
                          ? 'Elige el curso para ver sus profesores'
                          : showAllTeachers
                              ? 'Mostrando todos los profesores'
                              : 'Profesores del curso o sin estudiantes asignados',
                    ),
                    items: (staffLocked && teacherId != null
                            ? _teachers.where((t) => t.id == teacherId)
                            : teachersIn(cursoId, all: showAllTeachers))
                        .map((t) => DropdownMenuItem(
                      value: t.id,
                      child: Text(t.name, overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: staffLocked
                        ? null
                        : (v) => setDState(() {
                              teacherId = v;
                              final auto = levelOf(cursoId, v);
                              if (auto != null) level = auto;
                            }),
                  ),
                  if (!staffLocked && cursoId != null) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      borderRadius: AppRadius.inputBorder,
                      onTap: () => setDState(() {
                        showAllTeachers = !showAllTeachers;
                        if (!showAllTeachers &&
                            teacherId != null &&
                            !teachersIn(cursoId).any((t) => t.id == teacherId)) {
                          teacherId = null;
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            AppIcon(
                              showAllTeachers
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 18,
                              color: showAllTeachers
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Mostrar todos los profesores',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: ValueKey('level_$level'),
                    isExpanded: true,
                    initialValue: _levels.any((l) => l.name == level) ? level : null,
                    decoration: const InputDecoration(
                      labelText: 'Nivel *',
                      prefixIcon: AppIcon(Icons.bar_chart_outlined, size: 20),
                      helperText: 'Por defecto, el nivel que lleva el profesor',
                    ),
                    items: _levels.map((l) => DropdownMenuItem(
                      value: l.name,
                      child: Text(l.name),
                    )).toList(),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                    onChanged: (v) => setDState(() => level = v),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: ['Masculino', 'Femenino'].contains(gender) ? gender : null,
                    decoration: const InputDecoration(
                      labelText: 'Género',
                      prefixIcon: AppIcon(Icons.people_outline, size: 20),
                    ),
                    items: ['Masculino', 'Femenino'].map((g) => DropdownMenuItem(
                      value: g,
                      child: Text(g),
                    )).toList(),
                    onChanged: (v) => setDState(() => gender = v!),
                  ),
                  if (isEdit && history.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        AppIcon(Icons.history, size: 16, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        const Text('Historial de cursos',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...history.map((h) {
                      final start = h.startedAt != null && h.startedAt!.length >= 10
                          ? formatDate(h.startedAt)
                          : '—';
                      final end = h.endedAt != null && h.endedAt!.length >= 10
                          ? formatDate(h.endedAt)
                          : null;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            AppIcon(
                              h.isCurrent ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                              size: 14,
                              color: h.isCurrent
                                  ? AppColors.of(context).success
                                  : Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                h.cursoName ?? 'Curso eliminado',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: h.isCurrent ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                            ),
                            Text(
                              end == null ? 'Desde $start' : '$start → $end',
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                  if (isEdit && teacherHistory.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        AppIcon(Icons.swap_horiz, size: 16, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        const Text('Historial de profesores',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...teacherHistory.map((h) {
                      final start = h.startedAt != null && h.startedAt!.length >= 10
                          ? formatDate(h.startedAt)
                          : '—';
                      final end = h.endedAt != null && h.endedAt!.length >= 10
                          ? formatDate(h.endedAt)
                          : null;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            AppIcon(
                              h.isCurrent ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                              size: 14,
                              color: h.isCurrent
                                  ? AppColors.of(context).success
                                  : Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                h.teacherName ?? 'Profesor eliminado',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: h.isCurrent ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                            ),
                            Text(
                              end == null ? 'Desde $start' : '$start → $end',
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop({
                    'name': capitalizeName(nameCtrl.text.trim()),
                    'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                    'phone': composePhone(selectedCountry, phoneCtrl.text).isEmpty
                        ? null
                        : composePhone(selectedCountry, phoneCtrl.text),
                    'birthDate': birthIso.trim().isEmpty ? null : birthIso.trim(),
                    'enrollmentDate': enrollmentIso.trim().isEmpty ? null : enrollmentIso.trim(),
                    'teacherId': teacherId,
                    'level': level,
                    'modality': modality,
                    'gender': gender,
                    'cursoId': cursoId,
                  });
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  // ── Estados y graduación ──

  /// Último nivel del catálogo: solo quien está aquí puede graduarse.
  String? get _lastLevelName {
    if (_levels.isEmpty) return null;
    final sorted = [..._levels]
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return sorted.last.name;
  }

  bool _isAtLastLevel(StudentRecord s) =>
      _lastLevelName != null && s.level == _lastLevelName;

  /// Gradúa solo a quienes están en el último nivel; el resto sigue activo.
  Future<void> _graduateStudents(List<StudentRecord> students) async {
    final candidates = students.where((s) => s.status == 'active').toList();
    if (candidates.isEmpty) {
      _showSnack('Solo se pueden graduar estudiantes activos');
      return;
    }
    final last = _lastLevelName;
    if (last == null) {
      _showSnack('No hay niveles configurados');
      return;
    }
    final eligible = candidates.where(_isAtLastLevel).toList();
    final pending = candidates.where((s) => !_isAtLastLevel(s)).toList();
    if (eligible.isEmpty) {
      _showSnack('Solo se gradúan estudiantes en $last');
      return;
    }
    final byLevel = <String, int>{};
    for (final s in pending) {
      final lvl = (s.level == null || s.level!.isEmpty) ? 'Sin nivel' : s.level!;
      byLevel[lvl] = (byLevel[lvl] ?? 0) + 1;
    }
    final ok = await showAppDialog<bool>(
      context,
      title: 'Graduar estudiantes',
      subtitle: 'Último nivel: $last',
      icon: Icons.workspace_premium_outlined,
      maxWidth: 440,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${eligible.length} estudiante(s) en $last se graduarán.'),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${pending.length} no están en el último nivel y seguirán activos:',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            for (final e in byLevel.entries)
              Text('• ${e.value} en ${e.key}',
                  style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            const Text(
              'Para graduarlos antes, primero promuévelos en Niveles y cursos.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => closeAppDialog(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => closeAppDialog(context, true),
          child: Text('Graduar ${eligible.length}'),
        ),
      ],
    );
    if (ok != true) return;
    for (final s in eligible) {
      await updateStudentStatus(s.id, 'graduated');
    }
    if (eligible.isNotEmpty) {
      Posthog().capture(
        eventName: 'student_status_changed',
        properties: {'status': 'graduated', 'student_count': eligible.length},
      );
    }
    if (!mounted) return;
    _showSnack(pending.isEmpty
        ? '${eligible.length} estudiante(s) graduado(s)'
        : '${eligible.length} graduado(s); ${pending.length} siguen activos');
    setState(() => _selectedIds.clear());
    await _load();
  }

  Future<void> _retireStudents(List<StudentRecord> students) async {
    final targets = students.where((s) => s.status == 'active').toList();
    if (targets.isEmpty) {
      _showSnack('No hay estudiantes activos que retirar');
      return;
    }
    final ok = await showAppDialog<bool>(
      context,
      title: targets.length == 1 ? 'Retirar estudiante' : 'Retirar estudiantes',
      subtitle: '${targets.length} estudiante(s)',
      icon: Icons.exit_to_app_outlined,
      maxWidth: 420,
      content: const Text(
        'Dejarán de aparecer en Activos. Su historial y pagos se conservan, '
        'y puedes reactivarlos cuando quieras.',
      ),
      actions: [
        OutlinedButton(
          onPressed: () => closeAppDialog(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => closeAppDialog(context, true),
          child: const Text('Retirar'),
        ),
      ],
    );
    if (ok != true) return;
    for (final s in targets) {
      await updateStudentStatus(s.id, 'inactive');
    }
    Posthog().capture(
      eventName: 'student_status_changed',
      properties: {'status': 'inactive', 'student_count': targets.length},
    );
    if (!mounted) return;
    _showSnack('${targets.length} estudiante(s) retirado(s)');
    setState(() => _selectedIds.clear());
    await _load();
  }

  Future<void> _reactivateStudents(List<StudentRecord> students) async {
    final targets = students.where((s) => s.status != 'active').toList();
    if (targets.isEmpty) {
      _showSnack('Los estudiantes seleccionados ya están activos');
      return;
    }
    for (final s in targets) {
      await updateStudentStatus(s.id, 'active');
    }
    Posthog().capture(
      eventName: 'student_status_changed',
      properties: {'status': 'active', 'student_count': targets.length},
    );
    if (!mounted) return;
    _showSnack('${targets.length} estudiante(s) reactivado(s)');
    setState(() => _selectedIds.clear());
    await _load();
  }

  List<StudentRecord> get _selectedStudents =>
      _allStudents.where((s) => _selectedIds.contains(s.id)).toList();

  // ── Delete ──

  Future<void> _delete(StudentRecord s) async {
    if (s.status != 'inactive') {
      _showSnack('Solo se pueden eliminar estudiantes retirados');
      return;
    }
    final hasPayments = await countPaymentsByStudent(s.id);
    if (!mounted) return;
    final confirm = await showAppDialog<bool>(
      context,
      title: 'Eliminar estudiante',
      subtitle: 'Esta acción no se puede deshacer',
      icon: Icons.warning_amber_rounded,
      destructive: true,
      maxWidth: 420,
      content: Text(
        hasPayments > 0
            ? '${s.name} tiene $hasPayments pago(s) asociado(s). Se eliminará junto con su historial. ¿Eliminar de todas formas?'
            : '¿Eliminar a ${s.name}? Se borrará su historial. Si solo dejó de asistir, usa Retirar.',
      ),
      actions: [
        OutlinedButton(
          onPressed: () => closeAppDialog(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => closeAppDialog(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          child: const Text('Eliminar'),
        ),
      ],
    );
    if (confirm != true) return;
    await deleteStudent(s.id);
    if (mounted) _showSnack('Estudiante eliminado');
    await _load();
  }

  Future<void> _batchGraduate() => _graduateStudents(_selectedStudents);

  Future<void> _batchRetire() => _retireStudents(_selectedStudents);

  Future<void> _batchReactivate() => _reactivateStudents(_selectedStudents);

  /// Mueve los estudiantes seleccionados a otro profesor.
  Future<void> _batchTeacher() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    if (_teachers.isEmpty) {
      _showSnack('No hay profesores registrados');
      return;
    }
    int? teacherId;
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AppDialogFrame(
          title: 'Cambiar profesor',
          subtitle: '${ids.length} estudiante(s) seleccionado(s)',
          icon: Icons.swap_horiz_rounded,
          maxWidth: 380,
          content: DropdownButtonFormField<int>(
            initialValue: teacherId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Nuevo profesor',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: _teachers
                .map((t) => DropdownMenuItem(
                      value: t.id,
                      child: Text(t.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setD(() => teacherId = v),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: teacherId == null
                  ? null
                  : () => Navigator.of(ctx).pop(teacherId),
              child: const Text('Cambiar'),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    final moved = await setStudentsTeacher(ids, picked);
    if (mounted) _showSnack('$moved estudiante(s) movido(s) de profesor');
    setState(() => _selectedIds.clear());
    await _load();
  }

  // ── Excel Export ──

  Future<void> _downloadTemplate() async {
    try {
      final excel = Excel.createExcel();
      excel.rename('Sheet1', 'Estudiantes');
      for (final name in excel.tables.keys.toList()) {
        if (name != 'Estudiantes' && excel.tables.length > 1) {
          excel.delete(name);
        }
      }
      final sheet = excel['Estudiantes'];

      const headers = [
        'Nombre', 'Profesor', 'Nivel', 'Modalidad', 'Correo', 'Teléfono',
        'Fecha de nacimiento', 'Fecha de inscripción', 'Género', 'Monto', 'Mes', 'Año',
      ];
      const widths = [26, 24, 16, 14, 26, 16, 20, 20, 14, 10, 12, 10];
      // req = obligatoria · opt = opcional · pay = solo si se registra un pago
      const kinds = ['req', 'req', 'opt', 'opt', 'opt', 'opt', 'opt', 'opt', 'req', 'pay', 'pay', 'pay'];

      final navy = ExcelColor.fromHexString('FF1E3A5F');
      final blue = ExcelColor.fromHexString('FF2563EB');
      final sky = ExcelColor.fromHexString('FFDBEAFE');
      final amber = ExcelColor.fromHexString('FFFEF3C7');
      final amberText = ExcelColor.fromHexString('FF92400E');
      final grayText = ExcelColor.fromHexString('FF6B7280');
      final zebra = ExcelColor.fromHexString('FFF8FAFC');
      final line = ExcelColor.fromHexString('FFCBD5E1');

      final border = xl.Border(
        borderStyle: xl.BorderStyle.Thin,
        borderColorHex: line,
      );

      CellStyle styled({
        ExcelColor bg = ExcelColor.none,
        ExcelColor fg = ExcelColor.black,
        bool bold = false,
        bool italic = false,
        int? size,
        HorizontalAlign align = HorizontalAlign.Left,
        bool wrap = false,
      }) =>
          CellStyle(
            backgroundColorHex: bg,
            fontColorHex: fg,
            bold: bold,
            italic: italic,
            fontSize: size,
            horizontalAlign: align,
            verticalAlign: VerticalAlign.Center,
            textWrapping: wrap ? TextWrapping.WrapText : null,
            leftBorder: border,
            rightBorder: border,
            topBorder: border,
            bottomBorder: border,
          );

      // Encabezado de la hoja
      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        CellIndex.indexByColumnRow(columnIndex: headers.length - 1, rowIndex: 0),
      );
      final title = sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0));
      title.value = TextCellValue('ELA Academy · Plantilla de Estudiantes');
      title.cellStyle = styled(
        bg: navy,
        fg: ExcelColor.white,
        bold: true,
        size: 16,
        align: HorizontalAlign.Center,
      );
      sheet.setRowHeight(0, 34);

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        CellIndex.indexByColumnRow(columnIndex: headers.length - 1, rowIndex: 1),
      );
      final subtitle = sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1));
      subtitle.value = TextCellValue(
        'Una fila por estudiante  ·  Azul = obligatorio  ·  Celeste = opcional  ·  Ámbar = pago (opcional)',
      );
      subtitle.cellStyle = styled(
        fg: grayText,
        italic: true,
        size: 10,
        align: HorizontalAlign.Center,
      );
      sheet.setRowHeight(1, 20);
      sheet.setRowHeight(2, 8);

      // Fila de encabezados
      for (var c = 0; c < headers.length; c++) {
        final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 3));
        cell.value = TextCellValue(headers[c]);
        cell.cellStyle = switch (kinds[c]) {
          'req' => styled(bg: blue, fg: ExcelColor.white, bold: true, size: 11, align: HorizontalAlign.Center, wrap: true),
          'pay' => styled(bg: amber, fg: amberText, bold: true, size: 11, align: HorizontalAlign.Center, wrap: true),
          _ => styled(bg: sky, fg: navy, bold: true, size: 11, align: HorizontalAlign.Center, wrap: true),
        };
        sheet.setColumnWidth(c, widths[c].toDouble());
      }
      sheet.setRowHeight(3, 30);

      // Filas vacías ya formateadas (zebra) para escribir los datos
      for (var r = 4; r < 24; r++) {
        final bg = (r - 4).isEven ? ExcelColor.white : zebra;
        for (var c = 0; c < headers.length; c++) {
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).cellStyle =
              styled(bg: bg, size: 10);
        }
        sheet.setRowHeight(r, 20);
      }

      // Hoja de instrucciones
      final guide = excel['Instrucciones'];
      guide.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 0),
      );
      final gTitle = guide.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0));
      gTitle.value = TextCellValue('Cómo llenar la plantilla');
      gTitle.cellStyle = styled(
        bg: navy,
        fg: ExcelColor.white,
        bold: true,
        size: 14,
        align: HorizontalAlign.Center,
      );
      guide.setRowHeight(0, 28);

      const guideHeaders = ['Columna', 'Descripción', '¿Obligatoria?'];
      const guideWidths = [22, 58, 16];
      for (var c = 0; c < guideHeaders.length; c++) {
        final cell = guide.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 2));
        cell.value = TextCellValue(guideHeaders[c]);
        cell.cellStyle = styled(bg: blue, fg: ExcelColor.white, bold: true, size: 11, align: HorizontalAlign.Center);
        guide.setColumnWidth(c, guideWidths[c].toDouble());
      }
      guide.setRowHeight(2, 24);

      const guideRows = [
        ['Nombre', 'Nombre completo del estudiante', 'Sí'],
        ['Profesor', 'Debe coincidir exactamente con el nombre del profesor en el sistema', 'Sí'],
        ['Género', 'Masculino / Femenino (también M o F)', 'Sí'],
        ['Nivel', 'Ej: 10mo Nivel. Nivel que cursa dentro del curso', 'No'],
        ['Modalidad', 'Ej: Sabatino. Define a qué curso activo entra', 'No'],
        ['Correo', 'Correo electrónico del estudiante o tutor', 'No'],
        ['Teléfono', 'Con o sin código de país', 'No'],
        ['Fecha de nacimiento', 'Formato 2/Dic/2026 (también AAAA-MM-DD)', 'No'],
        ['Fecha de inscripción', 'Desde este mes se cobra (2/Dic/2026 o AAAA-MM-DD)', 'No'],
        ['Monto', 'Si lo llenas, se registra un pago de esa fila', 'Solo con pago'],
        ['Mes', 'Enero…Diciembre o January…December', 'Solo con pago'],
        ['Año', 'Ej: 2026', 'Solo con pago'],
      ];
      for (var i = 0; i < guideRows.length; i++) {
        final r = 3 + i;
        final bg = i.isEven ? ExcelColor.white : zebra;
        for (var c = 0; c < 3; c++) {
          final cell = guide.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
          cell.value = TextCellValue(guideRows[i][c]);
          cell.cellStyle = styled(
            bg: bg,
            size: 10,
            bold: c == 0,
            wrap: c == 1,
            align: c == 2 ? HorizontalAlign.Center : HorizontalAlign.Left,
          );
        }
        guide.setRowHeight(r, 22);
      }

      final notes = [
        'Las filas vacías se ignoran; puedes borrar las que no uses.',
        'Los estudiantes duplicados (mismo nombre + profesor) se omiten.',
        'Las fechas se aceptan como 2/Dic/2026 o 2026-12-02.',
        'La modalidad decide el curso activo; el nivel lo cursa el estudiante.',
        'Si un profesor no existe, la app te pedirá asignarlo antes de importar.',
      ];
      for (var i = 0; i < notes.length; i++) {
        final r = 3 + guideRows.length + 1 + i;
        guide.merge(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r),
          CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: r),
        );
        final cell = guide.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r));
        cell.value = TextCellValue('• ${notes[i]}');
        cell.cellStyle = styled(fg: grayText, size: 10);
        guide.setRowHeight(r, 18);
      }

      final fileBytes = excel.encode();
      if (fileBytes == null) {
        _showImportError('No se pudo generar el archivo de la plantilla.');
        return;
      }

      final picked = await FilePicker.saveFile(
        dialogTitle: 'Guardar plantilla de estudiantes',
        fileName: 'Plantilla de Estudiantes.xlsx',
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        bytes: Uint8List.fromList(fileBytes),
      );
      if (picked == null || picked.isEmpty) return;
      if (Platform.isAndroid || Platform.isIOS) {
        // En móvil el plugin ya escribió los bytes vía SAF y devuelve la ruta
        // del documento; no se puede reescribir con File().
        if (mounted) _showSnack('Plantilla guardada correctamente');
        return;
      }
      final path = picked.toLowerCase().endsWith('.xlsx') ? picked : '$picked.xlsx';
      if (path != picked) {
        await File(path).writeAsBytes(fileBytes, flush: true);
      }
      if (mounted) _showSnack('Plantilla guardada en $path');
    } catch (e) {
      _showImportError('No se pudo generar la plantilla.\n\n$e');
    }
  }

  // ── Excel Import ──

  bool _importProcessing = false;
  List<ExcelImportRow> _importRows = [];
  List<String> _unresolvedTeachers = [];
  Map<String, int> _teacherResolutionMap = {};
  Map<String, int?> _tentativeTeacherMap = {};
  bool _hasPaymentColumns = false;
  /// Curso al que se mandan las filas del Excel que no tienen curso activo
  /// para su modalidad (o que no traen modalidad). Null = dejarlas sin curso.
  int? _importDefaultCursoId;
  Map<String, dynamic>? _importResult;
  Map<String, dynamic>? _paymentImportResult;
  String? _importFileName;
  List<String> _importErrorMessages = [];

  Future<void> _triggerFileImport() async {
    final go = await _showImportWarning();
    if (go != true) return;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.first.path;
      if (path == null || path.isEmpty) {
        _showImportError('No se pudo obtener la ruta del archivo seleccionado.');
        return;
      }
      _importFileName = result.files.first.name;
      await _processExcel(path);
    } catch (e) {
      _showImportError('No se pudo leer el archivo.\n\n$e');
    }
  }

  /// Aviso que se muestra siempre antes de elegir el archivo: la importación
  /// no crea profesores ni cursos, solo estudiantes.
  Future<bool?> _showImportWarning() {
    final theme = Theme.of(context);
    return showAppDialog<bool>(
      context,
      title: 'Antes de importar',
      subtitle: 'La importación solo crea estudiantes',
      icon: Icons.info_outline,
      maxWidth: 480,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Revisa esto primero:',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          _warningItem(
            theme,
            Icons.person_outline,
            'Los profesores deben existir ya en el sistema',
            'El Excel no los crea. Créalos en Miembros antes de importar.',
          ),
          _warningItem(
            theme,
            Icons.spellcheck,
            'El nombre del profesor debe coincidir',
            'No importan mayúsculas, tildes, puntos ni el prefijo "Prof.", '
                'pero sí el resto del nombre y apellidos.',
          ),
          _warningItem(
            theme,
            Icons.help_outline,
            'Si un nombre no coincide, se te pedirá asignarlo',
            'Solo podrás elegir entre los profesores existentes. '
                'Si cancelas, no se importa ningún estudiante.',
          ),
          _warningItem(
            theme,
            Icons.class_outlined,
            'Sin curso activo el estudiante queda sin curso',
            'La modalidad del archivo decide el curso. Si no hay un curso activo '
                'para esa modalidad, el estudiante se crea igual y lo puedes '
                'matricular después en Niveles y Cursos.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => closeAppDialog(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => closeAppDialog(context, true),
          child: const Text('Elegir archivo'),
        ),
      ],
    );
  }

  Widget _warningItem(ThemeData theme, IconData icon, String title, String detail) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 2),
                Text(detail,
                    style: TextStyle(
                        fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showImportError(String message) {
    if (!mounted) return;
    showAppDialog<void>(
      context,
      title: 'No se pudo importar',
      icon: Icons.error_outline_rounded,
      destructive: true,
      maxWidth: 480,
      content: Text(message),
      actions: [
        FilledButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Entendido'),
        ),
      ],
    );
  }

  String _normKey(String raw) {
    var s = raw.trim().toLowerCase();
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n'};
    accents.forEach((k, v) => s = s.replaceAll(k, v));
    return s.replaceAll(RegExp(r'\s+'), '_');
  }

  /// Normaliza nombres para compararlos: sin tildes, sin signos,
  /// espacios colapsados y sin títulos ("Prof.", "Profesor", "Lic.").
  String _normName(String raw) {
    var s = raw.trim().toLowerCase();
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n'};
    accents.forEach((k, v) => s = s.replaceAll(k, v));
    s = s.replaceAll(RegExp(r'[.,;:()\[\]/\\_\-]'), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(
      RegExp(r'^(prof|profe|profesor|profesora|docente|teacher|lic|sr|sra|srta)\s+'),
      '',
    );
    return s.trim();
  }

  /// Encabezados en español → columna canónica, para que un Excel propio entre
  /// sin renombrar nada.
  static const Map<String, String> _headerAliases = {
    'nombre': 'name',
    'nombre_completo': 'name',
    'estudiante': 'name',
    'profesor': 'teacher',
    'docente': 'teacher',
    'nivel': 'level',
    'grado': 'level',
    'modalidad': 'modality',
    'turno': 'modality',
    'correo': 'email',
    'correo_electronico': 'email',
    'telefono': 'phone',
    'celular': 'phone',
    'whatsapp': 'phone',
    'nacimiento': 'birth_date',
    'fecha_de_nacimiento': 'birth_date',
    'inscripcion': 'enrollment_date',
    'fecha_de_inscripcion': 'enrollment_date',
    'genero': 'gender',
    'sexo': 'gender',
    'monto': 'amount',
    'pago': 'amount',
    'mes': 'month',
    'ano': 'year',
  };

  String? _normGender(String raw) {
    final v = raw.trim().toLowerCase();
    if (v.isEmpty) return null;
    if (v.startsWith('f') || v.contains('mujer') || v.contains('female')) return 'Femenino';
    if (v.startsWith('m') || v.contains('hombre') || v.contains('male')) return 'Masculino';
    if (v.startsWith('o') || v.contains('otro')) return 'Otro';
    return null;
  }

  Future<void> _processExcel(String filePath) async {
    _importRows = [];
    _importResult = null;
    _paymentImportResult = null;
    _importErrorMessages = [];
    _importDefaultCursoId = null;
    final bytes = await File(filePath).readAsBytes();
    final excel = Excel.decodeBytes(bytes);

    Sheet? sheet;
    for (final entry in excel.tables.entries) {
      if (entry.key.toLowerCase() == 'estudiantes' && entry.value.rows.isNotEmpty) {
        sheet = entry.value;
        break;
      }
    }
    if (sheet == null) {
      for (final candidate in excel.tables.values) {
        if (candidate.rows.isNotEmpty) {
          sheet = candidate;
          break;
        }
      }
    }
    if (sheet == null) {
      _showImportError('El archivo no contiene datos.');
      return;
    }

    // La plantilla trae título y subtítulo arriba, así que se busca la fila
    // que realmente contiene los encabezados (al menos 2 columnas conocidas).
    const canonicalHeaders = {
      'name', 'teacher', 'gender', 'level', 'modality', 'email', 'phone',
      'birth_date', 'enrollment_date', 'amount', 'month', 'year',
    };
    List<String> headers = const [];
    var headerRow = -1;
    for (var r = 0; r < sheet.rows.length && r < 15; r++) {
      final mapped = sheet.rows[r].map((c) {
        final key = _normKey(c?.value?.toString() ?? '');
        return _headerAliases[key] ?? key;
      }).toList();
      if (mapped.where(canonicalHeaders.contains).length >= 2) {
        headers = mapped;
        headerRow = r;
        break;
      }
    }
    if (headerRow < 0) {
      _showImportError(
        'No se encontró la fila de encabezados.\n\n'
        'Debe haber una fila con al menos dos columnas conocidas: '
        'Nombre, Profesor, Género, Nivel, Modalidad, Correo, Teléfono, '
        'Fecha de nacimiento, Fecha de inscripción, Monto, Mes o Año.',
      );
      return;
    }

    const requiredHeaders = ['name', 'teacher', 'gender'];
    final missing = requiredHeaders.where((h) => !headers.contains(h)).toList();
    if (missing.isNotEmpty) {
      final found = headers.where((h) => h.isNotEmpty).toSet().join(', ');
      _showImportError(
        'Faltan columnas obligatorias: ${missing.join(', ')}.\n\n'
        'Columnas encontradas: ${found.isEmpty ? '(ninguna)' : found}\n\n'
        'Las columnas obligatorias son: Nombre, Profesor y Género '
        '(también se aceptan name, teacher, gender).\n'
        'La columna Año solo hace falta si registras un pago.',
      );
      return;
    }

    final monthNames = ['Enero','Febrero','Marzo','Abril','Mayo','Junio','Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
    final rows = <ExcelImportRow>[];
    final uniqueTeachers = <String>{};
    final dataRows = <(int, List<Data?>)>[];

    for (var i = headerRow + 1; i < sheet.rows.length; i++) {
      final raw = sheet.rows[i];
      if (raw.every((c) => (c?.value?.toString() ?? '').trim().isEmpty)) continue;
      dataRows.add((i + 1, raw));
    }

    if (dataRows.isEmpty) {
      _showImportError('El archivo solo tiene encabezados, no hay filas para importar.');
      return;
    }

    for (final entry in dataRows) {
      final rowNumber = entry.$1;
      final raw = entry.$2;
      final data = <String, String>{};
      for (var j = 0; j < headers.length; j++) {
        if (headers[j].isEmpty) continue;
        data[headers[j]] = j < raw.length ? (raw[j]?.value?.toString() ?? '').trim() : '';
      }

      final studentErrors = <String>[];
      final paymentErrors = <String>[];

      final name = data['name'] ?? '';
      final teacherName = data['teacher'] ?? '';
      final genderRaw = data['gender'] ?? '';
      final gender = _normGender(genderRaw);

      if (name.isEmpty) studentErrors.add('Nombre requerido');
      if (teacherName.isEmpty) studentErrors.add('Profesor requerido');
      if (genderRaw.isEmpty) {
        studentErrors.add('Género requerido');
      } else if (gender == null) {
        studentErrors.add('Género no válido: "$genderRaw"');
      } else {
        data['gender'] = gender;
      }

      if (teacherName.isNotEmpty) uniqueTeachers.add(teacherName);

      final amountRaw = data['amount'] ?? '';
      final hasPayment = amountRaw.isNotEmpty;
      final yearRaw = data['year'] ?? '';

      if (hasPayment) {
        final amount = double.tryParse(amountRaw.replaceAll(',', '.'));
        if (amount == null || amount <= 0) {
          paymentErrors.add('amount debe ser un número positivo');
        }
        final monthRaw = data['month'] ?? '';
        final monthKey = monthRaw.toLowerCase();
        const englishMonths = ['january','february','march','april','may','june','july','august','september','october','november','december'];
        final month = monthNames.firstWhere(
          (m) => m.toLowerCase() == monthKey,
          orElse: () {
            final idx = englishMonths.indexOf(monthKey);
            return idx >= 0 ? monthNames[idx] : '';
          },
        );
        if (monthRaw.isEmpty) {
          paymentErrors.add('month requerido');
        } else if (month.isEmpty) {
          paymentErrors.add('month "$monthRaw" no válido');
        } else {
          data['month'] = month;
        }
        if (yearRaw.isEmpty) {
          paymentErrors.add('year requerido');
        } else if (int.tryParse(yearRaw) == null) {
          paymentErrors.add('year debe ser un número');
        }
      } else if (yearRaw.isNotEmpty && int.tryParse(yearRaw) == null) {
        paymentErrors.add('year debe ser un número');
      }

      rows.add(ExcelImportRow(
        row: rowNumber, data: data, studentErrors: studentErrors,
        hasPayment: hasPayment, paymentErrors: paymentErrors,
      ));
    }

    _importRows = rows;
    _hasPaymentColumns = rows.any((r) => r.hasPayment);

    final resolved = <String, int>{};
    final unresolved = <String>[];
    for (final tName in uniqueTeachers) {
      final target = _normName(tName);
      final match = _teachers.cast<TeacherWithCount?>().firstWhere(
        (t) => t != null && _normName(t.name) == target, orElse: () => null,
      );
      if (match != null) { resolved[tName] = match.id; }
      else { unresolved.add(tName); }
    }

    if (unresolved.isNotEmpty) {
      setState(() {
        _unresolvedTeachers = unresolved;
        _tentativeTeacherMap = {};
        _teacherResolutionMap = resolved;
      });
      if (mounted) _showTeacherResolutionDialog();
      return;
    }

    _teacherResolutionMap = resolved;
    _importResult = null;
    _paymentImportResult = null;
    if (mounted) await _showImportDialog();
  }

  void _showTeacherResolutionDialog() {
    final theme = Theme.of(context);
    showAppDialog(
      context,
      title: 'Profesores no encontrados',
      subtitle: 'Asigna un profesor para cada nombre no reconocido',
      icon: Icons.person_search_outlined,
      maxWidth: 420,
      barrierDismissible: false,
      content: StatefulBuilder(
        builder: (ctx, setDState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._unresolvedTeachers.map((name) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  DropdownButtonFormField<int>(
                    initialValue: _tentativeTeacherMap[name],
                    isExpanded: true,
                    decoration: const InputDecoration(
                      hintText: 'Seleccionar profesor',
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 0,
                        child: Text(
                          '— Seleccionar —',
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      ..._teachers.map((t) => DropdownMenuItem(
                        value: t.id,
                        child: Text(t.name),
                      )),
                    ],
                    onChanged: (v) =>
                        setDState(() => _tentativeTeacherMap[name] = v),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            closeAppDialog(context);
            setState(() {
              _unresolvedTeachers = [];
              _tentativeTeacherMap = {};
            });
            _resetImportState();
          },
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            for (final name in _unresolvedTeachers) {
              if (!_tentativeTeacherMap.containsKey(name) ||
                  _tentativeTeacherMap[name] == 0) {
                _showSnack('Debe asignar un profesor para "$name"');
                return;
              }
            }
            for (final name in _unresolvedTeachers) {
              _teacherResolutionMap[name] = _tentativeTeacherMap[name]!;
            }
            closeAppDialog(context);
            _importResult = null;
            _paymentImportResult = null;
            _showImportDialog();
          },
          child: const Text('Confirmar'),
        ),
      ],
    );
  }

  Future<void> _showImportDialog() async {
    final valid = _importRows.where((r) => r.isValid).toList();
    final invalid = _importRows.where((r) => !r.isValid).toList();

    final existing = await getAllStudents();
    if (!mounted) return;
    final existingKeys = existing.map((s) => '${s.name.toLowerCase()}|${s.teacherId}').toSet();
    bool isDuplicate(ExcelImportRow r) {
      final teacherId = _teacherResolutionMap[r.data['teacher'] ?? ''];
      if (teacherId == null) return false;
      return existingKeys.contains('${(r.data['name'] ?? '').toLowerCase()}|$teacherId');
    }

    final toCreate = valid.where((r) => !isDuplicate(r)).toList();
    final duplicates = valid.where(isDuplicate).length;
    final validWithPayment = toCreate.where((r) => r.hasPayment && r.paymentErrors.isEmpty).length;
    final paymentErrors = toCreate.where((r) => r.hasPayment && r.paymentErrors.isNotEmpty).length;

    // Filas que no caen en ningún curso activo: sin modalidad en el archivo o
    // sin curso para esa modalidad. Se resuelven aquí, sin pasos extra.
    final activeCursos = _cursos.where((c) => c.status == 'active').toList();
    bool tieneCurso(ExcelImportRow r) {
      final m = (r.data['modality'] ?? '').trim();
      if (m.isEmpty) return false;
      return activeCursos.any((c) => c.modality == m);
    }

    final sinCurso = toCreate.where((r) => !tieneCurso(r)).length;
    // Solo estas se pueden mandar a un curso por defecto: las que sí traen
    // modalidad pero no tienen curso activo necesitan que se cree el curso,
    // no que se les cambie la modalidad.
    final sinModalidad =
        toCreate.where((r) => (r.data['modality'] ?? '').trim().isEmpty).length;

    final byTeacher = <String, int>{};
    for (final r in toCreate) {
      final name = r.data['teacher'] ?? '';
      byTeacher[name] = (byTeacher[name] ?? 0) + 1;
    }
    String teacherDisplay(String name) {
      final id = _teacherResolutionMap[name];
      if (id == null) return name;
      for (final t in _teachers) {
        if (t.id == id) return t.name;
      }
      return name;
    }

    final colors = AppColors.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AppDialogFrame(
          title: _importResult != null
              ? 'Resultado de la importación'
              : 'Resumen de importación',
          icon: _importResult != null
              ? Icons.check_circle_outline
              : Icons.upload_file_outlined,
          maxWidth: 600,
          content: _importResult != null
              ? _buildImportResult(setDState)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                        if (_importFileName != null)
                          Text('Archivo: $_importFileName',
                              style: TextStyle(fontSize: 12, color: colors.neutral)),
                        const SizedBox(height: 12),
                        _summaryRow('Filas leídas', '${_importRows.length}'),
                        _summaryRow('Se crearán', '${toCreate.length} estudiante(s)',
                            color: toCreate.isEmpty ? colors.danger : colors.success),
                        if (duplicates > 0)
                          _summaryRow('Ya existen (se omiten)', '$duplicates'),
                        if (invalid.isNotEmpty)
                          _summaryRow('Con errores', '${invalid.length}', color: colors.danger),
                        if (_hasPaymentColumns)
                          _summaryRow('Incluye pagos', 'Sí'),
                        if (validWithPayment > 0)
                          _summaryRow('Pagos a crear', '$validWithPayment'),
                        if (paymentErrors > 0)
                          _summaryRow('Pagos con errores', '$paymentErrors', color: colors.danger),
                        if (sinCurso > 0)
                          _summaryRow('Sin curso activo', '$sinCurso', color: colors.warning),
                        if (sinModalidad > 0 && activeCursos.isNotEmpty) ...[
                          const SizedBox(height: AppSpace.md),
                          DropdownButtonFormField<int>(
                            initialValue: _importDefaultCursoId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Asignar las filas sin modalidad a',
                              helperText: 'Las que traen modalidad sin curso activo '
                                  'quedan sin curso',
                            ),
                            items: [
                              const DropdownMenuItem<int>(
                                value: null,
                                child: Text('Dejar sin curso'),
                              ),
                              ...activeCursos.map((c) => DropdownMenuItem<int>(
                                    value: c.id,
                                    child: Text(
                                      c.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )),
                            ],
                            onChanged: (v) => setDState(() => _importDefaultCursoId = v),
                          ),
                        ],
                        if (byTeacher.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          const Text('Delegación por profesor:',
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(height: 6),
                          ...byTeacher.entries.map((e) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    const AppIcon(Icons.school_outlined, size: 15),
                                    const SizedBox(width: 6),
                                    Expanded(child: Text(teacherDisplay(e.key), style: const TextStyle(fontSize: 13))),
                                    Text('${e.value}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                  ],
                                ),
                              )),
                        ],
                        if (invalid.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          const Text('Filas con errores:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(height: 4),
                          Container(
                            constraints: const BoxConstraints(maxHeight: 180),
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: invalid.map((r) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    'Fila ${r.row}: ${r.data['name']?.isNotEmpty == true ? r.data['name'] : '(sin nombre)'} — ${r.studentErrors.join(', ')}${r.paymentErrors.isNotEmpty ? ' | Pago: ${r.paymentErrors.join(', ')}' : ''}',
                                    style: TextStyle(fontSize: 12, color: colors.danger),
                                  ),
                                )).toList(),
                              ),
                            ),
                          ),
                        ],
                        if (toCreate.isEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            invalid.isNotEmpty
                                ? 'No hay filas válidas para importar. Corrige el archivo y vuelve a intentarlo.'
                                : 'Todas las filas ya existen en el sistema; no hay nada nuevo que importar.',
                            style: TextStyle(fontSize: 13, color: colors.danger),
                          ),
                        ],
                        if (_importProcessing) ...[
                          const SizedBox(height: 16),
                          const LinearProgressIndicator(),
                          const SizedBox(height: 8),
                          const Text('Procesando...'),
                        ],
                      ],
                  ),
          actions: [
            TextButton(
              onPressed: _importProcessing ? null : () {
                Navigator.of(ctx).pop();
                _resetImportState();
              },
              child: Text(_importResult != null ? 'Cerrar' : 'Cancelar'),
            ),
            if (_importResult == null)
              FilledButton(
                onPressed: (toCreate.isEmpty || _importProcessing)
                    ? null
                    : () {
                        _importProcessing = true;
                        setDState(() {});
                        _handleImport().then((_) {
                          if (mounted) setDState(() {});
                        });
                      },
                child: Text(_importProcessing ? 'Importando...' : 'Importar ${toCreate.length}'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  void _resetImportState() {
    setState(() {
      _importRows = [];
      _importResult = null;
      _paymentImportResult = null;
      _teacherResolutionMap = {};
      _hasPaymentColumns = false;
      _importErrorMessages = [];
      _importFileName = null;
      _importDefaultCursoId = null;
    });
  }

  Widget _buildImportResult(StateSetter setDState) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_importResult != null) ...[
          Text('✅ ${_importResult!['success']} estudiante(s) creado(s)',
              style: TextStyle(color: colors.success)),
          if ((_importResult!['errors'] as int) > 0)
            Text('❌ ${_importResult!['errors']} error(es)',
                style: TextStyle(color: colors.danger)),
          if ((_importResult!['skipped'] as int) > 0)
            Text('⏭️ ${_importResult!['skipped']} fila(s) omitida(s) por duplicado'),
          if (((_importResult!['sin_curso'] as int?) ?? 0) > 0)
            Text(
              '⚠️ ${_importResult!['sin_curso']} estudiante(s) sin curso: '
              'no había curso activo para su modalidad',
              style: TextStyle(color: colors.warning),
            ),
        ],
        if (_paymentImportResult != null) ...[
          const SizedBox(height: 12),
          Text('💵 ${_paymentImportResult!['success']} pago(s) creado(s)',
              style: TextStyle(color: colors.success)),
          if ((_paymentImportResult!['errors'] as int) > 0)
            Text('❌ ${_paymentImportResult!['errors']} error(es) de pago',
                style: TextStyle(color: colors.danger)),
        ],
        if (_importErrorMessages.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Detalle de errores:',
              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Container(
            constraints: const BoxConstraints(maxHeight: 200),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: _importErrorMessages
                    .map((m) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(m, style: TextStyle(fontSize: 12, color: colors.danger)),
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  String? _emptyToNull(String? value) {
    final v = value?.trim() ?? '';
    return v.isEmpty ? null : v;
  }

  /// Meses aceptados en el Excel: nombre corto o completo, en español o inglés.
  static const Map<String, int> _monthAliases = {
    'ene': 1, 'enero': 1, 'jan': 1, 'january': 1,
    'feb': 2, 'febrero': 2, 'february': 2,
    'mar': 3, 'marzo': 3, 'march': 3,
    'abr': 4, 'abril': 4, 'apr': 4, 'april': 4,
    'may': 5, 'mayo': 5,
    'jun': 6, 'junio': 6, 'june': 6,
    'jul': 7, 'julio': 7, 'july': 7,
    'ago': 8, 'agosto': 8, 'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'septiembre': 9, 'setiembre': 9, 'september': 9,
    'oct': 10, 'octubre': 10, 'october': 10,
    'nov': 11, 'noviembre': 11, 'november': 11,
    'dic': 12, 'diciembre': 12, 'dec': 12, 'december': 12,
  };

  String _normMonthToken(String raw) {
    var v = raw.trim().toLowerCase();
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u'};
    accents.forEach((k, rep) => v = v.replaceAll(k, rep));
    return v;
  }

  /// Acepta la fecha visible de la app (`2/Dic/2026`, `2 diciembre 2026`,
  /// `2-12-2026`) y también ISO (`2026-12-02`), porque el Excel lo llena una
  /// persona. Devuelve el `yyyy-MM-dd` que guarda la base.
  String? _isoDate(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;

    final iso = DateTime.tryParse(v);
    if (iso != null) {
      return '${iso.year}-${iso.month.toString().padLeft(2, '0')}-${iso.day.toString().padLeft(2, '0')}';
    }

    final match = RegExp(
      r'^(\d{1,2})\s*[/\-.\s]\s*([A-Za-zÁÉÍÓÚÜÑáéíóúüñ]+|\d{1,2})\s*[/\-.\s]\s*(\d{2,4})$',
    ).firstMatch(v);
    if (match == null) return v;

    final first = int.parse(match.group(1)!);
    final secondRaw = match.group(2)!;
    final yearRaw = int.parse(match.group(3)!);
    final year = yearRaw < 100 ? 2000 + yearRaw : yearRaw;
    final secondIsNumber = RegExp(r'^\d+$').hasMatch(secondRaw);

    int? second;
    if (secondIsNumber) {
      second = int.parse(secondRaw);
    } else {
      second = _monthAliases[_normMonthToken(secondRaw)];
    }
    if (second == null) return v;

    // Con mes numérico se asume día/mes (formato de la app); si el segundo
    // número no puede ser un mes, se interpreta como mes/día.
    final int day;
    final int month;
    if (secondIsNumber && second > 12 && first <= 12) {
      day = second;
      month = first;
    } else {
      day = first;
      month = second;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) return v;

    final date = DateTime(year, month, day);
    if (date.month != month || date.day != day) return v;
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _handleImport() async {
    _importProcessing = true;
    var studentSuccess = 0, skipped = 0, studentErrors = 0, sinCurso = 0;
    var paymentSuccess = 0, paymentErrorsCount = 0;
    _importErrorMessages = [];

    final existing = await getAllStudents();
    final existingSet = <String, int>{
      for (final s in existing) '${s.name.toLowerCase()}|${s.teacherId}': s.id,
    };
    final studentMap = <String, int>{};
    final seenStudent = <String>{};

    for (final item in _importRows) {
      if (item.studentErrors.isNotEmpty) continue;
      final d = item.data;
      final teacherId = _teacherResolutionMap[d['teacher'] ?? ''];
      if (teacherId == null) {
        studentErrors++;
        _importErrorMessages.add('Fila ${item.row}: profesor "${d['teacher']}" no resuelto');
        continue;
      }
      final key = '${d['name']!.toLowerCase()}|$teacherId';
      if (seenStudent.contains(key)) {
        skipped++;
        continue;
      }
      seenStudent.add(key);

      if (existingSet.containsKey(key)) {
        studentMap[key] = existingSet[key]!;
        skipped++;
        continue;
      }

      final rowLevel = _emptyToNull(d['level']);
      final rowModality = _emptyToNull(d['modality']);
      var importCurso = await getActiveCursoForModality(rowModality);
      if (importCurso == null && rowModality == null && _importDefaultCursoId != null) {
        importCurso = _cursos.cast<CursoRecord?>().firstWhere(
              (c) => c?.id == _importDefaultCursoId,
              orElse: () => null,
            );
      }
      if (importCurso == null) sinCurso++;
      try {
        final studentId = await createStudent(
          name: d['name']!,
          email: _emptyToNull(d['email']),
          phone: _emptyToNull(d['phone']),
          birthDate: _isoDate(d['birth_date']),
          enrollmentDate: _isoDate(d['enrollment_date']),
          teacherId: teacherId,
          level: rowLevel,
          modality: rowModality,
          gender: d['gender'],
          cursoId: importCurso?.id,
          status: 'active',
        );
        studentMap[key] = studentId;
        studentSuccess++;
      } catch (e) {
        studentErrors++;
        _importErrorMessages.add('Fila ${item.row} (${d['name']}): no se pudo crear el estudiante ($e)');
      }
    }

    final existingPayments = await getPayments();
    final paymentSeen = existingPayments.map((p) => '${p.studentId}|${p.month}|${p.year}').toSet();

    final waCreatedIds = <int>[];
    for (final item in _importRows) {
      if (item.studentErrors.isNotEmpty) continue;
      if (!item.hasPayment) continue;
      if (item.paymentErrors.isNotEmpty) { paymentErrorsCount++; continue; }
      final d = item.data;
      final teacherId = _teacherResolutionMap[d['teacher'] ?? ''];
      if (teacherId == null) { paymentErrorsCount++; continue; }
      final key = '${d['name']!.toLowerCase()}|$teacherId';
      final studentId = studentMap[key];
      if (studentId == null) {
        paymentErrorsCount++;
        _importErrorMessages.add('Fila ${item.row} (${d['name']}): el pago no se registró porque el estudiante no se creó');
        continue;
      }

      final payKey = '$studentId|${d['month']}|${d['year']}';
      if (paymentSeen.contains(payKey)) { skipped++; continue; }
      paymentSeen.add(payKey);

      try {
        final payId = await createPayment(
          studentId: studentId,
          amount: double.parse((d['amount'] ?? '').replaceAll(',', '.')),
          date: DateTime.now().toIso8601String().split('T')[0],
          method: 'Efectivo',
          month: d['month'],
          year: int.parse(d['year'] ?? ''),
          whatsappPending: true,
        );
        waCreatedIds.add(payId);
        paymentSuccess++;
      } catch (e) {
        paymentErrorsCount++;
        _importErrorMessages.add('Fila ${item.row} (${d['name']}): no se pudo crear el pago ($e)');
      }
    }

    if (waCreatedIds.isNotEmpty) {
      ref
          .read(whatsAppStateProvider.notifier)
          .notifyPaymentsCreated(waCreatedIds);
    }
    Analytics.log(
      'student import finished',
      level: studentErrors + paymentErrorsCount > 0
          ? PostHogLogSeverity.warn
          : PostHogLogSeverity.info,
      attributes: {
        'created_count': studentSuccess,
        'error_count': studentErrors,
        'skipped_count': skipped,
        'payment_error_count': paymentErrorsCount,
      },
    );
    Posthog().capture(
      eventName: 'students_imported',
      properties: {
        'created_count': studentSuccess,
        'error_count': studentErrors,
        'skipped_count': skipped,
        'payment_count': paymentSuccess,
        'payment_error_count': paymentErrorsCount,
      },
    );
    _importProcessing = false;
    _importResult = {
      'success': studentSuccess,
      'errors': studentErrors,
      'skipped': skipped,
      'sin_curso': sinCurso,
    };
    _paymentImportResult = {'success': paymentSuccess, 'errors': paymentErrorsCount};
  }

  // ── Help Modal ──

  void _showHelpModal() {
    showAppDialog(
      context,
      title: 'Ayuda · Importar estudiantes',
      subtitle: 'Plantilla, columnas y reglas de la importación',
      icon: Icons.help_outline,
      maxWidth: 520,
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Plantilla', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • Botón "Plantilla" genera "Plantilla de Estudiantes.xlsx"'),
          Text('  • El sistema te pregunta dónde guardarla'),
          Text('  • El archivo tiene una sola hoja: "Estudiantes"'),
          SizedBox(height: 12),
          Text('Columnas obligatorias:', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • name / nombre — Nombre completo del estudiante'),
          Text('  • teacher / profesor — Nombre del profesor (debe existir en el sistema)'),
          Text('  • gender / género — Masculino / Femenino / Otro (también M o F)'),
          SizedBox(height: 12),
          Text('Columnas opcionales:', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • level / nivel — Nivel que cursa el estudiante (opcional)'),
          Text('  • modality / modalidad — Modalidad; define el curso activo al que entra'),
          Text('  • email / correo — Correo electrónico'),
          Text('  • phone / teléfono — Teléfono'),
          Text('  • birth_date / fecha de nacimiento — 2/Dic/2026 (o AAAA-MM-DD)'),
          Text('  • enrollment_date / fecha de inscripción — desde qué mes se cobra (2/Dic/2026)'),
          SizedBox(height: 12),
          Text('Columnas de pago (opcional):', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • amount — Monto del pago (si se deja vacía, no se crea pago)'),
          Text('  • month — Mes del pago (Enero...Diciembre o January...December)'),
          Text('  • year / año — Año del pago (solo hace falta si registras un pago)'),
          SizedBox(height: 12),
          Text('Estados del estudiante:', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • Activo — estudiante en curso'),
          Text('  • Retirado — estudiante que dejó la academia'),
          Text('  • Graduado — estudiante que completó el nivel'),
          SizedBox(height: 12),
          Text('Notas:', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text('  • La primera fila debe contener los nombres de columna'),
          Text('  • Los encabezados se aceptan en inglés o español'),
          Text('  • Los estudiantes duplicados se omiten automáticamente'),
          Text('  • Las fechas se aceptan como 2/Dic/2026 o 2026-12-02'),
          Text('  • La modalidad decide el curso; sin curso activo el estudiante queda sin matrícula'),
          Text('  • Si el profesor no existe en el sistema, se pedirá asignarlo manualmente'),
          Text('  • Si no hay un curso activo para esa modalidad, el estudiante se crea sin curso y se puede matricular después en Niveles y Cursos'),
          Text('  • Antes de importar verás un resumen con cuántos se crearán y a qué profesor'),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Entendido'),
        ),
      ],
    );
  }

  // ── Detail ──

  void _showDetail(StudentRecord s) {
    final teacherName = _teacherMap[s.teacherId] ?? '-';
    showAppDialog(
      context,
      title: s.name,
      subtitle: 'Ficha del estudiante',
      icon: Icons.person_outline,
      maxWidth: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _detailRow('Estado', s.status ?? '-'),
          _detailRow('Email', s.email ?? '-'),
          _detailRow('Teléfono', s.phone ?? '-'),
          _detailRow('Fecha de nacimiento',
              s.birthDate == null || s.birthDate!.isEmpty ? '-' : formatDate(s.birthDate)),
          _detailRow('Profesor', teacherName),
          _detailRow('Nivel', s.level ?? '-'),
          _detailRow('Modalidad', s.modality ?? '-'),
          _detailRow('Género', s.gender ?? '-'),
          _detailRow('Fecha de inscripción',
              s.enrollmentDate == null || s.enrollmentDate!.isEmpty
                  ? '-'
                  : formatDate(s.enrollmentDate)),
          if (s.notes != null && s.notes!.isNotEmpty)
            _detailRow('Notas', s.notes!),
        ],
      ),
      actions: [
        if (s.status == 'inactive')
          TextButton(
            onPressed: () {
              closeAppDialog(context);
              _delete(s);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Eliminar'),
          ),
        TextButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    AppSnack.info(context, msg);
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;
    final allSelected = filtered.isNotEmpty && _selectedIds.length == filtered.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final isCompact = constraints.maxWidth < 1180;
        final useCards = constraints.maxWidth < 780;
        final hp = isMobile ? 12.0 : 24.0;

        return Scaffold(
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hp,
                  isMobile ? AppSpace.sm : AppSpace.xl,
                  hp,
                  0,
                ),
                child: AppPageHeader(
                  title: 'Estudiantes',
                  subtitle: _isStaff
                      ? '${filtered.length} en tu lista'
                      : '${filtered.length} de ${_allStudents.length} en la lista',
                  icon: Icons.people_outline_rounded,
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                ),
              ),
              // Filters bar
              Padding(
                padding: EdgeInsets.fromLTRB(hp, 0, hp, 0),
                child: isMobile
                    ? _buildMobileFilterBar(theme)
                    : isCompact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _statusPopover(theme),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SearchOverlayButton(
                              hintText: 'Buscar estudiante...',
                              initialQuery: _query,
                              onChanged: _onSearchChanged,
                            ),
                            if (!_isStaff) ...[
                              OutlinedButton.icon(
                                onPressed: _downloadTemplate,
                                icon: const AppIcon(Icons.description_outlined, size: 16),
                                label: const Text('Plantilla', style: TextStyle(fontSize: 11)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _triggerFileImport,
                                icon: const AppIcon(Icons.file_upload_outlined, size: 16),
                                label: const Text('Importar', style: TextStyle(fontSize: 11)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              IconButton(
                                onPressed: _showHelpModal,
                                icon: const AppIcon(Icons.help_outline, size: 18),
                                tooltip: 'Ayuda formato Excel',
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                            FilledButton.icon(
                              onPressed: _create,
                              icon: const AppIcon(Icons.add, size: 16),
                              label: const Text('Nuevo', style: TextStyle(fontSize: 11)),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            ..._buildFilterDropdowns(theme, false),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _statusPopover(theme),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: InputDecoration(
                              hintText: 'Buscar estudiante...',
                              prefixIcon: const AppIcon(Icons.search, size: 20),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: const AppIcon(Icons.clear, size: 18),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                    )
                                  : null,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                              isDense: true,
                            ),
                            onChanged: _onSearchChanged,
                          ),
                        ),
                        ..._buildFilterDropdowns(theme, false),
                        if (!_isStaff) ...[
                          OutlinedButton.icon(
                            onPressed: _downloadTemplate,
                            icon: const AppIcon(Icons.description_outlined, size: 18),
                            label: const Text('Plantilla', style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _triggerFileImport,
                            icon: const AppIcon(Icons.file_upload_outlined, size: 18),
                            label: const Text('Importar', style: TextStyle(fontSize: 12)),
                          ),
                          IconButton(
                            onPressed: _showHelpModal,
                            icon: const AppIcon(Icons.help_outline, size: 20),
                            tooltip: 'Ayuda formato Excel',
                          ),
                        ],
                        FilledButton.icon(
                          onPressed: _create,
                          icon: const AppIcon(Icons.add, size: 18),
                          label: const Text('Nuevo'),
                        ),
                      ],
                    ),
              ),
              const SizedBox(height: AppSpace.md),
              // Table
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const AppLoader()
                        : filtered.isEmpty
                            ? _buildEmpty(theme)
                            : _buildTable(theme, filtered, allSelected, isMobile: true))
                    : Padding(
                        padding: EdgeInsets.fromLTRB(hp, 0, hp, hp),
                        child: AppCard(
                          padding: EdgeInsets.zero,
                          child: _loading
                              ? const AppLoader()
                              : filtered.isEmpty
                                  ? _buildEmpty(theme)
                                  : _buildTable(theme, filtered, allSelected, isMobile: useCards),
                        ),
                      ),
              ),
              // Batch action bar
              if (_hasSelection) _buildBatchBar(theme, isMobile: isMobile),
            ],
          ),
        );
      },
    );
  }

  Widget _statusPopover(ThemeData theme, {bool compact = false}) {
    final colors = AppColors.of(context);
    final options = <(String, String, IconData, Color)>[
      ('active', 'Activos', Icons.check_circle_outline, colors.success),
      ('inactive', 'Retirados', Icons.exit_to_app_outlined, colors.warning),
      ('graduated', 'Graduados', Icons.workspace_premium_outlined, colors.info),
      ('all', 'Todos', Icons.people_outline, theme.colorScheme.onSurfaceVariant),
    ];
    final current = options.firstWhere((o) => o.$1 == _statusFilter);
    int countFor(String key) => key == 'all'
        ? _allStudents.length
        : _allStudents.where((s) => s.status == key).length;

    return PopupMenuButton<String>(
      tooltip: 'Filtrar por estado',
      initialValue: _statusFilter,
      onSelected: (v) => setState(() {
        _statusFilter = v;
        _selectedIds.clear();
      }),
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem<String>(
            value: o.$1,
            child: Row(
              children: [
                AppIcon(o.$3, size: 16, color: o.$4),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(o.$2, style: const TextStyle(fontSize: 13)),
                ),
                Text(
                  '${countFor(o.$1)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_statusFilter == o.$1) ...[
                  const SizedBox(width: 6),
                  AppIcon(Icons.check, size: 16, color: theme.colorScheme.primary),
                ],
              ],
            ),
          ),
      ],
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 12,
          vertical: compact ? 8 : 9,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: AppRadius.inputBorder,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(current.$3, size: compact ? 14 : 16, color: current.$4),
            SizedBox(width: compact ? 5 : 8),
            Flexible(
              child: Text(
                '${current.$2} · ${countFor(current.$1)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: compact ? 11 : null,
                ),
              ),
            ),
            SizedBox(width: compact ? 2 : 4),
            AppIcon(
              Icons.expand_more,
              size: compact ? 16 : 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileFilterBar(ThemeData theme) {
    final btnH = AppControlMetrics.pillHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _statusPopover(theme, compact: true)),
            const SizedBox(width: 4),
            if (!_isStaff) ...[
              SizedBox(
                height: btnH,
                child: FilledButton(
                  onPressed: _create,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(Icons.add, size: 14),
                      SizedBox(width: 3),
                      Text('Nuevo', style: TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Tooltip(
                message: 'Descargar plantilla',
                child: SizedBox(
                  width: 32,
                  height: btnH,
                  child: OutlinedButton(
                    onPressed: _downloadTemplate,
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const AppIcon(Icons.description_outlined, size: 16),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Tooltip(
                message: 'Importar estudiantes',
                child: SizedBox(
                  width: 32,
                  height: btnH,
                  child: OutlinedButton(
                    onPressed: _triggerFileImport,
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const AppIcon(Icons.file_upload_outlined, size: 16),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                onPressed: _showHelpModal,
                icon: const AppIcon(Icons.help_outline, size: 18),
                tooltip: 'Ayuda formato Excel',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
            const SizedBox(width: 2),
            SearchOverlayButton(
              hintText: 'Buscar estudiante...',
              initialQuery: _query,
              size: AppControlMetrics.pillHeight,
              onChanged: _onSearchChanged,
            ),
          ],
        ),
        const SizedBox(height: 8),
        AppControlRow(
          children: _buildFilterDropdowns(theme, true),
        ),
      ],
    );
  }

  List<Widget> _buildFilterDropdowns(ThemeData theme, bool isMobile) {
    return [
      _filterDropdown<String>(
        value: _filterTeacher,
        label: 'Profesor',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _teachers.map((t) => DropdownMenuItem(
          value: t.id.toString(),
          child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        )).toList(),
        onChanged: (v) => setState(() {
          _filterTeacher = v;
          _filterCurso = null;
        }),
      ),
      _filterDropdown<String>(
        value: _filterCurso,
        label: 'Curso',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _cursos
            .map((c) => DropdownMenuItem(
              value: c.id.toString(),
              child: Text(c.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ))
            .toList(),
        onChanged: (v) => setState(() => _filterCurso = v),
      ),
      _filterDropdown<String>(
        value: _filterLevel,
        label: 'Nivel',
        disabled: _filterTeacherLocked,
        expanded: isMobile,
        items: _levels.map((l) => DropdownMenuItem(
          value: l.name,
          child: Text(l.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        )).toList(),
        onChanged: (v) => setState(() => _filterLevel = v),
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
    final T? effectiveValue =
        value != null && items.any((item) => item.value == value)
            ? value
            : null;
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
      decoration: InputDecoration(labelText: label),
      // El botón puede truncar el valor seleccionado, pero el menú se abre
      // con el ancho de la opción más larga para mostrar el texto completo.
      menuWidth: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13))
          .clamp(120.0, MediaQuery.sizeOf(context).width - 24)
          .toDouble(),
    );
    if (expanded) return field;
    final maxWidth = MediaQuery.sizeOf(context).width - 48;
    return SizedBox(
      width: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13)).clamp(0.0, maxWidth).toDouble(),
      child: field,
    );
  }

  Widget _buildEmpty(ThemeData theme) {
    return AppEmptyState(
      icon: Icons.people_outline_rounded,
      title: _query.isNotEmpty
          ? 'No se encontraron estudiantes'
          : 'No hay estudiantes',
      message: _query.isNotEmpty
          ? 'Prueba con otro nombre o ajusta los filtros.'
          : 'Crea el primer estudiante o importa una lista desde Excel.',
      actionLabel: _query.isNotEmpty ? null : 'Nuevo estudiante',
      onAction: _query.isNotEmpty ? null : _create,
      compact: true,
    );
  }

  String calcAge(String? birthDate) {
    if (birthDate == null || birthDate.isEmpty) return '—';
    final birth = DateTime.tryParse(birthDate);
    if (birth == null) return '—';
    final today = DateTime.now();
    var age = today.year - birth.year;
    if (today.month < birth.month || (today.month == birth.month && today.day < birth.day)) age--;
    return '$age';
  }

  Widget _buildTable(ThemeData theme, List<StudentRecord> items, bool allSelected, {bool isMobile = false}) {
    if (isMobile) return _buildStudentCardList(theme, items, allSelected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _studentHeader(theme, allSelected),
        Divider(height: 1, color: theme.dividerColor),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemExtent: 56,
            itemBuilder: (context, i) => _studentRow(theme, items[i]),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Text(
            '${items.length} estudiante${items.length != 1 ? 's' : ''}',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildStudentCardList(ThemeData theme, List<StudentRecord> items, bool allSelected) {
    final cs = theme.colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final s = items[i];
        final teacherName = _teacherMap[s.teacherId] ?? '-';
        final cursoName = s.cursoId != null ? (_cursoMap[s.cursoId] ?? '-') : '-';
        final badge = s.status == 'active'
            ? AppBadge.success('Activo', dense: true)
            : s.status == 'graduated'
                ? AppBadge.info('Graduado', dense: true)
                : AppBadge.warning('Retirado', dense: true);

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: AppCard(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.md,
              AppSpace.md,
              AppSpace.md,
              AppSpace.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 19,
                      backgroundColor: cs.primary.withValues(alpha: 0.12),
                      child: Text(
                        s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (s.email != null && s.email!.isNotEmpty)
                            Text(
                              s.email!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Checkbox(
                      value: _selectedIds.contains(s.id),
                      onChanged: (_) => _toggleSelect(s.id),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    AppBadge.neutral(
                      teacherName,
                      icon: Icons.school_outlined,
                      dense: true,
                    ),
                    if (cursoName != '-')
                      AppBadge.neutral(
                        cursoName,
                        icon: Icons.menu_book_outlined,
                        dense: true,
                      ),
                    AppBadge.neutral(
                      s.level ?? '-',
                      icon: Icons.layers_outlined,
                      dense: true,
                    ),
                    AppBadge.neutral(
                      s.modality ?? '-',
                      icon: Icons.schedule_outlined,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                Row(
                  children: [
                    badge,
                    const SizedBox(width: AppSpace.md),
                    Text(
                      'Edad: ${calcAge(s.birthDate)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (s.enrollmentDate != null) ...[
                      const SizedBox(width: AppSpace.sm),
                      Flexible(
                        child: Text(
                          'Reg: ${formatDate(s.enrollmentDate)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppRowActions(actions: _actionsFor(s), maxInline: 4),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _studentRowLayout({
    required Widget cCheck,
    required Widget cName,
    required Widget cAge,
    required Widget cProf,
    required Widget cCurso,
    required Widget cNivel,
    required Widget cModalidad,
    required Widget cRegistro,
    required Widget cEstado,
    required Widget cAcciones,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(width: 48, child: cCheck),
          Expanded(flex: 3, child: cName),
          SizedBox(width: 48, child: cAge),
          Expanded(flex: 2, child: cProf),
          Expanded(flex: 2, child: cCurso),
          Expanded(flex: 2, child: cNivel),
          Expanded(flex: 2, child: cModalidad),
          SizedBox(width: 96, child: cRegistro),
          SizedBox(width: 90, child: cEstado),
          SizedBox(width: 176, child: cAcciones),
        ],
      ),
    );
  }

  Widget _studentHeader(ThemeData theme, bool allSelected) {
    const style = TextStyle(fontWeight: FontWeight.w600, fontSize: 12);
    return SizedBox(
      height: 48,
      child: _studentRowLayout(
        cCheck: Checkbox(value: allSelected, onChanged: (_) => _toggleSelectAll()),
        cName: const Text('Nombre', style: style),
        cAge: const Text('Edad', style: style),
        cProf: const Text('Profesor', style: style),
        cCurso: const Text('Curso', style: style),
        cNivel: const Text('Nivel', style: style),
        cModalidad: const Text('Modalidad', style: style),
        cRegistro: const Text('Registro', style: style),
        cEstado: const Text('Estado', style: style),
        cAcciones: const Text('Acciones', style: style),
      ),
    );
  }

  Widget _studentRow(ThemeData theme, StudentRecord s) {
    final teacherName = _teacherMap[s.teacherId] ?? '-';
    final cursoName = s.cursoId != null ? (_cursoMap[s.cursoId] ?? '-') : '-';
    final selected = _selectedIds.contains(s.id);
    return Container(
      decoration: BoxDecoration(
        color: selected ? theme.colorScheme.primary.withValues(alpha: 0.06) : null,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: _studentRowLayout(
        cCheck: Checkbox(value: selected, onChanged: (_) => _toggleSelect(s.id)),
        cName: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30, height: 30,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Center(
                child: Text(s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: theme.colorScheme.primary)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                  if (s.email != null && s.email!.isNotEmpty)
                    Text(s.email!, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        cAge: Text(calcAge(s.birthDate), style: const TextStyle(fontSize: 13)),
        cProf: Text(teacherName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cCurso: Text(cursoName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cNivel: Text(s.level ?? '-', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cModalidad: Text(s.modality ?? '-', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        cRegistro: Text(formatDate(s.enrollmentDate).isEmpty ? '-' : formatDate(s.enrollmentDate), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
        cEstado: Align(alignment: Alignment.centerLeft, child: _statusChip(s.status ?? 'active')),
        cAcciones: AppRowActions(actions: _actionsFor(s), maxInline: 4),
      ),
    );
  }

  Widget _statusChip(String status) {
    if (status == 'active') return AppBadge.success('Activo', dense: true);
    if (status == 'graduated') return AppBadge.info('Graduado', dense: true);
    return AppBadge.warning('Retirado', dense: true);
  }

  /// Acciones de una fila según su estado: se gradúa solo en el último nivel,
  /// se retira si está activo y se reactiva si ya no lo está.
  List<AppRowAction> _actionsFor(StudentRecord s) {
    final last = _lastLevelName;
    return [
      AppRowAction(
        icon: Icons.visibility_outlined,
        tooltip: 'Ver detalle',
        onPressed: () => _showDetail(s),
      ),
      AppRowAction(
        icon: Icons.edit_outlined,
        tooltip: 'Editar',
        onPressed: () => _edit(s),
      ),
      if (s.status == 'active' && _isAtLastLevel(s))
        AppRowAction(
          icon: Icons.workspace_premium_outlined,
          tooltip: 'Graduar · $last',
          onPressed: () => _graduateStudents([s]),
        ),
      if (s.status == 'active')
        AppRowAction(
          icon: Icons.exit_to_app_outlined,
          tooltip: 'Retirar',
          onPressed: () => _retireStudents([s]),
        )
      else
        AppRowAction(
          icon: Icons.undo_rounded,
          tooltip: 'Reactivar',
          onPressed: () => _reactivateStudents([s]),
        ),
      // Solo los estudiantes retirados se pueden eliminar desde la lista.
      if (s.status == 'inactive')
        AppRowAction(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Eliminar',
          isDestructive: true,
          onPressed: () => _delete(s),
        ),
    ];
  }

  Widget _buildBatchBar(ThemeData theme, {bool isMobile = false}) {
    final colors = AppColors.of(context);
    final actions = <Widget>[
      OutlinedButton.icon(
        onPressed: _batchGraduate,
        icon: const AppIcon(Icons.workspace_premium_outlined, size: 16),
        label: const Text('Graduar'),
        style: OutlinedButton.styleFrom(foregroundColor: colors.info),
      ),
      OutlinedButton.icon(
        onPressed: _batchRetire,
        icon: const AppIcon(Icons.exit_to_app_outlined, size: 16),
        label: const Text('Retirar'),
        style: OutlinedButton.styleFrom(foregroundColor: colors.warning),
      ),
      OutlinedButton.icon(
        onPressed: _batchReactivate,
        icon: const AppIcon(Icons.undo_rounded, size: 16),
        label: const Text('Reactivar'),
      ),
      if (!_isStaff)
        OutlinedButton.icon(
          onPressed: _batchTeacher,
          icon: const AppIcon(Icons.swap_horiz_rounded, size: 16),
          label: const Text('Cambiar profesor'),
        ),
    ];
    final countLabel = Text(
      '${_selectedIds.length} seleccionado${_selectedIds.length != 1 ? 's' : ''}',
      style: TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.primary),
    );
    final cancel = TextButton(
      onPressed: () => setState(() => _selectedIds.clear()),
      child: const Text('Cancelar'),
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? AppSpace.md : AppSpace.xl,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                countLabel,
                const SizedBox(height: 8),
                AppControlGrid(itemHeight: 44, children: actions),
                const SizedBox(height: 4),
                SizedBox(width: double.infinity, child: cancel),
              ],
            )
          : Wrap(
              spacing: AppSpace.sm, runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: countLabel,
                ),
                const SizedBox(width: AppSpace.sm),
                ...actions,
                cancel,
              ],
            ),
    );
  }
}
