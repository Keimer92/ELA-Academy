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
import '../design/app_badge.dart';
import '../design/app_card.dart';
import '../design/app_dialog.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_page_header.dart';
import '../design/app_row_actions.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';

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
        AppSnack.success(context, 'Profesor "$name" creado');
      }
    } catch (e) {
      if (mounted) {
        final raw = e.toString();
        final message = raw.contains('UNIQUE constraint failed: teacher.email')
            ? 'Ya existe un profesor con ese correo electrónico.'
            : 'No se pudo crear el profesor.';
        AppSnack.error(context, message);
      }
    }
    await _load();
  }

  Future<void> _showCredentialsModal(
      String teacherName, String username, String password, bool generated,
      {bool isReset = false, String role = 'Staff'}) async {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);

    await showAppDialog<void>(
      context,
      title: isReset ? 'Contraseña restablecida' : 'Usuario creado',
      subtitle: isReset
          ? 'Se generó una nueva contraseña para $teacherName'
          : 'Se creó la cuenta $role de $teacherName',
      icon: isReset ? Icons.lock_reset_rounded : Icons.person_add_alt_1_rounded,
      maxWidth: 420,
      barrierDismissible: false,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.md + 2,
            ),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: AppRadius.inputBorder,
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _credentialRow(context, 'USUARIO', username),
                Divider(height: 22, color: cs.outlineVariant),
                _credentialRow(context, 'CONTRASEÑA', password),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(
                  ClipboardData(text: 'Usuario: $username\nContraseña: $password'));
              AppSnack.success(context, 'Datos copiados');
            },
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            label: const Text('Copiar usuario y contraseña'),
          ),
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.all(AppSpace.md),
            decoration: BoxDecoration(
              color: colors.warningSurface,
              borderRadius: AppRadius.inputBorder,
              border: Border.all(color: colors.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: colors.warning),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    'Guarda esta contraseña ahora: no se puede volver a ver '
                    'después de cerrar esta ventana.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.warning,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendido'),
        ),
      ],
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
      AppSnack.warning(context, 'Este profesor no tiene un usuario activo');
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
        AppSnack.success(
          context,
          newLevel != originalLevel && newLevel != null
              ? 'Profesor actualizado. Nivel migrado a todos sus estudiantes.'
              : 'Profesor "${result['name']}" actualizado',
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
          builder: (ctx, setDialogState) => AppDialogFrame(
          title: isEdit ? 'Editar profesor' : 'Nuevo profesor',
          subtitle: isEdit
              ? 'Actualiza los datos del docente'
              : 'Crea el docente y su cuenta de acceso',
          icon: isEdit ? Icons.edit_outlined : Icons.person_add_alt_1_rounded,
          maxWidth: 480,
          content: Form(
            key: formKey,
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
        final hp = isMobile ? AppSpace.lg : AppSpace.xl;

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
                child: _staffMode
                    ? _buildStaffBanner(theme)
                    : AppPageHeader(
                        title: 'Profesores',
                        subtitle: _query.isEmpty
                            ? '${filtered.length} docentes registrados'
                            : '${filtered.length} de ${_teachers.length} docentes',
                        icon: Icons.school_outlined,
                        padding: EdgeInsets.zero,
                        actions: [
                          if (isMobile)
                            SearchOverlayButton(
                              hintText: 'Buscar profesor...',
                              initialQuery: _query,
                              onChanged: (v) => setState(() => _query = v),
                            )
                          else
                            SizedBox(
                              width: 280,
                              child: TextField(
                                controller: _searchCtrl,
                                decoration: InputDecoration(
                                  hintText: 'Buscar profesor...',
                                  prefixIcon: const Icon(Icons.search, size: 19),
                                  suffixIcon: _query.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear, size: 18),
                                          onPressed: () {
                                            _searchCtrl.clear();
                                            setState(() => _query = '');
                                          },
                                        )
                                      : null,
                                ),
                                onChanged: (v) => setState(() => _query = v),
                              ),
                            ),
                          OutlinedButton.icon(
                            onPressed: _showCursos,
                            icon: const Icon(Icons.class_outlined, size: 18),
                            label: const Text('Cursos'),
                          ),
                          FilledButton.icon(
                            onPressed: _create,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Nuevo profesor'),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpace.lg),
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const AppLoader()
                        : filtered.isEmpty
                            ? _buildEmpty()
                            : _buildTeacherCardList(theme, filtered))
                    : Padding(
                        padding: EdgeInsets.fromLTRB(hp, 0, hp, hp),
                        child: AppCard(
                          padding: EdgeInsets.zero,
                          child: _loading
                              ? const AppLoader()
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
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm + 2,
      ),
      decoration: BoxDecoration(
        color: colors.infoSurface,
        borderRadius: AppRadius.inputBorder,
        border: Border.all(color: colors.info.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: colors.info),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              'Solo puedes ver y actualizar tu propia información y avatar. '
              'Para nivel, contraseña o eliminación, contacta a un administrador.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.info),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return AppEmptyState(
      icon: Icons.school_outlined,
      title: _staffMode
          ? 'Tu usuario no está vinculado a un profesor'
          : _query.isNotEmpty
              ? 'No se encontraron profesores'
              : 'No hay profesores registrados',
      message: _staffMode
          ? 'Contacta a un administrador para que vincule tu cuenta.'
          : _query.isNotEmpty
              ? 'Prueba con otro nombre o borra la búsqueda.'
              : 'Crea el primer docente para empezar a organizar los cursos.',
      actionLabel: _staffMode || _query.isNotEmpty ? null : 'Nuevo profesor',
      onAction: _staffMode || _query.isNotEmpty ? null : _create,
      compact: true,
    );
  }

  Widget _buildTeacherCardList(ThemeData theme, List<TeacherWithCount> items) {
    final cs = theme.colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final t = items[i];
        final activeCurso = _activeCursos[t.id];
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(username: t.username ?? t.name, size: 38),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    AppBadge(
                      '${t.studentCount} est.',
                      tone: AppTone.primary,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: 4,
                  children: [
                    if (activeCurso != null)
                      AppBadge.neutral(
                        activeCurso.name,
                        icon: Icons.menu_book_outlined,
                        dense: true,
                      ),
                    if (t.level != null && t.level!.isNotEmpty)
                      AppBadge.neutral(
                        t.level!,
                        icon: Icons.layers_outlined,
                        dense: true,
                      ),
                    if (t.modality != null && t.modality!.isNotEmpty)
                      AppBadge.neutral(
                        t.modality!,
                        icon: Icons.schedule_outlined,
                        dense: true,
                      ),
                  ],
                ),
                if ((t.email ?? '').isNotEmpty || (t.phone ?? '').isNotEmpty) ...[
                  const SizedBox(height: AppSpace.sm),
                  Row(
                    children: [
                      if ((t.email ?? '').isNotEmpty)
                        Flexible(
                          child: Text(
                            t.email!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      if ((t.email ?? '').isNotEmpty && (t.phone ?? '').isNotEmpty)
                        const SizedBox(width: AppSpace.sm),
                      if ((t.phone ?? '').isNotEmpty)
                        Text(t.phone!, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ],
                if ((t.address ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      t.address!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpace.xs),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppRowActions(
                    actions: [
                      if (!_staffMode)
                        AppRowAction(
                          icon: Icons.key_outlined,
                          tooltip: 'Restablecer contraseña',
                          onPressed: () => _resetPassword(t),
                        ),
                      if (!_staffMode)
                        AppRowAction(
                          icon: Icons.menu_book_outlined,
                          tooltip: 'Cursos',
                          onPressed: _showCursos,
                        ),
                      AppRowAction(
                        icon: Icons.edit_outlined,
                        tooltip: _staffMode ? 'Editar mi información' : 'Editar',
                        onPressed: () => _edit(t),
                      ),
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
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.47))),
                    ),
                    DataCell(t.level != null && t.level!.isNotEmpty
                        ? AppBadge(
                            t.level!,
                            tone: AppTone.primary,
                            dense: true,
                          )
                        : Text('-', style: TextStyle(color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)))),
                    DataCell(Text(t.modality ?? '-', style: TextStyle(
                        color: t.modality != null ? null : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)))),
                    DataCell(Center(
                      child: Text('${t.studentCount}', style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: t.studentCount > 0 ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5))),
                    )),
                    DataCell(Text(t.email ?? '-',
                        style: TextStyle(fontSize: 12, color: t.email != null ? null : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)))),
                    DataCell(Text(t.phone ?? '-',
                        style: TextStyle(fontSize: 12, color: t.phone != null ? null : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)))),
                    DataCell(Text(t.address ?? '-',
                        style: TextStyle(fontSize: 12, color: t.address != null ? null : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)))),
                    DataCell(AppRowActions(
                      actions: [
                        if (!_staffMode)
                          AppRowAction(
                            icon: Icons.key_outlined,
                            tooltip: 'Restablecer contraseña',
                            onPressed: () => _resetPassword(t),
                          ),
                        if (!_staffMode)
                          AppRowAction(
                            icon: Icons.menu_book_outlined,
                            tooltip: 'Cursos',
                            onPressed: _showCursos,
                          ),
                        AppRowAction(
                          icon: Icons.edit_outlined,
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
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (_query.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '(filtrados de ${_teachers.length})',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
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
