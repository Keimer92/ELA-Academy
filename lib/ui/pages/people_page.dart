import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/avatar_store.dart';
import '../components/confirm_dialog.dart';
import '../components/country_phone_field.dart';
import '../components/user_avatar.dart';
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

/// Staff/profesores: lista cerrada. Pagos y Configuración no se conceden nunca
/// a una cuenta Staff (se comprueba en `AuthUser.hasPageAccess`).
const _allPermissionPages = ['students', 'attendance', 'grades', 'levels'];

const _alwaysEnabledPages = [
  'students',
  'attendance',
  'grades',
  'levels',
  'people',
  'info',
];

final _pageLabels = <String, String>{
  'students': 'Estudiantes',
  'people': 'Personas',
  'teachers': 'Profesores',
  'levels': 'Niveles y Cursos',
  'payments': 'Pagos',
  'attendance': 'Asistencia',
  'grades': 'Notas',
  'users': 'Usuarios',
  'settings': 'Configuración',
};

/// Página única de «Personas»: profesores y usuarios independientes viven en
/// la misma lista y se crean/editan con un solo formulario.
class PeoplePage extends ConsumerStatefulWidget {
  const PeoplePage({super.key});

  @override
  ConsumerState<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends ConsumerState<PeoplePage> {
  List<PersonRow> _users = [];
  final Map<int, List<String>> _userPerms = {};
  bool _loading = true;
  String _query = '';
  final _searchCtrl = TextEditingController();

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
    _searchCtrl.dispose();
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  /// El Staff solo entra en modo autoservicio: ve su propio registro.
  bool get _staffMode {
    final u = ref.read(authStateProvider);
    return u != null && !u.isAdmin;
  }

  bool _isMe(PersonRow p) {
    final u = ref.read(authStateProvider);
    if (u == null) return false;
    if (u.teacherId != null) return u.teacherId == p.id;
    return p.name.toLowerCase() == u.username.toLowerCase();
  }

  List<PersonRow> get _visibleUsers {
    var items = _staffMode ? _users.where(_isMe).toList() : _users;
    if (_query.trim().isEmpty) return items;
    final q = _query.trim().toLowerCase();
    return items
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            (p.username ?? '').toLowerCase().contains(q))
        .toList();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final users = await listPeople();
      if (mounted) {
        setState(() {
          _users = users;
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
    final theme = Theme.of(context);
    await showAppDialog<void>(
      context,
      title: 'Acceso del Staff',
      subtitle: 'Páginas habilitadas para cuentas Staff y profesores',
      icon: Icons.shield_outlined,
      maxWidth: 420,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'El acceso es fijo: no se puede conceder ni quitar por cuenta.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'Pagos y Configuración no están disponibles para cuentas Staff. Cada cuenta solo ve su propia información y, en Estudiantes, Notas y Asistencia, únicamente a sus estudiantes.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          ..._alwaysEnabledPages.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(_pageLabels[p] ?? p),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        // Usar el contexto del diálogo: con el de la página, GoRouter puede
        // intentar hacer pop de la última ruta en vez del diálogo.
        Builder(
          builder: (dialogCtx) => FilledButton(
            onPressed: () {
              if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
            },
            child: const Text('Entendido'),
          ),
        ),
      ],
    );
  }

  // ── Create ──

  Future<void> _create() async {
    final result = await _showPersonForm();
    if (result == null) return;
    final name = result['name']!;
    final isTeacher = result['isTeacher'] == '1';
    try {
      if (isTeacher) {
        final created = await createTeacherWithUser(
          name: name,
          username: result['username'],
          email: result['email'],
          phone: result['phone'],
          address: result['address'],
          initialPassword: result['password'],
          role: result['role'] ?? 'Staff',
        );
        if ((result['permissions'] ?? '').isNotEmpty) {
          await updateTeachersPermissions(
            created.teacherId,
            result['permissions']!,
          );
        }
      } else {
        await createAppUser(
          name: name,
          username: result['username'],
          role: result['role']!,
          passwordHash: sha256Hex(result['password']!),
          permissions: result['permissions']!,
        );
      }
      await AvatarStore.set(result['username'] ?? name, result['avatar']);
      if (mounted) {
        AppSnack.success(
          context,
          isTeacher
              ? 'Profesor "$name" creado con su usuario'
              : 'Persona "$name" creada',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnack.error(
          context,
          e.toString().contains('teacher.email')
              ? 'Ya existe un profesor con ese correo electrónico.'
              : 'No se pudo crear la persona.',
        );
      }
    }
    await _load();
  }

  // ── Edit ──

  Future<void> _edit(PersonRow p) async {
    final result = await _showEditForm(p);
    if (result == null) return;
    final updatedName = result['name'] ?? p.name;
    final wasTeacher = p.isTeacher;
    final nowTeacher = result['isTeacher'] == '1';

    // Quitar el rol de profesor dejaría a sus estudiantes sin profesor válido.
    if (wasTeacher && !nowTeacher) {
      final count = await countStudentsForTeacher(p.id);
      if (count > 0) {
        if (mounted) {
          AppSnack.error(
            context,
            'No puedes quitarle el rol de profesor: tiene $count estudiante'
            '${count == 1 ? '' : 's'} asignado${count == 1 ? '' : 's'}. '
            'Reasígnalos primero.',
          );
        }
        return;
      }
      await deleteTeacher(p.id);
    }

    String? updatedUsername;
    if (nowTeacher) {
      updatedUsername = await updateTeacher(
        p.id,
        name: updatedName,
        username: result['username'],
        email: result['email'],
        phone: result['phone'],
        address: result['address'],
      );
    }
    // El id de la persona es también el de su cuenta: actualizar el rol aquí
    // cubre tanto a profesores como a usuarios independientes.
    if (!_staffMode || !nowTeacher) {
      await updateAppUser(
        p.id,
        name: nowTeacher ? null : result['name'],
        username: nowTeacher ? null : result['username'],
        role: _staffMode ? null : result['role'],
        permissions: _staffMode ? null : result['permissions'],
      );
    }
    final oldUsernameKey = (p.username ?? '').trim();
    final oldNameKey = p.name.trim();
    final oldUsernameAvatar = AvatarStore.of(oldUsernameKey);
    final oldNameAvatar = AvatarStore.of(oldNameKey);
    final oldKey = (oldUsernameKey.isEmpty ? oldNameKey : oldUsernameKey);
    final newKey = (updatedUsername ??
            result['username'] ??
            result['name'] ??
            p.name)
        .trim();
    final newAvatar = (result['avatar'] ?? '').trim();
    await AvatarStore.set(newKey, newAvatar);
    if (oldKey.isNotEmpty &&
        newKey.isNotEmpty &&
        oldKey.toLowerCase() != newKey.toLowerCase()) {
      await AvatarStore.set(oldKey, null);
    }
    // Compatibilidad: avatares antiguos guardados con el nombre visible en
    // lugar del usuario. Solo se limpia si era la única ubicación del avatar.
    if (oldNameKey.isNotEmpty &&
        oldNameKey.toLowerCase() != oldKey.toLowerCase() &&
        oldNameKey.toLowerCase() != newKey.toLowerCase() &&
        oldUsernameAvatar == null &&
        oldNameAvatar != null) {
      await AvatarStore.set(oldNameKey, null);
    }
    // Si la cuenta editada es la sesión actual, mantener sincronizado su
    // usuario para que la barra superior siga encontrando su avatar.
    final currentUser = ref.read(authStateProvider);
    if (currentUser != null &&
        currentUser.id == p.id &&
        newKey.isNotEmpty &&
        newKey != currentUser.username) {
      await storeAuth(currentUser.id, newKey, currentUser.role);
      if (mounted) {
        ref.read(authStateProvider.notifier).state = AuthUser(
          id: currentUser.id,
          username: newKey,
          role: currentUser.role,
          teacherId: currentUser.teacherId,
          permissions: currentUser.permissions,
        );
      }
    }
    if (result['secClear'] == '1') {
      await clearSecurityAnswer(p.id);
    } else if ((result['secQuestion'] ?? '').isNotEmpty &&
        (result['secAnswer'] ?? '').isNotEmpty) {
      await setSecurityAnswer(p.id, result['secQuestion']!, result['secAnswer']!);
    }
    if (mounted) {
      AppSnack.success(context, '"$updatedName" actualizado');
    }
    await _load();
  }

  // ── Password Change ──

  Future<void> _openPassword(int userId) async {
    final result = await _showPasswordForm(userId);
    if (result != null) {
      final user = _users.firstWhere((u) => u.id == userId);
      await updateAppUserPassword(userId, sha256Hex(result['newPassword']!));
      if (mounted) {
        AppSnack.success(context, 'Contraseña de "${user.username ?? user.name}" actualizada');
      }
    }
  }

  // ── Delete ──

  Future<void> _delete(PersonRow u) async {
    final teacherId = u.isTeacher ? u.id : null;
    final displayName = u.username ?? u.name;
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
            'La persona "$displayName" tiene $studentCount estudiante'
            '${studentCount != 1 ? 's' : ''} asignado${studentCount != 1 ? 's' : ''}.\n\n'
            'Reasigna los estudiantes antes de continuar.',
          ),
          actions: [
            FilledButton(
              onPressed: () => closeAppDialog(context),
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
      title: 'Eliminar persona',
      message: teacherId != null
          ? '¿Eliminar a "$displayName" y su perfil de profesor?\n\n'
              'Se eliminarán ambos registros. No tiene estudiantes asignados.'
          : '¿Eliminar a "$displayName"?',
    );
    if (ok == true) {
      await deleteAppUser(u.id);
      if (mounted) {
        AppSnack.success(
          context,
          teacherId != null
              ? 'Profesor "$displayName" eliminado'
              : 'Persona "$displayName" eliminada',
        );
      }
      await _load();
    }
  }

  // ── Forms ──

  Future<Map<String, String>?> _showPersonForm() async {
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    var selectedRole = 'Staff';
    String? passwordError = 'Requerido';
    var obscurePassword = true;
    var isTeacher = false;
    var usernameTouched = false;
    Country selectedCountry = kDefaultCountry;
    String? selectedAvatar;
    String? avatarError;
    final scrollCtrl = ScrollController();

    final parsedPerms = <String>[..._allPermissionPages];

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => _ControllerDisposer(
        controllers: [
          nameCtrl, usernameCtrl, passwordCtrl,
          emailCtrl, phoneCtrl, addressCtrl,
        ],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AppDialogFrame(
          title: 'Nueva persona',
          subtitle: 'Crea la cuenta y decide si también es profesor',
          icon: Icons.person_add_alt_1_rounded,
          maxWidth: 440,
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
            ),
            child: SingleChildScrollView(
              controller: scrollCtrl,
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
                          child: Image(
                            image: avatarImageProvider(selectedAvatar!)!,
                            width: 52,
                            height: 52,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const CircleAvatar(
                              radius: 26,
                              child: Icon(Icons.person_outline, size: 26),
                            ),
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showAvatarPicker(ctx, current: selectedAvatar);
                            if (picked == null) return;
                            setDialogState(() {
                              selectedAvatar = picked.isEmpty ? null : picked;
                              if (selectedAvatar != null) avatarError = null;
                            });
                          },
                          icon: const Icon(Icons.face_retouching_natural, size: 18),
                          label: Text(selectedAvatar == null ? 'Elegir avatar *' : 'Cambiar avatar',
                              style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                  if (avatarError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 4),
                      child: Text(
                        avatarError!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre', prefixIcon: Icon(Icons.person_outline)),
                    onChanged: (v) {
                      if (usernameTouched) return;
                      final text = v.trim();
                      usernameCtrl.value = TextEditingValue(
                        text: text,
                        selection: TextSelection.collapsed(offset: text.length),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: usernameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Usuario (login)',
                      hintText: 'Se llena con el nombre',
                      helperText: 'Puedes cambiarlo si quieres personalizarlo.',
                      prefixIcon: Icon(Icons.account_circle_outlined),
                    ),
                    onChanged: (v) {
                      usernameTouched = v.trim().isNotEmpty &&
                          v.trim() != nameCtrl.text.trim();
                    },
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    value: isTeacher,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('¿Es profesor?'),
                    subtitle: const Text('Añade sus datos de contacto y su cuenta de acceso.'),
                    onChanged: (v) => setDialogState(() => isTeacher = v),
                  ),
                  if (isTeacher) ...[
                    const SizedBox(height: 4),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        hintText: 'ejemplo@correo.com',
                        prefixIcon: Icon(Icons.email_outlined),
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
                    TextField(
                      controller: addressCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Dirección',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    isExpanded: true,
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
                      labelText: 'Contraseña inicial (requerida)',
                      prefixIcon: const Icon(Icons.lock_outline),
                      errorText: passwordError,
                      suffixIcon: IconButton(
                        tooltip: obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                        icon: Icon(
                          obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 19,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscurePassword = !obscurePassword),
                      ),
                    ),
                    obscureText: obscurePassword,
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
            OutlinedButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  AppSnack.warning(ctx, 'Escribe el nombre de la persona');
                  return;
                }
                if (passwordCtrl.text.trim().isEmpty) {
                  setDialogState(() => passwordError = 'Requerido');
                  scrollCtrl.animateTo(0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut);
                  return;
                }
                // El avatar es obligatorio al crear una persona nueva. El aviso
                // inline queda arriba del scroll, así que también se muestra
                // flotante y se vuelve al inicio del formulario.
                if (selectedAvatar == null || selectedAvatar!.isEmpty) {
                  setDialogState(
                    () => avatarError = 'Elige un avatar para la nueva persona',
                  );
                  AppSnack.warning(ctx, 'Elige un avatar para la nueva persona');
                  scrollCtrl.animateTo(0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut);
                  return;
                }
                final phoneLocal = phoneCtrl.text.trim();
                final phone = phoneLocal.isEmpty
                    ? ''
                    : '${selectedCountry.dial} $phoneLocal';
                final typedUser = usernameCtrl.text.trim();
                Navigator.of(ctx).pop({
                  'name': name,
                  'username': typedUser.isEmpty ? name : typedUser,
                  'role': selectedRole,
                  'password': passwordCtrl.text.trim(),
                  'permissions': jsonEncode(parsedPerms),
                  'avatar': selectedAvatar ?? '',
                  'isTeacher': isTeacher ? '1' : '0',
                  'email': emailCtrl.text.trim(),
                  'phone': phone,
                  'address': addressCtrl.text.trim(),
                });
              },
              child: const Text('Guardar'),
            ),
          ],
          ),
        ),
      ),
    );
    scrollCtrl.dispose();
    return result;
  }

