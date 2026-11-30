import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/avatar_store.dart';
import '../components/confirm_dialog.dart';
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

  Future<void> _openStaffPerms() async {
    var editStaffPerms = _staffPerms.contains('students')
        ? [..._staffPerms]
        : ['students', ..._staffPerms];
    final submitting = ValueNotifier<bool>(false);

    showAppDialog<void>(
      context,
      title: 'Permisos globales Staff',
      subtitle: 'Acceso por defecto de las cuentas Staff',
      icon: Icons.shield_outlined,
      maxWidth: 420,
      content: StatefulBuilder(
        builder: (ctx, setDState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Selecciona las páginas a las que los usuarios Staff tendrán acceso por defecto.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Profesores siempre está disponible, pero el Staff solo puede editar su propia información y avatar.',
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.lg),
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
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: submitting,
          builder: (_, busy, _) => FilledButton(
            onPressed: busy
                ? null
                : () async {
                    submitting.value = true;
                    try {
                      final perms = editStaffPerms.contains('students')
                          ? editStaffPerms
                          : ['students', ...editStaffPerms];
                      await setStaffPermissions(perms);
                      setState(() => _staffPerms = [...perms]);
                      if (mounted) Navigator.of(context).pop();
                    } finally {
                      submitting.value = false;
                    }
                  },
            child: busy
                ? const AppButtonLoader(size: 18)
                : const Text('Guardar'),
          ),
        ),
      ],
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
        AppSnack.success(context, 'Usuario "${result['name']}" creado');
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
        AppSnack.success(context, 'Usuario "$updatedName" actualizado');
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
        AppSnack.success(context, 'Contraseña de "${user.name}" actualizada');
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
        await showAppDialog<void>(
          context,
          title: 'No se puede eliminar',
          subtitle: 'El usuario tiene estudiantes asignados',
          icon: Icons.block_outlined,
          maxWidth: 420,
          content: Text(
            'El usuario "${u.name}" está vinculado al profesor ${u.teacherName ?? u.name}, '
            'que tiene $studentCount estudiante${studentCount != 1 ? 's' : ''} '
            'asignado${studentCount != 1 ? 's' : ''}.\n\n'
            'Reasigna los estudiantes antes de eliminar.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Entendido'),
            ),
          ],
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
        AppSnack.success(
          context,
          teacherId != null
              ? 'Usuario y profesor "${u.teacherName ?? u.name}" eliminados'
              : 'Usuario "${u.name}" eliminado',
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
          builder: (ctx, setDialogState) => AppDialogFrame(
          title: existing == null ? 'Nuevo usuario' : 'Editar usuario',
          subtitle: existing == null
              ? 'Crea la cuenta y define sus permisos'
              : 'Actualiza los datos y permisos de la cuenta',
          icon: existing == null
              ? Icons.person_add_alt_1_rounded
              : Icons.manage_accounts_outlined,
          maxWidth: 440,
          content: Column(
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
          actions: [
            OutlinedButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            FilledButton(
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
    String? nameError;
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
          builder: (ctx, setDialogState) => AppDialogFrame(
          title: 'Editar usuario',
          subtitle: '${user.name} · rol, permisos y seguridad',
          icon: Icons.manage_accounts_outlined,
          maxWidth: 440,
          content: Column(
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
                      decoration: InputDecoration(
                        labelText: 'Nombre',
                        prefixIcon: const Icon(Icons.person_outline),
                        errorText: nameError,
                      ),
                      onChanged: (_) {
                        if (nameError != null) setDialogState(() => nameError = null);
                      },
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: usernameCtrl,
                      decoration: const InputDecoration(labelText: 'Usuario (login)', prefixIcon: Icon(Icons.account_circle_outlined)),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(AppSpace.md),
                      decoration: BoxDecoration(
                        color: AppColors.of(ctx).warningSurface,
                        borderRadius: AppRadius.inputBorder,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: AppColors.of(ctx).warning,
                          ),
                          const SizedBox(width: AppSpace.sm),
                          Expanded(
                            child: Text(
                              'Vinculado a "${user.teacherName}". El nombre debe cambiarse desde la página de Profesores.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.of(ctx).warning,
                              ),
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
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: AppColors.of(context).success,
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Text(
                          'Acceso total a todas las secciones',
                          style: TextStyle(
                            color: AppColors.of(context).success,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    Text('Permisos', style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
                    const SizedBox(height: 8),
                    Text('Selecciona las secciones a las que este usuario tendrá acceso.',
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
          actions: [
            OutlinedButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final newName = nameCtrl.text.trim();
                if (isIndependent && newName.isEmpty) {
                  setDialogState(() => nameError = 'El nombre no puede estar vacío');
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
    var obscure = true;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialogFrame(
          title: 'Cambiar contraseña',
          subtitle: 'La contraseña anterior dejará de funcionar',
          icon: Icons.lock_reset_rounded,
          maxWidth: 360,
          content: TextField(
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Nueva contraseña',
              prefixIcon: const Icon(Icons.lock_outline, size: 19),
              errorText: passwordError,
              suffixIcon: IconButton(
                icon: Icon(
                  obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 19,
                ),
                onPressed: () => setDialogState(() => obscure = !obscure),
              ),
            ),
            obscureText: obscure,
            onChanged: (v) {
              newPassword = v;
              if (passwordError != null) setDialogState(() => passwordError = null);
            },
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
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
                child: AppPageHeader(
                  title: 'Usuarios',
                  subtitle:
                      '${_users.length} cuenta${_users.length != 1 ? 's' : ''} · roles y permisos',
                  icon: Icons.manage_accounts_outlined,
                  padding: EdgeInsets.zero,
                  actions: [
                    FilledButton.icon(
                      onPressed: _create,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Nuevo usuario'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const AppLoader()
                        : _buildContent(theme, currentUser, isMobile: true))
                    : Padding(
                        padding: EdgeInsets.fromLTRB(hp, 0, hp, hp),
                        child: AppCard(
                          padding: EdgeInsets.zero,
                          child: _loading
                              ? const AppLoader()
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
          padding: EdgeInsets.fromLTRB(
            isMobile ? AppSpace.md : AppSpace.lg,
            AppSpace.lg,
            isMobile ? AppSpace.md : AppSpace.lg,
            AppSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Permisos globales Staff',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Define qué páginas pueden ver los usuarios Staff por defecto.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    if (_staffPerms.isEmpty)
                      Text(
                        'Solo Asistencia + Estudiantes (predeterminado)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: AppSpace.xs,
                        runSpacing: AppSpace.xs,
                        children: _staffPerms
                            .map((p) => AppBadge(
                                  _pageLabels[p] ?? p,
                                  tone: AppTone.primary,
                                  dense: true,
                                ))
                            .toList(),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.md),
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
    return AppEmptyState(
      icon: Icons.person_off_outlined,
      title: 'No hay usuarios registrados',
      message: 'Crea la primera cuenta para dar acceso al sistema.',
      actionLabel: 'Nuevo usuario',
      onAction: _create,
      compact: true,
    );
  }

  Widget _buildUserCardList(ThemeData theme, AuthUser? currentUser) {
    final cs = theme.colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      itemCount: _users.length,
      itemBuilder: (context, i) {
        final u = _users[i];
        final perms = _userPerms[u.id] ?? const <String>[];
        final isSelf = currentUser?.id == u.id;
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(username: u.username ?? u.name, size: 38),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (u.username != null && u.username!.isNotEmpty)
                            Text(
                              '@${u.username}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    _roleBadge(u.role),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                Row(
                  children: [
                    if (u.teacherName != null)
                      AppBadge.neutral(
                        'Vinculado a: ${u.teacherName}',
                        icon: Icons.school_outlined,
                        dense: true,
                      )
                    else
                      Text(
                        'Independiente',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    const Spacer(),
                    if (u.role != 'Administrador')
                      Text(
                        '${perms.length} permiso${perms.length != 1 ? 's' : ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                if (u.role != 'Administrador' && perms.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Wrap(
                    spacing: AppSpace.xs,
                    runSpacing: AppSpace.xs,
                    children: perms
                        .map((p) => AppBadge.neutral(
                              _pageLabels[p] ?? p,
                              dense: true,
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: AppSpace.xs),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppRowActions(
                    actions: [
                      if (!isSelf ||
                          (isSelf &&
                              currentUser?.role == 'Administrador' &&
                              u.teacherName == null))
                        AppRowAction(
                          icon: Icons.edit_outlined,
                          tooltip: 'Permisos y rol',
                          onPressed: () => _edit(u),
                        ),
                      AppRowAction(
                        icon: Icons.lock_outline,
                        tooltip: 'Cambiar contraseña',
                        onPressed: () => _openPassword(u.id),
                      ),
                      if (!isSelf)
                        AppRowAction(
                          icon: Icons.delete_outline,
                          tooltip: 'Eliminar',
                          onPressed: () => _delete(u),
                          isDestructive: true,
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

  Widget _buildTable(ThemeData theme, AuthUser? currentUser) {
    final cs = theme.colorScheme;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.md,
            AppSpace.lg,
            AppSpace.sm,
          ),
          child: Row(
            children: [
              Icon(Icons.people_outline_rounded, size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                '${_users.length} usuario${_users.length != 1 ? 's' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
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
              DataCell(_roleBadge(u.role)),
              DataCell(
                u.role == 'Administrador'
                    ? AppBadge.success(
                        'Acceso total',
                        icon: Icons.verified_user_outlined,
                        dense: true,
                      )
                    : SizedBox(
                        width: 200,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: perms
                                .map((p) => Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: AppBadge.neutral(
                                        _pageLabels[p] ?? p,
                                        dense: true,
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ),
              ),
              DataCell(
                u.teacherName != null
                    ? AppBadge.neutral(
                        u.teacherName!,
                        icon: Icons.school_outlined,
                        dense: true,
                      )
                    : Text(
                        'Independiente',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
              ),
              DataCell(AppRowActions(
                actions: [
                  if (!isSelf ||
                      (isSelf &&
                          currentUser?.role == 'Administrador' &&
                          u.teacherName == null))
                    AppRowAction(
                      icon: Icons.edit_outlined,
                      tooltip: 'Permisos y rol',
                      onPressed: () => _edit(u),
                    ),
                  AppRowAction(
                    icon: Icons.lock_outline,
                    tooltip: 'Cambiar contraseña',
                    onPressed: () => _openPassword(u.id),
                  ),
                  if (!isSelf)
                    AppRowAction(
                      icon: Icons.delete_outline,
                      tooltip: 'Eliminar',
                      onPressed: () => _delete(u),
                      isDestructive: true,
                    ),
                ],
              )),
            ]);
          }).toList(),
        ),
      ],
    );
  }

  Widget _roleBadge(String role) {
    final isAdmin = role == 'Administrador';
    return isAdmin
        ? AppBadge.warning(role, icon: Icons.shield_outlined, dense: true)
        : AppBadge.info(role, icon: Icons.badge_outlined, dense: true);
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
