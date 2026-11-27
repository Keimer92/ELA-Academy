import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/avatar_store.dart';
import '../components/confirm_dialog.dart';
import '../components/user_avatar.dart';

class TeachersPage extends ConsumerStatefulWidget {
  const TeachersPage({super.key});

  @override
  ConsumerState<TeachersPage> createState() => _TeachersPageState();
}

class _TeachersPageState extends ConsumerState<TeachersPage> {
  List<TeacherWithCount> _teachers = [];
  List<LevelRecord> _levels = [];
  List<ModalityRecord> _modalities = [];
  Map<int, CursoRecord?> _activeCursos = {};
  bool _loading = true;
  String _query = '';
  final _searchCtrl = TextEditingController();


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

  List<TeacherWithCount> get _filtered {
    if (_query.isEmpty) return _teachers;
    return _teachers
        .where((t) => t.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        getTeachers(),
        getLevels(),
        getModalities(),
      ]);
      final teachers = results[0] as List<TeacherWithCount>;
      final activeFutures = teachers.map((t) => getActiveCurso(t.id));
      final activeResults = await Future.wait(activeFutures);
      final activeMap = <int, CursoRecord?>{};
      for (var i = 0; i < teachers.length; i++) {
        activeMap[teachers[i].id] = activeResults[i];
      }
      if (mounted) {
        setState(() {
          _teachers = teachers;
          _levels = results[1] as List<LevelRecord>;
          _modalities = results[2] as List<ModalityRecord>;
          _activeCursos = activeMap;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    if (!mounted) return;
    final result = await _showFormDialog(null);
    if (result == null) return;
    final name = result['name']!;
    final cursoName = (result['cursoName'] ?? '').trim();
    try {
      final created = await createTeacherWithUser(
        name: name,
        email: result['email'],
        phone: result['phone'],
        address: result['address'],
        level: result['level'],
        modality: result['modality'],
        cursoName: result['cursoName'],
        startYear: int.tryParse(result['cursoStart'] ?? ''),
        endYear: int.tryParse(result['cursoEnd'] ?? ''),
        initialPassword: result['password'],
      );
      if (mounted) {
        await _showCredentialsModal(
          name,
          created.username,
          created.password,
          created.passwordGenerated,
        );
      }
      await AvatarStore.set(created.username, result['avatar']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(cursoName.isEmpty
                ? 'Profesor "$name" creado'
                : 'Profesor "$name" creado con el curso "$cursoName"'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final raw = e.toString();
        final message = raw.contains('UNIQUE constraint failed: teacher.email')
            ? 'Ya existe un profesor con ese correo electrónico.'
            : 'No se pudo crear el profesor.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
    await _load();
  }

  Future<void> _showCredentialsModal(
      String teacherName, String username, String password, bool generated,
      {bool isReset = false}) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(isReset ? 'Contraseña restablecida' : 'Usuario creado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isReset
                ? 'Se generó una nueva contraseña para $teacherName:'
                : generated
                    ? 'Se ha creado un usuario Staff para $teacherName.\nSe generó esta contraseña segura:'
                    : 'Se ha creado un usuario Staff para $teacherName.\nEstos son sus datos de acceso:'),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Usuario', style: TextStyle(fontSize: 11, color: Colors.black54)),
                  SelectableText(username,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  const Text('Contraseña', style: TextStyle(fontSize: 11, color: Colors.black54)),
                  SelectableText(password,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: 'Usuario: $username\nContraseña: $password'));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Datos copiados'), behavior: SnackBarBehavior.floating),
                  );
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copiar'),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange.shade700),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Guarda esta contraseña y compártela con el profesor. '
                      'No podrás verla de nuevo después de cerrar esta ventana.',
                      style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _resetPassword(TeacherWithCount t) async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Restablecer contraseña',
      message: '¿Generar una nueva contraseña para ${t.name}?\n\n'
          'La contraseña actual dejará de funcionar.',
    );
    if (ok != true) return;
    final result = await resetTeacherPassword(t.id);
    if (!mounted) return;
    if (result == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Este profesor no tiene un usuario activo'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    await _showCredentialsModal(
      t.name,
      result.username,
      result.password,
      result.passwordGenerated,
      isReset: true,
    );
  }

  Future<void> _edit(TeacherWithCount t) async {
    final originalLevel = t.level;
    final result = await _showFormDialog(t);
    if (result != null) {
      await updateTeacher(
        t.id,
        name: result['name']!,
        email: result['email'],
        phone: result['phone'],
        address: result['address'],
        level: result['level'],
        modality: result['modality'],
      );
      final newLevel = result['level'];
      if (newLevel != originalLevel && newLevel != null) {
        await updateStudentsLevelByTeacher(t.id, newLevel);
      }
      if (t.username != null) {
        await AvatarStore.set(t.username!, result['avatar']);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: newLevel != originalLevel && newLevel != null
                ? Text('Profesor actualizado. Nivel migrado a todos sus estudiantes.')
                : Text('Profesor "${result['name']}" actualizado'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _load();
    }
  }

  Future<Map<String, String?>?> _showFormDialog(TeacherWithCount? initial) async {
    final nameCtrl = TextEditingController(text: initial?.name ?? '');
    final emailCtrl = TextEditingController(text: initial?.email ?? '');
    final phoneCtrl = TextEditingController(text: initial?.phone ?? '');
    final addressCtrl = TextEditingController(text: initial?.address ?? '');
    final cursoNameCtrl = TextEditingController();
    final cursoStartCtrl = TextEditingController();
    final cursoEndCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String? selectedLevel = initial?.level;
    String? selectedModality = initial?.modality;
    String? selectedAvatar = AvatarStore.of(initial?.username);
    final formKey = GlobalKey<FormState>();
    final levels = _levels;
    final modalities = _modalities;
    final isEdit = initial != null;

    final year = DateTime.now().year;
    cursoStartCtrl.text = year.toString();
    cursoEndCtrl.text = (year + 2).toString();
    var cursoAuto = true;
    var lastAuto = '';
    void syncAutoName() {
      final s = int.tryParse(cursoStartCtrl.text.trim());
      final e = int.tryParse(cursoEndCtrl.text.trim());
      if (s == null || e == null) return;
      final auto = 'Curso $s - $e';
      lastAuto = auto;
      if (cursoAuto) {
        cursoNameCtrl.text = auto;
        cursoNameCtrl.selection = TextSelection.collapsed(offset: auto.length);
      }
    }

    cursoNameCtrl.addListener(() {
      if (cursoNameCtrl.text != lastAuto) cursoAuto = false;
    });
    syncAutoName();

    final result = await showDialog<Map<String, String?>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Editar Profesor' : 'Nuevo Profesor'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (selectedAvatar == null)
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                          child: Icon(Icons.person_outline,
                              size: 26, color: Theme.of(ctx).colorScheme.primary),
                        )
                      else
                        ClipOval(
                          child: Image.asset(selectedAvatar!, width: 52, height: 52, fit: BoxFit.cover),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showAvatarPicker(ctx, current: selectedAvatar);
                            if (picked == null) return;
                            setDialogState(() => selectedAvatar = picked.isEmpty ? null : picked);
                          },
                          icon: const Icon(Icons.face_retouching_natural, size: 18),
                          label: Text(selectedAvatar == null ? 'Elegir avatar' : 'Cambiar avatar',
                              style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Nombre completo',
                      hintText: 'Ej: Juan Pérez',
                      prefixIcon: Icon(Icons.person_outline, size: 20),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty ? 'Requerido' : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      hintText: 'ejemplo@correo.com',
                      prefixIcon: Icon(Icons.email_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono',
                      hintText: '+123456789',
                      prefixIcon: Icon(Icons.phone_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dirección',
                      prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: levels.any((l) => l.name == selectedLevel) ? selectedLevel : null,
                    decoration: const InputDecoration(
                      labelText: 'Nivel asignado',
                      prefixIcon: Icon(Icons.layers_outlined, size: 20),
                    ),
                    items: levels.map((l) => DropdownMenuItem(
                      value: l.name,
                      child: Text(l.name),
                    )).toList(),
                    onChanged: (v) => setDialogState(() => selectedLevel = v),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: modalities.any((m) => m.name == selectedModality) ? selectedModality : null,
                    decoration: const InputDecoration(
                      labelText: 'Modalidad',
                      prefixIcon: Icon(Icons.schedule_outlined, size: 20),
                    ),
                    items: modalities.map((m) => DropdownMenuItem(
                      value: m.name,
                      child: Text(m.name),
                    )).toList(),
                    onChanged: (v) => setDialogState(() => selectedModality = v),
                  ),
                  if (!isEdit) ...[
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.menu_book_outlined, size: 18,
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        const Text('Curso inicial (opcional)',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Si lo indicas, se creará como curso activo para que puedas matricular estudiantes de inmediato.',
                      style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: cursoNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del curso',
                        prefixIcon: Icon(Icons.book_outlined, size: 20),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: cursoStartCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Año de inicio',
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (_) => syncAutoName(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: cursoEndCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Año de fin',
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (_) => syncAutoName(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.lock_outline, size: 18,
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        const Text('Acceso del profesor',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Se creará un usuario Staff. Si dejas la contraseña vacía, se generará una segura.',
                      style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: passwordCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Contraseña inicial (opcional)',
                        prefixIcon: Icon(Icons.key_outlined, size: 20),
                      ),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return null;
                        return value.length < 6 ? 'Mínimo 6 caracteres' : null;
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop({
                    'name': nameCtrl.text.trim(),
                    'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                    'phone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
                    'address': addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
                    'level': selectedLevel,
                    'modality': selectedModality,
                    'avatar': selectedAvatar,
                    if (!isEdit) 'cursoName': cursoNameCtrl.text.trim(),
                    if (!isEdit) 'cursoStart': cursoStartCtrl.text.trim(),
                    if (!isEdit) 'cursoEnd': cursoEndCtrl.text.trim(),
                    if (!isEdit)
                      'password': passwordCtrl.text.trim().isEmpty
                          ? null
                          : passwordCtrl.text.trim(),
                  });
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    addressCtrl.dispose();
    cursoNameCtrl.dispose();
    cursoStartCtrl.dispose();
    cursoEndCtrl.dispose();
    passwordCtrl.dispose();
    return result;
  }

  Future<void> _delete(TeacherWithCount t) async {
    if (t.studentCount > 0) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No se puede eliminar'),
          content: Text(
            'El profesor ${t.name} tiene ${t.studentCount} estudiante${t.studentCount != 1 ? 's' : ''} '
            'asignado${t.studentCount != 1 ? 's' : ''}.\n\n'
            'Elimina o reasigna los estudiantes primero.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
      return;
    }
    final ok = await ConfirmDialog.show(
      context,
      title: 'Eliminar profesor',
      message: '¿Eliminar al profesor ${t.name}?',
    );
    if (ok == true) {
      await deleteTeacher(t.id);
      await deleteAppUserByTeacherId(t.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profesor eliminado'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _load();
    }
  }

  Future<void> _showCursos(TeacherWithCount t) async {
    await showDialog(
      context: context,
      builder: (_) => _CursosDialog(
        teacherId: t.id,
        teacherName: t.name,
      ),
    );
    await _load();
  }





  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final hp = isMobile ? 12.0 : 24.0;

        return Scaffold(
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hp, isMobile ? 8 : 24, hp, 0),
                child: isMobile
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _searchCtrl,
                            decoration: InputDecoration(
                              hintText: 'Buscar profesor...',
                              prefixIcon: const Icon(Icons.search, size: 20),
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
                              contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _query = v),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _create,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Nuevo Profesor'),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: 320,
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Buscar profesor...',
                                prefixIcon: const Icon(Icons.search, size: 20),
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
                                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                                isDense: true,
                              ),
                              onChanged: (v) => setState(() => _query = v),
                            ),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _create,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Nuevo Profesor'),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const Center(child: CircularProgressIndicator())
                        : filtered.isEmpty
                            ? _buildEmpty()
                            : _buildTeacherCardList(theme, filtered))
                    : Padding(
                        padding: EdgeInsets.symmetric(horizontal: hp),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : filtered.isEmpty
                                  ? _buildEmpty()
                                  : _buildTable(theme, filtered),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmpty() {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.school_outlined, size: 30, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 16),
          Text(_query.isNotEmpty ? 'No se encontraron profesores' : 'No hay profesores registrados',
              style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(150))),
        ],
      ),
    );
  }

  Widget _buildTeacherCardList(ThemeData theme, List<TeacherWithCount> items) {
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final t = items[i];
        final activeCurso = _activeCursos[t.id];
        return Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(username: t.username ?? t.name, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text('${t.studentCount} est.',
                          style: TextStyle(color: theme.colorScheme.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  if (activeCurso != null)
                    _infoChip(theme, Icons.book, activeCurso.name),
                  if (t.level != null && t.level!.isNotEmpty)
                    _infoChip(theme, Icons.layers, t.level!),
                  if (t.modality != null && t.modality!.isNotEmpty)
                    _infoChip(theme, Icons.category, t.modality!),
                ]),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (t.email != null && t.email!.isNotEmpty)
                      Flexible(child: Text(t.email!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                    if (t.email != null && t.email!.isNotEmpty && t.phone != null && t.phone!.isNotEmpty)
                      const SizedBox(width: 8),
                    if (t.phone != null && t.phone!.isNotEmpty)
                      Text(t.phone!, style: const TextStyle(fontSize: 12)),
                  ],
                ),
                if (t.address != null && t.address!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(t.address!, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150))),
                  ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.key_outlined, size: 18),
                      tooltip: 'Restablecer contraseña',
                      onPressed: () => _resetPassword(t),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      tooltip: 'Cursos',
                      onPressed: () => _showCursos(t),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Editar',
                      onPressed: () => _edit(t),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: 'Eliminar',
                      onPressed: () => _delete(t),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _infoChip(ThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildTable(ThemeData theme, List<TeacherWithCount> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 16,
              headingRowHeight: 48,
              dataRowMinHeight: 56,
              dataRowMaxHeight: 56,
              columns: const [
                DataColumn(label: Text('Nombre', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Curso activo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Nivel', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Modalidad', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Center(child: Text('Est.', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)))),
                DataColumn(label: Text('Correo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Teléfono', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Dirección', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Center(child: Text('Acciones', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)))),
              ],
                  rows: items.map((t) {
                final activeCurso = _activeCursos[t.id];

                return DataRow(
                  cells: [
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 32, height: 32,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: Text(t.name.isNotEmpty ? t.name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: theme.colorScheme.primary,
                                )),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      ],
                    )),
                    DataCell(
                      activeCurso != null
                          ? Text(activeCurso.name, style: const TextStyle(fontSize: 13))
                          : Text('Sin curso activo',
                              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic,
                                  color: theme.colorScheme.onSurface.withAlpha(120))),
                    ),
                    DataCell(t.level != null && t.level!.isNotEmpty
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(t.level!, style: TextStyle(
                                color: theme.colorScheme.primary, fontSize: 12, fontWeight: FontWeight.w500)),
                          )
                        : Text('-', style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(80)))),
                    DataCell(Text(t.modality ?? '-', style: TextStyle(
                        color: t.modality != null ? null : theme.colorScheme.onSurface.withAlpha(80)))),
                    DataCell(Center(
                      child: Text('${t.studentCount}', style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: t.studentCount > 0 ? theme.colorScheme.primary : theme.colorScheme.onSurface.withAlpha(80))),
                    )),
                    DataCell(Text(t.email ?? '-',
                        style: TextStyle(fontSize: 12, color: t.email != null ? null : theme.colorScheme.onSurface.withAlpha(80)))),
                    DataCell(Text(t.phone ?? '-',
                        style: TextStyle(fontSize: 12, color: t.phone != null ? null : theme.colorScheme.onSurface.withAlpha(80)))),
                    DataCell(Text(t.address ?? '-',
                        style: TextStyle(fontSize: 12, color: t.address != null ? null : theme.colorScheme.onSurface.withAlpha(80)))),
                    DataCell(Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.key_outlined, size: 18),
                          tooltip: 'Restablecer contraseña',
                          onPressed: () => _resetPassword(t),
                        ),
                        IconButton(
                          icon: const Icon(Icons.menu_book_outlined, size: 18),
                          tooltip: 'Cursos',
                          onPressed: () => _showCursos(t),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          tooltip: 'Editar',
                          onPressed: () => _edit(t),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: 'Eliminar',
                          onPressed: () => _delete(t),
                        ),
                      ],
                    )),
                  ],
                );
              }).toList(),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Text(
                '${items.length} profesor${items.length != 1 ? 'es' : ''}',
                style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(150), fontSize: 13),
              ),
              if (_query.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '(filtrados de ${_teachers.length})',
                  style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(100), fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

}