  Future<Map<String, String?>?> _showEditForm(PersonRow user) async {
    var selectedRole = user.role;
    var nameCtrl = TextEditingController(text: user.name);
    var usernameCtrl = TextEditingController(text: user.username ?? '');
    var answerCtrl = TextEditingController();
    var emailCtrl = TextEditingController(text: user.email ?? '');
    var phoneCtrl = TextEditingController(text: phoneLocalPart(user.phone));
    var addressCtrl = TextEditingController(text: user.address ?? '');
    String? answerError;
    String? nameError;
    final currentQuestion = await getSecurityQuestion(user.id);
    if (!mounted) return null;
    String? selectedQuestion = currentQuestion;
    Country selectedCountry = countryFromPhone(user.phone);

    final parsedPerms = user.permissions != null
        ? List<String>.from(jsonDecode(user.permissions!) as List)
        : <String>[];
    var isTeacher = user.isTeacher;
    var usernameTouched = (user.username ?? '').trim().isNotEmpty &&
        (user.username ?? '').trim() != user.name.trim();
    String? selectedAvatar = AvatarStore.of(user.username) ??
        AvatarStore.of(user.name);

    final result = await showDialog<Map<String, String?>>(
      context: context,
      builder: (ctx) => _ControllerDisposer(
        controllers: [
          nameCtrl, usernameCtrl, answerCtrl,
          emailCtrl, phoneCtrl, addressCtrl,
        ],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => _ModernCardDialog(
            icon: Icons.manage_accounts_outlined,
            eyebrow: 'Editar usuario',
            title: user.username ?? user.name,
            chip: selectedRole,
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
                          child: Image(
                            image: avatarImageProvider(selectedAvatar!)!,
                            width: 52,
                            height: 52,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const CircleAvatar(
                              radius: 26,
                              child: Icon(Icons.person_outline, size: 26),
                            ),
                          ),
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
                    decoration: InputDecoration(
                      labelText: 'Nombre',
                      prefixIcon: const Icon(Icons.person_outline),
                      errorText: nameError,
                    ),
                    onChanged: (v) {
                      if (nameError != null) setDialogState(() => nameError = null);
                      if (usernameTouched) return;
                      final text = v.trim();
                      usernameCtrl.value = TextEditingValue(
                        text: text,
                        selection: TextSelection.collapsed(offset: text.length),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: usernameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Usuario (login)',
                      helperText: 'Puedes cambiarlo si quieres personalizarlo.',
                      prefixIcon: Icon(Icons.account_circle_outlined),
                    ),
                    onChanged: (v) {
                      usernameTouched = v.trim().isNotEmpty &&
                          v.trim() != nameCtrl.text.trim();
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    value: isTeacher,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('¿Es profesor?'),
                    subtitle: Text(
                      isTeacher
                          ? 'Al desactivarlo conserva su cuenta, pero deja de dar clase.'
                          : 'Actívalo para que también aparezca como profesor.',
                    ),
                    onChanged: _staffMode
                        ? null
                        : (v) => setDialogState(() => isTeacher = v),
                  ),
                  if (isTeacher) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: Icon(Icons.email_outlined),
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
                    TextField(
                      controller: addressCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Dirección',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Rol', prefixIcon: Icon(Icons.badge_outlined)),
                    items: const [
                      DropdownMenuItem(value: 'Administrador', child: Text('Administrador')),
                      DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                    ],
                    onChanged: _staffMode
                        ? null
                        : (v) {
                            if (v != null) setDialogState(() => selectedRole = v);
                          },
                  ),
                  if (selectedRole == 'Administrador') ...[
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
                  ],
                  if (!_staffMode && selectedRole != 'Administrador') ...[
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
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () {
                final newName = nameCtrl.text.trim();
                if (!isTeacher && newName.isEmpty) {
                  setDialogState(() => nameError = 'El nombre no puede estar vacío');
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
                    : jsonEncode(
                        parsedPerms.where(_allPermissionPages.contains).toList(),
                      );
                final phoneLocal = phoneCtrl.text.trim();
                Navigator.of(ctx).pop({
                  'name': newName,
                  'username': usernameCtrl.text.trim().isEmpty
                      ? newName
                      : usernameCtrl.text.trim(),
                  'role': selectedRole != user.role ? selectedRole : user.role,
                  'permissions': finalPerms,
                  'avatar': selectedAvatar ?? '',
                  'secQuestion': selectedQuestion,
                  'secAnswer': answer,
                  'secClear': (selectedQuestion == null && currentQuestion != null) ? '1' : null,
                  'email': emailCtrl.text.trim(),
                  'phone': phoneLocal.isEmpty ? '' : '${selectedCountry.dial} $phoneLocal',
                  'address': addressCtrl.text.trim(),
                  'isTeacher': isTeacher ? '1' : '0',
                });
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Guardar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return result;
  }

  Future<Map<String, String>?> _showPasswordForm(int userId) async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    String? currentError;
    String? newError;
    var obscure = true;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => _ControllerDisposer(
        controllers: [currentCtrl, newCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AppDialogFrame(
            title: 'Cambiar contraseña',
            subtitle: 'Confirma la contraseña actual y escribe la nueva',
            icon: Icons.lock_reset_rounded,
            maxWidth: 360,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  autofocus: true,
                  controller: currentCtrl,
                  decoration: InputDecoration(
                    labelText: 'Contraseña actual',
                    prefixIcon: const Icon(Icons.lock_outline, size: 19),
                    errorText: currentError,
                  ),
                  obscureText: true,
                  onChanged: (_) {
                    if (currentError != null) {
                      setDialogState(() => currentError = null);
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: newCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nueva contraseña',
                    prefixIcon: const Icon(Icons.lock_reset_outlined, size: 19),
                    errorText: newError,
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
                  onChanged: (_) {
                    if (newError != null) setDialogState(() => newError = null);
                  },
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () async {
                  final current = currentCtrl.text;
                  final next = newCtrl.text.trim();
                  if (next.isEmpty) {
                    setDialogState(() => newError = 'Ingresa la nueva contraseña');
                    return;
                  }
                  if (current.isEmpty) {
                    setDialogState(() => currentError = 'Ingresa la contraseña actual');
                    return;
                  }
                  final ok = await verifyAppUserPassword(userId, current);
                  if (!ctx.mounted) return;
                  if (!ok) {
                    setDialogState(() => currentError = 'Contraseña actual incorrecta');
                    return;
                  }
                  Navigator.of(ctx).pop({'newPassword': next});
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
                  title: 'Personas',
                  subtitle:
                      '${_visibleUsers.length} persona${_visibleUsers.length != 1 ? 's' : ''} · usuarios y profesores',
                  icon: Icons.people_alt_outlined,
                  padding: EdgeInsets.zero,
                  actions: [
                    if (!_staffMode && !isMobile)
                      FilledButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Nueva persona'),
                      ),
                  ],
                ),
              ),
              if (!_staffMode)
                Padding(
                  padding: EdgeInsets.fromLTRB(hp, AppSpace.md, hp, 0),
                  child: isMobile
                      ? Row(
                          children: [
                            Expanded(child: _searchInput()),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: AppControlMetrics.controlHeight,
                              child: FilledButton.icon(
                                onPressed: _create,
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('Nueva persona', style: TextStyle(fontSize: 12.5)),
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ),
                          ],
                        )
                      : _searchInput(),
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

  Widget _searchInput() {
    return TextField(
      controller: _searchCtrl,
      onChanged: (v) => setState(() => _query = v),
      decoration: const InputDecoration(
        hintText: 'Buscar por nombre o usuario',
        prefixIcon: Icon(Icons.search_rounded, size: 20),
        isDense: true,
      ),
    );
  }

  Widget _buildContent(ThemeData theme, AuthUser? currentUser, {bool isMobile = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // En móvil se omite: es informativo y ocupa la parte alta de la
        // pantalla, donde la lista de personas necesita el espacio.
        if (!_staffMode && !isMobile) ...[
        // Staff permissions section
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.md,
          ),
          child: Builder(builder: (_) {
            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Acceso del Staff',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Páginas disponibles para Staff y profesores. Pagos y Configuración quedan fuera; cada cuenta solo ve lo suyo.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: _alwaysEnabledPages
                      .map((p) => AppBadge(
                            _pageLabels[p] ?? p,
                            tone: AppTone.primary,
                            dense: true,
                          ))
                      .toList(),
                ),
              ],
            );
            final verButton = OutlinedButton(
              onPressed: _openStaffPerms,
              child: const Text('Ver'),
            );
            return Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: AppSpace.md),
                verButton,
              ],
            );
          }),
        ),
        Divider(height: 1, color: theme.dividerColor),
        ],
        Expanded(
          child: _visibleUsers.isEmpty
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
      title: 'No hay personas registradas',
      message: 'Crea la primera cuenta para dar acceso al sistema.',
      actionLabel: 'Nueva persona',
      onAction: _create,
      compact: true,
    );
  }

  Widget _buildUserCardList(ThemeData theme, AuthUser? currentUser) {
    final cs = theme.colorScheme;
    final people = _visibleUsers;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      itemCount: people.length,
      itemBuilder: (context, i) {
        final u = people[i];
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
                            u.username ?? u.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (u.name.trim() != (u.username ?? u.name).trim())
                            Text(
                              u.name,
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
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _linkedLabel(u, theme),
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
                      AppRowAction(
                        icon: Icons.edit_outlined,
                        tooltip: 'Editar persona',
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
                '${_visibleUsers.length} persona${_visibleUsers.length != 1 ? 's' : ''}',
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
            DataColumn(label: Text('Usuario', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Rol', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Permisos', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Vinculado a', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
            DataColumn(label: Text('Acciones', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
          ],
          rows: _visibleUsers.map((u) {
            final perms = _userPerms[u.id] ?? const <String>[];
            final isSelf = currentUser?.id == u.id;
            return DataRow(cells: [
              DataCell(Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UserAvatar(username: u.username ?? u.name, size: 30),
                  const SizedBox(width: 10),
                  Text(u.username ?? u.name, style: const TextStyle(fontWeight: FontWeight.w500)),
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
              DataCell(_linkedLabel(u, theme)),
              DataCell(AppRowActions(
                actions: [
                  AppRowAction(
                    icon: Icons.edit_outlined,
                    tooltip: 'Editar persona',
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

  Widget _linkedLabel(PersonRow u, ThemeData theme) {
    // Un administrador que también da clase se muestra como profesor: su rol
    // ya aparece en la columna «Rol».
    if (u.isTeacher) {
      return AppBadge.success(
        'Profesor',
        icon: Icons.school_outlined,
        dense: true,
      );
    }
    if (u.role == 'Administrador') {
      return Text(
        'Sistema',
        style: theme.textTheme.bodySmall?.copyWith(
          fontStyle: FontStyle.italic,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return Text(
      'Independiente',
      style: theme.textTheme.bodySmall?.copyWith(
        fontStyle: FontStyle.italic,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _ModernCardDialog extends StatelessWidget {
  final IconData icon;
  final String eyebrow;
  final String title;
  final String? chip;
  final Widget child;

  const _ModernCardDialog({
    required this.icon,
    required this.eyebrow,
    required this.title,
    this.chip,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: cs.onPrimary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(icon, size: 21, color: cs.onPrimary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              eyebrow,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                                color: cs.onPrimary.withValues(alpha: 0.82),
                              ),
                            ),
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (chip != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: cs.onPrimary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            chip!,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: cs.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                    child: child,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
