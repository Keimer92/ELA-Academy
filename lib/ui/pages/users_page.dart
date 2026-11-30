import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/avatar_store.dart';
import '../components/confirm_dialog.dart';
import '../components/user_avatar.dart';

const _allPermissionPages = [
  'students', 'teachers', 'levels', 'payments',
  'attendance', 'grades', 'users', 'settings',
];

const _alwaysEnabledPages = ['attendance', 'grades', 'students', 'teachers', 'info'];

final _pageLabels = <String, String>{
  'students': 'Estudiantes',
  'teachers': 'Profesores',
  'levels': 'Niveles y Cursos',
  'payments': 'Pagos',
  'attendance': 'Asistencia',
  'grades': 'Notas',
  'users': 'Usuarios',
  'settings': 'Configuración',
};

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key});

  @override
  ConsumerState<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends ConsumerState<UsersPage> {
  List<AppUserRow> _users = [];
  final Map<int, List<String>> _userPerms = {};
  bool _loading = true;
  List<String> _staffPerms = [];

  List<String> _decodePerms(String? json) {
    if (json == null) return const [];
    try {
      return List<String>.from(jsonDecode(json) as List);
    } catch (_) {
      return const [];
    }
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
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        listAppUsers(),
        getStaffPermissions(),
      ]);
      if (mounted) {
        setState(() {
          _users = results[0] as List<AppUserRow>;
          _staffPerms = results[1] as List<String>;
          _userPerms
            ..clear()
            ..addEntries(_users.map((u) => MapEntry(u.id, _decodePerms(u.permissions))));
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  AuthUser? get _currentUser => ref.read(authStateProvider);

  // ── Staff Permissions ──

  void _openStaffPerms() {
    var editStaffPerms = _staffPerms.contains('students')
        ? [..._staffPerms]
        : ['students', ..._staffPerms];
    var submitting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: const Text('Permisos globales Staff'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Selecciona las páginas a las que los usuarios Staff tendrán acceso por defecto.',
                    style: TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                Text(
                  'Profesores siempre está disponible, pero el Staff solo puede editar su propia información y avatar.',
                  style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                ..._allPermissionPages.map((page) {
                  final alwaysOn = _alwaysEnabledPages.contains(page);
                  final enabled = editStaffPerms.contains(page) || alwaysOn;
                  return CheckboxListTile(
                    title: Text(_pageLabels[page] ?? page),
                    value: enabled,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    enabled: !alwaysOn,
                    onChanged: alwaysOn
                        ? null
                        : (v) {
                            setDState(() {
                              if (v == true) {
                                editStaffPerms.add(page);
                              } else {
                                editStaffPerms.remove(page);
                              }
                            });
                          },
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      setDState(() => submitting = true);
                      try {
                        final perms = editStaffPerms.contains('students')
                            ? editStaffPerms
                            : ['students', ...editStaffPerms];
                        await setStaffPermissions(perms);
                        setState(() => _staffPerms = [...perms]);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      } finally {
                        setDState(() => submitting = false);
                      }
                    },
              child: Text(submitting ? 'Guardando...' : 'Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  // ── Create ──

  Future<void> _create() async {
    final result = await _showUserForm(null);
    if (result != null) {
      await createAppUser(
        name: result['name']!,
        role: result['role']!,
        passwordHash: sha256Hex(result['password']!),
        permissions: result['permissions']!,
      );
      await AvatarStore.set(result['name']!, result['avatar']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Usuario "${result['name']}" creado'), behavior: SnackBarBehavior.floating),
        );
      }
      await _load();
    }
  }

  // ── Edit ──

  Future<void> _edit(AppUserRow u) async {
    final result = await _showEditForm(u);
    if (result != null) {
      await updateAppUser(
        u.id,
        name: result['name'],
        username: result['username'],
        role: result['role'],
        permissions: result['permissions'],
      );
      if (result['password'] != null && (result['password'] as String).isNotEmpty) {
        await updateAppUserPassword(u.id, sha256Hex(result['password']!));
      }
      final updatedName = result['name'] ?? u.name;
      final oldKey = (u.username ?? u.name).trim();
      final typedUser = (result['username'] ?? '').trim();
      final newKey = (typedUser.isEmpty ? (result['name'] ?? u.name) : typedUser).trim();
      await AvatarStore.set(newKey, result['avatar']);
      if (oldKey.isNotEmpty &&
          newKey.isNotEmpty &&
          oldKey.toLowerCase() != newKey.toLowerCase()) {
        await AvatarStore.set(oldKey, null);
      }
      if (result['secClear'] == '1') {
        await clearSecurityAnswer(u.id);
      } else if ((result['secQuestion'] ?? '').isNotEmpty &&
          (result['secAnswer'] ?? '').isNotEmpty) {
        await setSecurityAnswer(u.id, result['secQuestion']!, result['secAnswer']!);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Usuario "$updatedName" actualizado'), behavior: SnackBarBehavior.floating),
        );
      }
      await _load();
    }
  }

  // ── Password Change ──

  Future<void> _openPassword(int userId) async {
    final result = await _showPasswordForm(userId);
    if (result != null) {
      final user = _users.firstWhere((u) => u.id == userId);
      await updateAppUserPassword(userId, sha256Hex(result['newPassword']!));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Contraseña de "${user.name}" actualizada'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  // ── Delete ──

  Future<void> _delete(AppUserRow u) async {
    final teacherId = u.teacherId;
    if (teacherId != null) {
      final studentCount = await countStudentsForTeacher(teacherId);
      if (studentCount > 0) {
        if (!mounted) return;
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No se puede eliminar'),
            content: Text(
              'El usuario "${u.name}" está vinculado al profesor ${u.teacherName ?? u.name}, '
              'que tiene $studentCount estudiante${studentCount != 1 ? 's' : ''} '
              'asignado${studentCount != 1 ? 's' : ''}.\n\n'
              'Reasigna los estudiantes antes de eliminar.',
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
    }
    if (!mounted) return;
    final ok = await ConfirmDialog.show(
      context,
      title: 'Eliminar usuario',
      message: teacherId != null
          ? '¿Eliminar el usuario "${u.name}" y su profesor ${u.teacherName ?? u.name}?\n\n'
              'Se eliminarán ambos: el profesor quedaría sin cuenta y se recrearía automáticamente.'
          : '¿Eliminar el usuario "${u.name}"?',
    );
    if (ok == true) {
      await deleteAppUser(u.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(teacherId != null
                ? 'Usuario y profesor "${u.teacherName ?? u.name}" eliminados'
                : 'Usuario "${u.name}" eliminado'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _load();
    }
  }

  // ── Forms ──

  Future<Map<String, String>?> _showUserForm(AppUserRow? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name);
    final passwordCtrl = TextEditingController();
    var selectedRole = existing?.role ?? 'Staff';
    var passwordError = existing == null ? 'Requerido' : null;
    String? selectedAvatar = AvatarStore.of(existing?.username ?? existing?.name);

    final parsedPerms = existing?.permissions != null
        ? List<String>.from(jsonDecode(existing!.permissions!) as List)
        : _allPermissionPages;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => _ControllerDisposer(
        controllers: [nameCtrl, passwordCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Nuevo Usuario' : 'Editar Usuario'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre', prefixIcon: Icon(Icons.person_outline)),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(labelText: 'Rol', prefixIcon: Icon(Icons.badge_outlined)),
                    items: const [
                      DropdownMenuItem(value: 'Administrador', child: Text('Administrador')),
                      DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setDialogState(() => selectedRole = v);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: passwordCtrl,
                    decoration: InputDecoration(
                      labelText: existing == null ? 'Contraseña' : 'Nueva contraseña (opcional)',
                      prefixIcon: const Icon(Icons.lock_outline),
                      errorText: passwordError,
                    ),
                    obscureText: true,
                    onChanged: (_) {
                      if (passwordError != null) {
                        setDialogState(() => passwordError = null);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  if (selectedRole != 'Administrador') ...[
                    Text('Permisos', style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
                    const SizedBox(height: 8),
                    ..._allPermissionPages.map((page) {
                      final enabled = parsedPerms.contains(page);
                      return CheckboxListTile(
                        title: Text(_pageLabels[page] ?? page),
                        value: enabled,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        onChanged: (v) {
                          setDialogState(() {
                            if (v == true) {
                              parsedPerms.add(page);
                            } else {
                              parsedPerms.remove(page);
                            }
                          });
                        },
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                if (existing == null && passwordCtrl.text.trim().isEmpty) {
                  setDialogState(() => passwordError = 'Requerido');
                  return;
                }
                Navigator.of(ctx).pop({
                  'name': name,
                  'role': selectedRole,
                  'password': passwordCtrl.text.trim(),
                  'permissions': jsonEncode(parsedPerms),
                  'avatar': selectedAvatar ?? '',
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

  Future<Map<String, String?>?> _showEditForm(AppUserRow user) async {
    var selectedRole = user.role;
    var nameCtrl = TextEditingController(text: user.name);
    var usernameCtrl = TextEditingController(text: user.username ?? '');
    var passwordCtrl = TextEditingController();
    var answerCtrl = TextEditingController();
    String? passwordError;
    String? answerError;
    final currentQuestion = await getSecurityQuestion(user.id);
    if (!mounted) return null;
    String? selectedQuestion = currentQuestion;

    final parsedPerms = user.permissions != null
        ? List<String>.from(jsonDecode(user.permissions!) as List)
        : <String>[];
    final isIndependent = user.teacherName == null;
    String? selectedAvatar = AvatarStore.of(user.username ?? user.name);

    final result = await showDialog<Map<String, String?>>(
      context: context,
      builder: (ctx) => _ControllerDisposer(
        controllers: [nameCtrl, usernameCtrl, passwordCtrl, answerCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Permisos: ${user.name}'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                  if (isIndependent) ...[
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Nombre', prefixIcon: Icon(Icons.person_outline)),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: usernameCtrl,
                      decoration: const InputDecoration(labelText: 'Usuario (login)', prefixIcon: Icon(Icons.account_circle_outlined)),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline, size: 18, color: Colors.amber.shade800),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Vinculado a "${user.teacherName}". El nombre debe cambiarse desde la página de Profesores.',
                              style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(labelText: 'Rol', prefixIcon: Icon(Icons.badge_outlined)),
                    items: const [
                      DropdownMenuItem(value: 'Administrador', child: Text('Administrador')),
                      DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedRole = v);
                    },
                  ),
                  if (selectedRole == 'Administrador') ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: passwordCtrl,
                      decoration: InputDecoration(
                        labelText: user.role != 'Administrador' ? 'Contraseña (requerida)' : 'Nueva contraseña (opcional)',
                        prefixIcon: const Icon(Icons.lock_outline),
                        errorText: passwordError,
                      ),
                      obscureText: true,
                      onChanged: (_) {
                        if (passwordError != null) setDialogState(() => passwordError = null);
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text('✅ Acceso total a todas las secciones',
                        style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600, fontSize: 13)),
                  ] else ...[
                    const SizedBox(height: 16),
                    Text('Permisos', style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
                    const SizedBox(height: 8),
                    Text('Selecciona las secciones a las que este usuario tendrá acceso.',
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withAlpha(150))),
                    const SizedBox(height: 4),
                    ..._allPermissionPages.map((page) {
                      final isAlwaysEnabled = _alwaysEnabledPages.contains(page);
                      final enabled = parsedPerms.contains(page) || isAlwaysEnabled;
                      return CheckboxListTile(
                        title: Text(_pageLabels[page] ?? page),
                        value: enabled,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        enabled: !isAlwaysEnabled,
                        onChanged: isAlwaysEnabled
                            ? null
                            : (v) {
                                setDialogState(() {
                                  if (v == true) {
                                    parsedPerms.add(page);
                                  } else {
                                    parsedPerms.remove(page);
                                  }
                                });
                              },
                      );
                    }),
                  ],
                  const SizedBox(height: 20),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.help_outline, size: 18,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      const Text('Pregunta de seguridad',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    currentQuestion == null
                        ? 'Sirve para que el usuario recupere su contraseña desde el login.'
                        : 'Ya está configurada. Puedes cambiarla eligiendo otra pregunta.',
                    style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedQuestion,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pregunta',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('— Sin pregunta —')),
                      ...kSecurityQuestions.map((q) => DropdownMenuItem(
                            value: q,
                            child: Text(q, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setDialogState(() {
                      selectedQuestion = (v == null || v.isEmpty) ? null : v;
                      answerError = null;
                      if (selectedQuestion == null) answerCtrl.clear();
                    }),
                  ),
                  if (selectedQuestion != null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: answerCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: currentQuestion == selectedQuestion
                            ? 'Nueva respuesta (dejar vacío para conservarla)'
                            : 'Respuesta',
                        isDense: true,
                        border: const OutlineInputBorder(),
                        errorText: answerError,
                      ),
                      onChanged: (_) {
                        if (answerError != null) setDialogState(() => answerError = null);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () {
                final newName = nameCtrl.text.trim();
                if (isIndependent && newName.isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('El nombre no puede estar vacío'), behavior: SnackBarBehavior.floating),
                  );
                  return;
                }
                if (selectedRole == 'Administrador' && user.role != 'Administrador' && passwordCtrl.text.trim().isEmpty) {
                  setDialogState(() => passwordError = 'Debes establecer una contraseña para el nuevo Administrador');
                  return;
                }
                final answer = answerCtrl.text.trim();
                final needsAnswer = selectedQuestion != null && currentQuestion != selectedQuestion;
                if (needsAnswer && answer.isEmpty) {
                  setDialogState(() => answerError = 'Escribe la respuesta');
                  return;
                }
                final finalPerms = selectedRole == 'Administrador'
                    ? null
                    : jsonEncode(parsedPerms.contains('students')
                        ? parsedPerms
                        : ['students', ...parsedPerms]);
                Navigator.of(ctx).pop({
                  'name': isIndependent ? newName : null,
                  'username': isIndependent ? usernameCtrl.text.trim() : null,
                  'role': selectedRole != user.role ? selectedRole : user.role,
                  'permissions': finalPerms,
                  'password': passwordCtrl.text.trim().isNotEmpty ? passwordCtrl.text.trim() : null,
                  'avatar': selectedAvatar ?? '',
                  'secQuestion': selectedQuestion,
                  'secAnswer': answer,
                  'secClear': (selectedQuestion == null && currentQuestion != null) ? '1' : null,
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

  Future<Map<String, String>?> _showPasswordForm(int userId) async {
    var newPassword = '';
    String? passwordError;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Cambiar Contraseña'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: InputDecoration(
                    labelText: 'Nueva contraseña',
                    prefixIcon: const Icon(Icons.lock_outline),
                    errorText: passwordError,
                  ),
                  obscureText: true,
                  onChanged: (v) {
                    newPassword = v;
                    if (passwordError != null) setDialogState(() => passwordError = null);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () {
                if (newPassword.trim().isEmpty) {
                  setDialogState(() => passwordError = 'Ingresa la nueva contraseña');
                  return;
                }
                Navigator.of(ctx).pop({'newPassword': newPassword.trim()});
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = _currentUser;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final hp = isMobile ? 12.0 : 24.0;

        return Scaffold(
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hp, isMobile ? 8 : 24, hp, 0),
                child: Row(
                  children: [
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _create,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Nuevo Usuario'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const Center(child: CircularProgressIndicator())
                        : _buildContent(theme, currentUser, isMobile: true))
                    : Padding(
                        padding: EdgeInsets.symmetric(horizontal: hp),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : _buildContent(theme, currentUser),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildContent(ThemeData theme, AuthUser? currentUser, {bool isMobile = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Staff permissions section
        Padding(
          padding: EdgeInsets.fromLTRB(isMobile ? 12 : 20, 16, isMobile ? 12 : 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Permisos globales Staff', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text('Define qué páginas pueden ver los usuarios Staff por defecto.',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150))),
                    const SizedBox(height: 6),
                    if (_staffPerms.isEmpty)
                      Text('Solo Asistencia + Estudiantes (predeterminado)',
                          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: theme.colorScheme.onSurface.withAlpha(120)))
                    else
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: _staffPerms.map((p) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.tertiaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(_pageLabels[p] ?? p,
                              style: TextStyle(fontSize: 10, color: theme.colorScheme.tertiary)),
                        )).toList(),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              OutlinedButton(
                onPressed: _openStaffPerms,
                child: const Text('Configurar'),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.dividerColor),
        Expanded(
          child: _users.isEmpty
              ? _buildEmpty(theme)
              : isMobile
                  ? _buildUserCardList(theme, currentUser)
                  : _buildTable(theme, currentUser),
        ),
      ],
    );
  }

  Widget _buildEmpty(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_off, size: 48, color: theme.colorScheme.onSurface.withAlpha(80)),
          const SizedBox(height: 16),
          Text('No hay usuarios registrados',
              style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(150))),
        ],
      ),
    );
  }

  Widget _buildUserCardList(ThemeData theme, AuthUser? currentUser) {
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _users.length,
      itemBuilder: (context, i) {
        final u = _users[i];
        final perms = _userPerms[u.id] ?? const <String>[];
        final isSelf = currentUser?.id == u.id;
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
                    UserAvatar(username: u.username ?? u.name, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                          if (u.username != null && u.username!.isNotEmpty)
                            Text('@${u.username}', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(120))),
                        ],
                      ),
                    ),
                    _roleBadge(theme, u.role),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (u.teacherName != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('Vinculado a: ${u.teacherName}',
                            style: const TextStyle(fontSize: 12)),
                      )
                    else
                      Text('Independiente',
                          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: theme.colorScheme.onSurface.withAlpha(120))),
                    const Spacer(),
                    if (u.role != 'Administrador') ...[
                      const SizedBox(width: 8),
                      Text('${perms.length} permiso${perms.length != 1 ? 's' : ''}',
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ],
                ),
                if (u.role != 'Administrador' && perms.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4, runSpacing: 4,
                    children: perms.map((p) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_pageLabels[p] ?? p,
                          style: TextStyle(fontSize: 10, color: theme.colorScheme.tertiary)),
                    )).toList(),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!isSelf || (isSelf && currentUser?.role == 'Administrador' && u.teacherName == null))
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Permisos y Rol',
                        onPressed: () => _edit(u),
                        visualDensity: VisualDensity.compact,
                      ),
                    IconButton(
                      icon: const Icon(Icons.lock_outline, size: 18),
                      tooltip: 'Cambiar contraseña',
                      onPressed: () => _openPassword(u.id),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (!isSelf)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        tooltip: 'Eliminar',
                        onPressed: () => _delete(u),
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

  Widget _buildTable(ThemeData theme, AuthUser? currentUser) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              Icon(Icons.people_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text('${_users.length} usuario${_users.length != 1 ? 's' : ''}',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.colorScheme.onSurface.withAlpha(180))),
            ],
          ),
        ),
        DataTable(
          showCheckboxColumn: false,
          columnSpacing: 24,
          headingRowHeight: 48,
          dataRowMinHeight: 52,
          dataRowMaxHeight: 52,
          columns: const [
            DataColumn(label: Text('Nombre', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Rol', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Permisos', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Vinculado a', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Acciones', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
          ],
          rows: _users.map((u) {
            final perms = _userPerms[u.id] ?? const <String>[];
            final isSelf = currentUser?.id == u.id;
            return DataRow(cells: [
              DataCell(Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UserAvatar(username: u.username ?? u.name, size: 30),
                  const SizedBox(width: 10),
                  Text(u.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                ],
              )),
              DataCell(_roleBadge(theme, u.role)),
              DataCell(
                u.role == 'Administrador'
                    ? const Text('Acceso total', style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600, fontSize: 12))
                    : SizedBox(
                        width: 200,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: perms.map((p) => Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(_pageLabels[p] ?? p,
                                    style: TextStyle(fontSize: 10, color: theme.colorScheme.tertiary)),
                              ),
                            )).toList(),
                          ),
                        ),
                      ),
              ),
              DataCell(
                u.teacherName != null
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.school_outlined, size: 13, color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(u.teacherName!, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      )
                    : Text('Independiente',
                        style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: theme.colorScheme.onSurface.withAlpha(120))),
              ),
              DataCell(Row(
                children: [
                  if (!isSelf || (isSelf && currentUser?.role == 'Administrador' && u.teacherName == null))
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Permisos y Rol',
                      onPressed: () => _edit(u),
                    ),
                  IconButton(
                    icon: const Icon(Icons.lock_outline, size: 18),
                    tooltip: 'Cambiar contraseña',
                    onPressed: () => _openPassword(u.id),
                  ),
                  if (!isSelf)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: 'Eliminar',
                      onPressed: () => _delete(u),
                    ),
                ],
              )),
            ]);
          }).toList(),
        ),
      ],
    );
  }

  Widget _roleBadge(ThemeData theme, String role) {
    final isAdmin = role == 'Administrador';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isAdmin ? Colors.amber.shade50 : Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(role,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isAdmin ? Colors.amber.shade800 : Colors.blue.shade800,
          )),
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