// ── Cursos Dialog ──

class _CursosDialog extends StatefulWidget {
  final int teacherId;
  final String teacherName;
  const _CursosDialog({required this.teacherId, required this.teacherName});

  @override
  State<_CursosDialog> createState() => _CursosDialogState();
}

class _CursosDialogState extends State<_CursosDialog> {
  List<CursoRecord> _cursos = [];
  List<LevelRecord> _levels = [];
  List<ModalityRecord> _modalities = [];
  List<StudentRecord> _students = [];
  bool _loading = true;

  // Inline form state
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
    _nameCtrl.addListener(() {
      if (_nameCtrl.text != _lastAutoName) _nameAuto = false;
    });
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      getTeacherCursos(widget.teacherId),
      getLevels(),
      getModalities(),
      getAllStudents(),
    ]);
    if (mounted) {
      setState(() {
        _cursos = results[0] as List<CursoRecord>;
        _levels = results[1] as List<LevelRecord>;
        _modalities = results[2] as List<ModalityRecord>;
        _students = (results[3] as List<StudentRecord>)
            .where((s) => s.teacherId == widget.teacherId && s.status != 'inactive')
            .toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _loading = false;
      });
      _startNewCurso();
    }
  }

  List<StudentRecord> get _unassigned =>
      _students.where((s) => s.cursoId == null).toList();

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
      _formLevel = _cursos.isNotEmpty && _cursos.first.level != null
          ? _cursos.first.level
          : null;
      _formModality = _cursos.isNotEmpty && _cursos.first.modality != null
          ? _cursos.first.modality
          : null;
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
    final name = _nameCtrl.text.trim();
    if (_editingCurso != null) {
      await updateCurso(_editingCurso!.id,
        name: name,
        level: _formLevel, modality: _formModality,
        startYear: _formStartYear, endYear: _formEndYear,
      );
    } else {
      final newId = await createCurso(
        teacherId: widget.teacherId,
        name: name,
        level: _formLevel, modality: _formModality,
        startYear: _formStartYear, endYear: _formEndYear,
      );
      await setCursoActive(newId, widget.teacherId);
      for (final id in _newEnroll) {
        await setStudentCurso(id, newId);
      }
    }
    _editingCurso = null;
    _nameCtrl.clear();
    _formLevel = null;
    _formModality = null;
    _formStartYear = null;
    _formEndYear = null;
    _newEnroll.clear();
    await _load();
  }

  Future<void> _activateCurso(int cursoId) async {
    await setCursoActive(cursoId, widget.teacherId);
    await _load();
  }

  Future<void> _closeCurso(CursoRecord c) async {
    final ok = await ConfirmDialog.show(context,
      title: 'Cerrar curso',
      message: '¿Cerrar el curso "${c.name}"?\nLos estudiantes seguirán asignados a él; podrás moverlos a otro curso con el botón Matricular.',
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
    final selected = await _showEnrollPicker(
      title: 'Estudiantes · ${c.name}',
      students: _students,
      initial: {for (final s in _students) if (s.cursoId == c.id) s.id},
      showCurrentCourse: true,
    );
    if (selected == null) return;
    for (final s in _students) {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = _editingCurso != null;

    return AlertDialog(
      title: Text('Cursos - ${widget.teacherName}'),
      content: SizedBox(
        width: 480,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Inline Form ──
                  if (!_loading) ...[
                    Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _nameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Nombre del curso',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(),
                                  ),
                                  validator: (v) => v == null || v.trim().isEmpty ? 'Requerido' : null,
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _saveCurso,
                                child: Text(isEditing ? 'Actualizar' : 'Crear Curso'),
                              ),
                              if (isEditing) ...[
                                const SizedBox(width: 4),
                                TextButton(
                                  onPressed: _startNewCurso,
                                  child: const Text('Cancelar'),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _levels.any((l) => l.name == _formLevel) ? _formLevel : null,
                                  decoration: const InputDecoration(
                                    labelText: 'Nivel',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _levels.map((l) => DropdownMenuItem(value: l.name, child: Text(l.name))).toList(),
                                  onChanged: (v) => setState(() => _formLevel = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _modalities.any((m) => m.name == _formModality) ? _formModality : null,
                                  decoration: const InputDecoration(
                                    labelText: 'Modalidad',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _modalities.map((m) => DropdownMenuItem(value: m.name, child: Text(m.name))).toList(),
                                  onChanged: (v) => setState(() => _formModality = v),
                                ),
                              ),
                          const SizedBox(width: 4),
                          SizedBox(
                            width: 72,
                            child: TextFormField(
                                  controller: _startCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Inicio',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                    border: OutlineInputBorder(),
                                  ),
                                  keyboardType: TextInputType.number,
                                  onChanged: (v) => setState(() {
                                    _formStartYear = int.tryParse(v);
                                    _syncAutoName();
                                  }),
                                ),
                              ),
                          const SizedBox(width: 4),
                          SizedBox(
                            width: 72,
                            child: TextFormField(
                                  controller: _endCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Fin',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                    border: OutlineInputBorder(),
                                  ),
                                  keyboardType: TextInputType.number,
                                  onChanged: (v) => setState(() {
                                    _formEndYear = int.tryParse(v);
                                    _syncAutoName();
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!isEditing && _students.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.groups_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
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
                    ],
                    const Divider(height: 24),
                    // ── Cursos List Header ──
                    Row(
                      children: [
                        Text('Cursos',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: theme.colorScheme.onSurface)),
                        if (_unassigned.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${_unassigned.length} sin curso',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.orange.shade800),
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
                    const SizedBox(height: 8),
                    Flexible(
                      child: _cursos.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('Sin cursos registrados')),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: _cursos.length,
                              itemBuilder: (_, i) {
                                final c = _cursos[i];
                                final isActive = c.status == 'active';
                                final enrolled = _students.where((s) => s.cursoId == c.id).length;
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: isActive
                                        ? const BorderSide(color: Color(0xFF22c55e), width: 2)
                                        : BorderSide.none,
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    title: Row(
                                      children: [
                                        Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isActive ? Colors.green.shade50 : Colors.grey.shade100,
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(isActive ? '✅' : '🔒', style: const TextStyle(fontSize: 10)),
                                              const SizedBox(width: 4),
                                              Text(isActive ? 'Activo' : 'Cerrado',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color: isActive ? Colors.green.shade700 : Colors.grey.shade600,
                                                  )),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      '${c.level ?? '—'} ${c.modality ?? '—'}  |  ${c.startYear ?? '?'} - ${c.endYear ?? '?'}  |  $enrolled estudiante(s)',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isActive)
                                          IconButton(
                                            icon: Icon(Icons.lock_outline, size: 16, color: Colors.orange.shade600),
                                            tooltip: 'Cerrar curso',
                                            onPressed: () => _closeCurso(c),
                                          )
                                        else
                                          IconButton(
                                            icon: Icon(Icons.check_circle_outline, size: 16, color: Colors.green.shade600),
                                            tooltip: 'Activar',
                                            onPressed: () => _activateCurso(c.id),
                                          ),
                                        IconButton(
                                          icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                                          tooltip: 'Matricular estudiantes',
                                          onPressed: () => _manageCursoStudents(c),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.edit_outlined, size: 16),
                                          tooltip: 'Editar',
                                          onPressed: () => _startEditCurso(c),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline, size: 16),
                                          tooltip: 'Eliminar',
                                          onPressed: () => _deleteCurso(c),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
