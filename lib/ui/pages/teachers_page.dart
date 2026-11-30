import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/avatar_store.dart';
import '../components/confirm_dialog.dart';
import '../components/country_phone_field.dart';
import '../components/search_overlay_button.dart';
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

  /// El Staff solo entra a esta página en modo autoservicio: ve su propio
  /// registro y puede editar su información y avatar, nada más.
  AuthUser? get _authUser => ref.read(authStateProvider);
  bool get _staffMode {
    final u = _authUser;
    return u != null && !u.isAdmin;
  }

  bool _isMe(TeacherWithCount t) {
    final u = _authUser;
    if (u == null) return false;
    if (u.teacherId != null) return t.id == u.teacherId;
    return t.name.toLowerCase() == u.username.toLowerCase();
  }

  List<TeacherWithCount> get _filtered {
    var items = _teachers;
    if (_staffMode) items = items.where(_isMe).toList();
    if (_query.isEmpty) return items;
    return items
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
      final activeFutures = teachers.map((t) => getActiveCursoForLevel(t.level, t.modality));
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
    try {
      final created = await createTeacherWithUser(
        name: name,
        email: result['email'],
        phone: result['phone'],
        address: result['address'],
        level: result['level'],
        modality: result['modality'],
        initialPassword: result['password'],
        username: result['username'],
        role: result['role'] ?? 'Staff',
      );
      if (mounted) {
        await _showCredentialsModal(
          name,
          created.username,
          created.password,
          created.passwordGenerated,
          role: result['role'] ?? 'Staff',
        );
      }
      await AvatarStore.set(created.username, result['avatar']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Profesor "$name" creado'),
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
      {bool isReset = false, String role = 'Staff'}) async {
    final cs = Theme.of(context).colorScheme;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          isReset ? Icons.lock_reset : Icons.person_add_alt_1,
          color: cs.primary,
        ),
        title: Text(isReset ? 'Contraseña restablecida' : 'Usuario creado'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isReset
                    ? 'Se generó una nueva contraseña para $teacherName:'
                    : 'Se creó la cuenta $role de $teacherName:',
                style: const TextStyle(fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _credentialRow(ctx, 'USUARIO', username),
                    Divider(height: 22, color: cs.outlineVariant),
                    _credentialRow(ctx, 'CONTRASEÑA', password),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(
                      ClipboardData(text: 'Usuario: $username\nContraseña: $password'));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Datos copiados'),
                        behavior: SnackBarBehavior.floating),
                  );
                },
                icon: const Icon(Icons.copy_all_outlined, size: 16),
                label: const Text('Copiar usuario y contraseña'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 18, color: Colors.amber.shade700),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Guarda esta contraseña ahora: no se puede volver a ver '
                        'después de cerrar esta ventana.',
                        style: TextStyle(fontSize: 12, color: cs.onSurface.withAlpha(220)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  Widget _credentialRow(BuildContext ctx, String label, String value) {
    final cs = Theme.of(ctx).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant)),
        const SizedBox(height: 3),
        SelectableText(
          value,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ],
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
    final result = await _showFormDialog(t, restricted: _staffMode);
    if (result != null) {
      final updatedUsername = await updateTeacher(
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
      // El avatar se guarda por nombre de usuario, y renombrar al profesor
      // regenera el username: hay que mover la imagen a la clave nueva.
      final oldAvatarKey = (t.username ?? t.name).trim();
      final newAvatarKey = (updatedUsername ?? t.username ?? result['name'] ?? t.name).trim();
      await AvatarStore.set(newAvatarKey, result['avatar']);
      if (oldAvatarKey.isNotEmpty &&
          newAvatarKey.isNotEmpty &&
          oldAvatarKey.toLowerCase() != newAvatarKey.toLowerCase()) {
        await AvatarStore.set(oldAvatarKey, null);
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

  /// [restricted] es el modo autoservicio del Staff: solo avatar, correo,
  /// teléfono y dirección. El nombre queda de solo lectura porque al cambiarlo
  /// se regenera el usuario y el profesor perdería su acceso.
  Future<Map<String, String?>?> _showFormDialog(TeacherWithCount? initial,
      {bool restricted = false}) async {
    final nameCtrl = TextEditingController(text: initial?.name ?? '');
    final emailCtrl = TextEditingController(text: initial?.email ?? '');
    final phoneCtrl = TextEditingController(text: phoneLocalPart(initial?.phone));
    final addressCtrl = TextEditingController(text: initial?.address ?? '');
    final passwordCtrl = TextEditingController();
    final usernameCtrl = TextEditingController(text: initial?.name ?? '');
    bool usernameAuto = true;
    String? selectedLevel = initial?.level;
    String? selectedModality = initial?.modality;
    Country selectedCountry = countryFromPhone(initial?.phone);
    String? selectedAvatar = AvatarStore.of(initial?.username ?? initial?.name);
    String selectedRole = 'Staff';
    bool obscurePassword = true;
    String? avatarError;
    final formKey = GlobalKey<FormState>();
    final levels = _levels;
    final modalities = _modalities;
    final isEdit = initial != null;

    final result = await showDialog<Map<String, String?>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ControllerDisposer(
        controllers: [
          nameCtrl,
          emailCtrl,
          phoneCtrl,
          addressCtrl,
          passwordCtrl,
          usernameCtrl,
        ],
        child: StatefulBuilder(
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
                          backgroundColor: avatarError == null
                              ? Theme.of(ctx).colorScheme.primaryContainer
                              : Theme.of(ctx).colorScheme.errorContainer,
                          child: Icon(Icons.person_outline,
                              size: 26,
                              color: avatarError == null
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Theme.of(ctx).colorScheme.error),
                        )
                      else
                        ClipOval(
                          child: Image.asset(selectedAvatar!, width: 52, height: 52, fit: BoxFit.cover),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showAvatarPicker(ctx,
                                current: selectedAvatar, allowClear: false);
                            if (picked == null) return;
                            setDialogState(() {
                              selectedAvatar = picked.isEmpty ? null : picked;
                              if (selectedAvatar != null) avatarError = null;
                            });
                          },
                          icon: const Icon(Icons.face_retouching_natural, size: 18),
                          label: Text(selectedAvatar == null ? 'Elegir avatar' : 'Cambiar avatar',
                              style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                  if (avatarError != null) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        avatarError!,
                        style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: nameCtrl,
                    autofocus: !restricted,
                    readOnly: restricted,
                    decoration: InputDecoration(
                      labelText: 'Nombre completo',
                      hintText: 'Ej: Juan Pérez',
                      prefixIcon: const Icon(Icons.person_outline, size: 20),
                      helperText: restricted
                          ? 'Un administrador debe cambiarlo: al renombrar se regenera el usuario'
                          : null,
                      helperMaxLines: 2,
                    ),
                    validator: (v) => v == null || v.trim().isEmpty ? 'Requerido' : null,
                    onChanged: (v) {
                      if (usernameAuto) usernameCtrl.text = v;
                    },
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
                  CountryPhoneField(
                    controller: phoneCtrl,
                    country: selectedCountry,
                    hint: '8888 8888',
                    onCountryChanged: (c) => setDialogState(() => selectedCountry = c),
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
                  if (!restricted) ...[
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
                  ],
                  if (!isEdit) ...[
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
                      'Se creará un usuario con acceso al sistema. La contraseña inicial es obligatoria: compártela con el profesor al terminar.',
                      style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: usernameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Usuario',
                        helperText: 'Es el nombre con el que el profesor inicia sesión',
                        prefixIcon: Icon(Icons.badge_outlined, size: 20),
                      ),
                      onChanged: (_) => setDialogState(() => usernameAuto = false),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return 'Requerido';
                        return value.length < 3 ? 'Mínimo 3 caracteres' : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'Tipo de cuenta',
                        prefixIcon: Icon(Icons.admin_panel_settings_outlined, size: 20),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                        DropdownMenuItem(value: 'Administrador', child: Text('Administrador')),
                      ],
                      onChanged: (v) => setDialogState(() => selectedRole = v ?? 'Staff'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: passwordCtrl,
                      obscureText: obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Contraseña inicial',
                        helperText: 'Mínimo 6 caracteres',
                        prefixIcon: const Icon(Icons.key_outlined, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined, size: 18),
                          tooltip: obscurePassword ? 'Mostrar' : 'Ocultar',
                          onPressed: () =>
                              setDialogState(() => obscurePassword = !obscurePassword),
                        ),
                      ),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return 'Requerido';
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
                final valid = formKey.currentState!.validate();
                setDialogState(() => avatarError =
                    (selectedAvatar == null || selectedAvatar!.isEmpty) ? 'Selecciona un avatar' : null);
                if (!valid || avatarError != null) return;
                Navigator.of(ctx).pop({
                    'name': nameCtrl.text.trim(),
                    'email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                    'phone': composePhone(selectedCountry, phoneCtrl.text).isEmpty
                        ? null
                        : composePhone(selectedCountry, phoneCtrl.text),
                    'address': addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
                    'level': selectedLevel,
                    'modality': selectedModality,
                    'avatar': selectedAvatar,
                    if (!isEdit) 'role': selectedRole,
                    if (!isEdit) 'username': usernameCtrl.text.trim(),
                    if (!isEdit) 'password': passwordCtrl.text.trim(),
                  });
              },
              child: const Text('Guardar'),
            ),
          ],
          ),
        ),
      ),
    );
    return result;
  }

  void _showCursos() => context.go('/levels');





  @override
  Widget build(BuildContext context) {
    ref.watch(authStateProvider);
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
                child: _staffMode
                    ? _buildStaffBanner(theme)
                    : isMobile
                    ? Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _create,
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Nuevo Profesor'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            onPressed: _showCursos,
                            icon: const Icon(Icons.class_outlined, size: 20),
                            tooltip: 'Cursos',
                          ),
                          const SizedBox(width: 4),
                          SearchOverlayButton(
                            hintText: 'Buscar profesor...',
                            initialQuery: _query,
                            onChanged: (v) => setState(() => _query = v),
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
                          OutlinedButton.icon(
                            onPressed: _showCursos,
                            icon: const Icon(Icons.class_outlined, size: 18),
                            label: const Text('Cursos'),
                          ),
                          const SizedBox(width: 8),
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

  Widget _buildStaffBanner(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Solo puedes ver y actualizar tu propia información y avatar. '
              'Para nivel, contraseña o eliminación, contacta a un administrador.',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(190)),
            ),
          ),
        ],
      ),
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
          Text(
              _staffMode
                  ? 'Tu usuario no está vinculado a un profesor.\nContacta a un administrador.'
                  : _query.isNotEmpty
                      ? 'No se encontraron profesores'
                      : 'No hay profesores registrados',
              textAlign: TextAlign.center,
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
                    if (!_staffMode) ...[
                      IconButton(
                        icon: const Icon(Icons.key_outlined, size: 18),
                        tooltip: 'Restablecer contraseña',
                        onPressed: () => _resetPassword(t),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        tooltip: 'Cursos',
                        onPressed: () => _showCursos(),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Editar',
                      onPressed: () => _edit(t),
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
                        UserAvatar(username: t.username ?? t.name, size: 32),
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
                        if (!_staffMode) ...[
                          IconButton(
                            icon: const Icon(Icons.key_outlined, size: 18),
                            tooltip: 'Restablecer contraseña',
                            onPressed: () => _resetPassword(t),
                          ),
                          IconButton(
                            icon: const Icon(Icons.menu_book_outlined, size: 18),
                            tooltip: 'Cursos',
                            onPressed: () => _showCursos(),
                          ),
                        ],
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          tooltip: _staffMode ? 'Editar mi información' : 'Editar',
                          onPressed: () => _edit(t),
                        ),
                      ],
                    )),
                  ],
                );
              }).toList(),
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

class _ControllerDisposer extends StatefulWidget {
  const _ControllerDisposer({required this.controllers, required this.child});

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_ControllerDisposer> createState() => _ControllerDisposerState();
}

class _ControllerDisposerState extends State<_ControllerDisposer> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
