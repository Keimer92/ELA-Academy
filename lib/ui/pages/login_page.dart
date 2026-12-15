import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/avatar_store.dart';
import '../../services/d1_sync.dart';
import '../../services/sync_provider.dart';
import '../components/user_avatar.dart';
import '../design/app_dialog.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';


class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> with TickerProviderStateMixin {
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _remember = true;
  String? _error;
  bool _checkingUsers = true;
  List<UserRecord> _users = [];
  String? _selectedUser;
  bool _listening = false;
  String _schoolName = kAppName;
  final _passwordFocus = FocusNode();
  final _userFocus = FocusNode();

  /// Registro del usuario elegido en el desplegable (para su avatar).
  UserRecord? get _selectedUserRecord {
    final login = _selectedUser;
    if (login == null) return null;
    for (final u in _users) {
      if ((u.username ?? u.name) == login) return u;
    }
    return null;
  }

  /// Campo con el foco: `user`, `pass` o `null`. Sirve para el halo de luz
  /// compartido entre los dos inputs.
  String? _focused;

  // Animación de entrada: el panel de marca aparece primero y la tarjeta
  // entra con un leve desplazamiento.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );
  late final Animation<double> _brandFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, 0.6, curve: Curves.easeOut),
  );
  late final Animation<Offset> _brandSlide = Tween(
    begin: const Offset(-0.03, 0),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
  ));
  late final Animation<double> _cardFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.12, 1, curve: Curves.easeOut),
  );
  late final Animation<Offset> _cardSlide = Tween(
    begin: const Offset(0, 0.05),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.12, 1, curve: Curves.easeOutCubic),
  ));
  late final Animation<double> _cardScale = Tween(begin: 0.985, end: 1.0).animate(
    CurvedAnimation(parent: _intro, curve: const Interval(0.12, 1, curve: Curves.easeOutCubic)),
  );

  /// Animación ambiental: el logo flota y los resplandores respiran.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  /// Sacudida de la tarjeta cuando falla el login.
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// Entrada escalonada de los campos del formulario.
  late final List<Animation<double>> _fieldFade = List.generate(4, (i) {
    return CurvedAnimation(
      parent: _intro,
      curve: Interval(0.22 + i * 0.08, 1, curve: Curves.easeOutCubic),
    );
  });
  late final List<Animation<Offset>> _fieldSlide = List.generate(4, (i) {
    return Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(_fieldFade[i]);
  });

  @override
  void initState() {
    super.initState();
    _ambient.repeat(reverse: true);
    _userFocus.addListener(_syncFocus);
    _passwordFocus.addListener(_syncFocus);
    _checkAuth();
  }

  @override
  void dispose() {
    dataChangeCallbacks.remove(_reloadUsers);
    _intro.dispose();
    _ambient.dispose();
    _shake.dispose();
    _userFocus.dispose();
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _syncFocus() {
    final next = _userFocus.hasFocus
        ? 'user'
        : (_passwordFocus.hasFocus ? 'pass' : null);
    if (next != _focused && mounted) setState(() => _focused = next);
  }

  /// Halo de luz alrededor de un input: fuerte si tiene el foco, tenue cuando
  /// el foco está en el otro campo.
  Widget _glowField({
    required bool active,
    required bool sibling,
    required Widget child,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          if (active)
            BoxShadow(
              color: primary.withValues(alpha: 0.34),
              blurRadius: 26,
              spreadRadius: 1,
              offset: const Offset(0, 6),
            ),
          if (sibling)
            BoxShadow(
              color: primary.withValues(alpha: 0.12),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: child,
    );
  }

  Widget _stagger(int index, Widget child) {
    return FadeTransition(
      opacity: _fieldFade[index],
      child: SlideTransition(position: _fieldSlide[index], child: child),
    );
  }

  Future<void> _checkAuth() async {
    var users = await getUsers();
    if (!mounted) return;
    if (users.isEmpty && await D1Config.isConfigured()) {
      // Primer arranque: antes de pedir crear el administrador se intenta
      // traer los usuarios que ya existan en la nube.
      try {
        await ref.read(syncStateProvider.notifier).syncNow();
        users = await getUsers();
      } catch (_) {}
      if (!mounted) return;
    }
    if (users.isEmpty) {
      await _promptFirstAdmin();
      return;
    }
    await _showUsers(users);
  }

  /// Primer arranque sin usuarios (local y nube vacíos): pide los datos del
  /// administrador inicial con un modal en vez de sembrarlo automáticamente.
  Future<void> _promptFirstAdmin() async {
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? selectedAvatar;
    var usernameTouched = false;
    var obscure = true;
    String? error;
    var saving = false;
    AuthUser? createdUser;

    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: StatefulBuilder(
        builder: (ctx, setD) {
          final theme = Theme.of(ctx);
          final colors = AppColors.of(ctx);
          return AppDialogFrame(
            title: 'Configura tu cuenta',
            subtitle: 'Este será el usuario administrador de $kAppName',
            icon: Icons.admin_panel_settings_outlined,
            maxWidth: 440,
            content: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.74,
              ),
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
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Icon(Icons.person_outline,
                                size: 26, color: theme.colorScheme.primary),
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
                              final picked =
                                  await showAvatarPicker(ctx, current: selectedAvatar);
                              if (picked == null) return;
                              setD(() => selectedAvatar =
                                  picked.isEmpty ? null : picked);
                            },
                            icon: const Icon(Icons.face_retouching_natural, size: 18),
                            label: Text(
                              selectedAvatar == null ? 'Elegir avatar' : 'Cambiar avatar',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Nombre',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      onChanged: (v) {
                        if (usernameTouched) return;
                        final text = v.trim();
                        usernameCtrl.value = TextEditingValue(
                          text: text,
                          selection: TextSelection.collapsed(offset: text.length),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: usernameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Usuario',
                        helperText: 'Con este usuario iniciarás sesión.',
                        prefixIcon: Icon(Icons.account_circle_outlined),
                      ),
                      onChanged: (_) => usernameTouched = true,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: passCtrl,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        helperText: 'Mínimo 6 caracteres',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(obscure
                              ? Icons.visibility_off
                              : Icons.visibility),
                          onPressed: () => setD(() => obscure = !obscure),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: confirmCtrl,
                      obscureText: obscure,
                      decoration: const InputDecoration(
                        labelText: 'Confirmar contraseña',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: AppSpace.md),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.md,
                          vertical: AppSpace.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.dangerSurface,
                          borderRadius: AppRadius.inputBorder,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline, size: 18, color: colors.danger),
                            const SizedBox(width: AppSpace.sm),
                            Expanded(
                              child: Text(
                                error!,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: colors.danger),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final login = usernameCtrl.text.trim().isEmpty
                            ? name
                            : usernameCtrl.text.trim();
                        final pass = passCtrl.text;
                        if (name.isEmpty) {
                          setD(() => error = 'Escribe un nombre');
                          return;
                        }
                        if (login.isEmpty) {
                          setD(() => error = 'Escribe un usuario');
                          return;
                        }
                        if (pass.length < 6) {
                          setD(() => error =
                              'La contraseña debe tener al menos 6 caracteres');
                          return;
                        }
                        if (pass != confirmCtrl.text) {
                          setD(() => error = 'Las contraseñas no coinciden');
                          return;
                        }
                        setD(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          final user = await createFirstAdmin(
                            name: name,
                            username: login,
                            password: pass,
                          );
                          await AvatarStore.set(login, selectedAvatar);
                          createdUser = user;
                          if (ctx.mounted) Navigator.of(ctx).pop(true);
                        } catch (e) {
                          setD(() {
                            saving = false;
                            error = 'No se pudo crear la cuenta: $e';
                          });
                        }
                      },
                child: Text(saving ? 'Creando...' : 'Crear cuenta'),
              ),
            ],
          );
        },
        ),
      ),
    );

    nameCtrl.dispose();
    usernameCtrl.dispose();
    passCtrl.dispose();
    confirmCtrl.dispose();

    if (created == true && createdUser != null && mounted) {
      ref.read(authStateProvider.notifier).state = createdUser;
      context.go('/');
    }
  }

  /// Publica la lista de usuarios y arranca la animación de entrada.
  Future<void> _showUsers(List<UserRecord> users) async {
    final school = await getSetting('school_name');
    if (!mounted) return;
    setState(() {
      _users = users;
      _schoolName =
          (school == null || school.trim().isEmpty) ? kAppName : school.trim();
      _checkingUsers = false;
    });
    _listenForChanges();
    _intro.forward();
    // La lista local se pinta al instante; en paralelo se pide la de la nube.
    unawaited(_refreshFromCloud());
    final stored = await checkAuth();
    if (stored != null && mounted) {
      ref.read(authStateProvider.notifier).state = stored;
      context.go('/');
    }
  }

  /// Trae usuarios y avatares de la nube al abrir el login. La lista local ya
  /// está visible y se refresca sola cuando el pull termina.
  Future<void> _refreshFromCloud() async {
    if (!await D1Config.isConfigured()) return;
    await ref.read(syncStateProvider.notifier).syncNow();
    if (mounted) await _reloadUsers();
  }

  /// La lista se cargaba solo al abrir la página: si una sincronización traía
  /// usuarios nuevos había que reiniciar para verlos. Aquí se refresca sola.
  void _listenForChanges() {
    if (_listening) return;
    _listening = true;
    dataChangeCallbacks.add(_reloadUsers);
  }

  Future<void> _reloadUsers() async {
    if (!mounted) return;
    final users = await getUsers();
    if (!mounted) return;
    // Los avatares viven en `settings` y llegan en la misma sincronización:
    // se recargan aquí para que aparezcan junto con los usuarios nuevos.
    await AvatarStore.load();
    if (!mounted) return;
    final changed = users.length != _users.length ||
        users.any((u) => !_users.any(
            (o) => o.id == u.id && o.name == u.name && o.role == u.role));
    if (!changed) return;
    setState(() {
      _users = users;
      final stillThere = users.any((u) => (u.username ?? u.name) == _selectedUser);
      if (!stillThere) {
        _selectedUser = null;
        _passwordCtrl.clear();
      }
    });
  }

  Future<void> _login() async {
    if (_selectedUser == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final user = await login(
        _selectedUser!,
        _passwordCtrl.text,
        remember: _remember,
      );
      if (mounted) {
        ref.read(authStateProvider.notifier).state = user;
        if (mounted) context.go('/');
      }
    } catch (e) {
      if (e.toString().contains('no encontrado')) {
        // La lista puede estar desactualizada (el usuario se borró en otro
        // equipo o llegó un duplicado que ya no existe): se refresca y se
        // limpia la selección para no reintentar con un usuario fantasma.
        await _reloadUsers();
        if (mounted) {
          setState(() {
            _selectedUser = null;
            _passwordCtrl.clear();
          });
        }
      }
      if (!mounted) return;
      setState(() => _error = _extractError(e));
      _shake.forward(from: 0);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Restablece la contraseña con la pregunta de seguridad del usuario.
  Future<void> _forgotPassword() async {
    final loginName = _selectedUser;
    if (loginName == null) return;
    final user = _users.cast<UserRecord?>().firstWhere(
          (u) => (u?.username ?? u?.name) == loginName,
          orElse: () => null,
        );
    if (user == null) return;

    final question = await getSecurityQuestion(user.id);
    if (!mounted) return;
    if (question == null) {
      await showAppDialog(
        context,
        title: 'Sin recuperación configurada',
        subtitle: 'Esta cuenta no tiene pregunta de seguridad',
        icon: Icons.info_outline,
        maxWidth: 420,
        content: const Text(
          'Un administrador puede restablecer la contraseña desde Usuarios, '
          'o la cuenta se puede recuperar desde el equipo donde está la base de datos.',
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

    final answerCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    var saving = false;
    var obscure = true;

    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final theme = Theme.of(ctx);
          final colors = AppColors.of(ctx);
          return AppDialogFrame(
            title: 'Recuperar acceso',
            subtitle: 'Cuenta: ${user.username ?? user.name}',
            icon: Icons.lock_reset,
            maxWidth: 420,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(question, style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpace.md),
                TextField(
                  controller: answerCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Respuesta',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Nueva contraseña',
                    helperText: 'Mínimo 6 caracteres',
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setD(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                TextField(
                  controller: confirmCtrl,
                  obscureText: obscure,
                  decoration: const InputDecoration(
                    labelText: 'Confirmar contraseña',
                    isDense: true,
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: AppSpace.md),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.dangerSurface,
                      borderRadius: AppRadius.inputBorder,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.error_outline, size: 18, color: colors.danger),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text(
                            error!,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: colors.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final answer = answerCtrl.text;
                        final pass = passCtrl.text;
                        if (answer.trim().isEmpty) {
                          setD(() => error = 'Escribe la respuesta');
                          return;
                        }
                        if (pass.length < 6) {
                          setD(() => error = 'La contraseña debe tener al menos 6 caracteres');
                          return;
                        }
                        if (pass != confirmCtrl.text) {
                          setD(() => error = 'Las contraseñas no coinciden');
                          return;
                        }
                        setD(() {
                          saving = true;
                          error = null;
                        });
                        final ok = await verifySecurityAnswer(user.id, answer);
                        if (!ok) {
                          setD(() {
                            saving = false;
                            error = 'La respuesta no es correcta';
                          });
                          return;
                        }
                        await updateAppUserPassword(user.id, sha256Hex(pass));
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      },
                child: Text(saving ? 'Guardando...' : 'Cambiar contraseña'),
              ),
            ],
          );
        },
      ),
    );

    if (done == true && mounted) {
      setState(() {
        _error = null;
        _passwordCtrl.clear();
      });
      AppSnack.success(context, 'Contraseña actualizada. Ya puedes iniciar sesión.');
    }
  }

  String _extractError(Object e) {
    final msg = e.toString();
    if (msg.contains('no encontrado')) return 'Usuario no encontrado';
    if (msg.contains('incorrecta')) return 'Contraseña incorrecta';
    if (msg.contains('Escribe tu contraseña')) return 'Escribe tu contraseña';
    if (msg.contains('no tiene contraseña')) {
      return 'Esa cuenta no tiene contraseña configurada';
    }
    return 'Error al iniciar sesión';
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingUsers) {
      final loadingTheme = Theme.of(context);
      return Scaffold(
        body: Stack(
          children: [
            Positioned.fill(child: _LoginBackdrop(theme: loadingTheme, ambient: _ambient)),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _Logo(size: 64),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: loadingTheme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 980;

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide) ...[
          Text('Bienvenido',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
              )),
          const SizedBox(height: 6),
          Text('Inicia sesión para continuar.',
              style: TextStyle(fontSize: 13.5, color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 28),
        ],
                _stagger(
                  0,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                _glowField(
                  active: _focused == 'user',
                  sibling: _focused == 'pass',
                  child: DropdownButtonFormField<String>(
                    focusNode: _userFocus,
                    initialValue: _selectedUser,
                    isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Usuario',
                    prefixIcon: _selectedUserRecord == null
                        ? const Icon(Icons.person_outline)
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: UserAvatar(
                              username: _selectedUserRecord!.username ?? _selectedUserRecord!.name,
                              size: 26,
                            ),
                          ),
                  ),
                  // El avatar del campo cerrado lo pone `prefixIcon`; sin esto
                  // el elemento elegido se dibuja también con su avatar y sale
                  // duplicado.
                  selectedItemBuilder: (context) => _users
                      .map((u) => Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${u.username ?? u.name} — ${u.role}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          ))
                      .toList(),
                  items: _users.map((u) {
                    final roleColor = u.role == 'Administrador'
                        ? theme.colorScheme.primary
                        : theme.colorScheme.secondary;
                    return DropdownMenuItem<String>(
                      // `login()` busca por `users.username`; el nombre visible
                      // puede ser distinto (ej. "Pedro Barrera" vs "pedro.barrera").
                      value: (u.username ?? u.name),
                      child: Row(
                        children: [
                          UserAvatar(
                            username: u.username ?? u.name,
                            size: 28,
                            color: u.role == 'Administrador'
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.secondaryContainer,
                            textColor: roleColor,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${u.username ?? u.name} — ${u.role}',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedUser = v;
                      _error = null;
                      _passwordCtrl.clear();
                    });
                    if (v != null) {
                      Future.delayed(const Duration(milliseconds: 300), () {
                        if (context.mounted) {
                          FocusScope.of(context).requestFocus(_passwordFocus);
                        }
                      });
                    }
                  },
                  ),
                ),
                const SizedBox(height: 16),
                _glowField(
                  active: _focused == 'pass',
                  sibling: _focused == 'user',
                  child: TextField(
                    controller: _passwordCtrl,
                    focusNode: _passwordFocus,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: 'Contraseña',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure
                            ? Icons.visibility_off
                            : Icons.visibility),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _login(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_error!,
                              style: TextStyle(fontSize: 12.5, color: theme.colorScheme.error)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: _remember,
                            onChanged: (v) => setState(() => _remember = v ?? true),
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => setState(() => _remember = !_remember),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('Recordar contraseña',
                                style: TextStyle(
                                    fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: _selectedUser == null ? null : _forgotPassword,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      child: const Text('¿Olvidaste tu contraseña?'),
                    ),
                  ],
                ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _stagger(
                  1,
                  SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: (_selectedUser == null || _loading) ? null : _login,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      disabledBackgroundColor: theme.colorScheme.primary.withValues(alpha: 0.25),
                      disabledForegroundColor: theme.colorScheme.primary,
                    ),
                    child: _loading
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : Text(
                            _selectedUser == null ? 'Selecciona un usuario' : 'Iniciar Sesión',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                          ),
                  ),
                ),
                  ),
      ],
    );

    final formCard = Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 26, vertical: wide ? 40 : 30),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.07),
            blurRadius: 48,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: Center(
        child: wide ? SingleChildScrollView(child: column) : column,
      ),
    );

    final animatedCard = AnimatedBuilder(
      animation: _shake,
      builder: (context, child) {
        final t = _shake.value;
        final dx = math.sin(t * math.pi * 6) * 9 * (1 - t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: ScaleTransition(
        scale: _cardScale,
        child: FadeTransition(
          opacity: _cardFade,
          child: SlideTransition(position: _cardSlide, child: formCard),
        ),
      ),
    );

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _LoginBackdrop(theme: theme, ambient: _ambient)),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: wide
                      ? SizedBox(
                          height: (size.height - 48).clamp(560.0, 700.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 11,
                                child: FadeTransition(
                                  opacity: _brandFade,
                                  child: SlideTransition(
                                    position: _brandSlide,
                                    child: _BrandPanel(
                                      theme: theme,
                                      schoolName: _schoolName,
                                      ambient: _ambient,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(flex: 10, child: animatedCard),
                            ],
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FadeTransition(
                              opacity: _brandFade,
                              child: SlideTransition(
                                position: _brandSlide,
                                child: _BrandPanel(
                                  theme: theme,
                                  schoolName: _schoolName,
                                  ambient: _ambient,
                                  compact: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            animatedCard,
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fondo del login: degradado neutro con dos resplandores del acento.
class _LoginBackdrop extends StatelessWidget {
  final ThemeData theme;
  final Animation<double> ambient;
  const _LoginBackdrop({required this.theme, required this.ambient});

  @override
  Widget build(BuildContext context) {
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0C0C0F), const Color(0xFF141418)]
              : [const Color(0xFFF8F8FB), const Color(0xFFECEEF5)],
        ),
      ),
      child: AnimatedBuilder(
        animation: ambient,
        builder: (context, _) {
          final pulse = 0.82 + 0.18 * ambient.value;
          return Stack(
            children: [
              Positioned(
                left: -140,
                top: -160,
                child: Opacity(
                  opacity: pulse,
                  child: _Glow(color: primary.withValues(alpha: isDark ? 0.24 : 0.15), size: 440),
                ),
              ),
              Positioned(
                right: -120,
                bottom: -140,
                child: Opacity(
                  opacity: 0.82 + 0.18 * (1 - ambient.value),
                  child: _Glow(color: primary.withValues(alpha: isDark ? 0.18 : 0.10), size: 400),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

/// Panel de marca: tarjeta lateral en escritorio y cabecera apilada en móvil.
class _BrandPanel extends StatelessWidget {
  final ThemeData theme;
  final String schoolName;
  final Animation<double> ambient;

  /// `true` = versión apilada sobre el formulario (pantallas estrechas).
  final bool compact;

  const _BrandPanel({
    required this.theme,
    required this.schoolName,
    required this.ambient,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final primary = theme.colorScheme.primary;
    final deep = Color.lerp(primary, const Color(0xFF0B1020), 0.72)!;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [primary, deep],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -70,
              top: -60,
              child: _Glow(color: Colors.white.withValues(alpha: 0.16), size: 240),
            ),
            Positioned(
              left: -90,
              bottom: -80,
              child: _Glow(color: Colors.white.withValues(alpha: 0.10), size: 280),
            ),
            if (compact) _buildCompact() else _buildWide(),
          ],
        ),
      ),
    );
  }

  /// Cabecera de móvil: mismo contenido que el panel lateral, en formato
  /// horizontal para que quepa junto al formulario sin scroll.
  Widget _buildCompact() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: ambient,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, math.sin(ambient.value * 2 * math.pi) * 4),
                  child: child,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Colors.white.withValues(alpha: 0.20),
                            Colors.white.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                    const _Logo(size: 62, bare: true),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      schoolName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Todo tu colegio, en un solo lugar.',
                      maxLines: 2,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Estudiantes, pagos, asistencia y recibos.',
                      maxLines: 2,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.74),
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: const [
              _FeatureChip(icon: Icons.people_alt_outlined, label: 'Estudiantes'),
              _FeatureChip(icon: Icons.payments_outlined, label: 'Pagos'),
              _FeatureChip(icon: Icons.cloud_done_outlined, label: 'Nube'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWide() {
    return Padding(
              padding: const EdgeInsets.fromLTRB(40, 38, 40, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    schoolName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final side = math
                            .min(constraints.maxWidth * 0.78, constraints.maxHeight * 0.94)
                            .clamp(90.0, 300.0);
                        return Center(
                          child: AnimatedBuilder(
                            animation: ambient,
                            builder: (context, child) {
                              final t = ambient.value * 2 * math.pi;
                              return Transform.translate(
                                offset: Offset(0, math.sin(t) * 7),
                                child: child,
                              );
                            },
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  width: side * 1.45,
                                  height: side * 1.45,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      colors: [
                                        Colors.white.withValues(alpha: 0.20),
                                        Colors.white.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                                _Logo(size: side, bare: true),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Todo tu colegio,\nen un solo lugar.',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Estudiantes, pagos, asistencia y recibos, siempre a mano.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const _Feature(icon: Icons.people_alt_outlined, label: 'Estudiantes y profesores'),
                  const _Feature(icon: Icons.payments_outlined, label: 'Pagos y recibos al día'),
                  const _Feature(icon: Icons.cloud_done_outlined, label: 'Sincronización en la nube'),
                ],
              ),
            );
  }
}

/// Característica en formato compacto para la cabecera de móvil.
class _FeatureChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _FeatureChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.white.withValues(alpha: 0.90)),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.90),
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _Feature extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Feature({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Icon(icon, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final double size;

  /// `true` = solo el emblema recortado en círculo (sin tile blanco).
  final bool bare;
  const _Logo({this.size = 48, this.bare = false});

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/icons/favicon.png',
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Icon(
        Icons.school_rounded,
        size: size * 0.55,
        color: Theme.of(context).colorScheme.primary,
      ),
    );

    if (bare) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: size * 0.14,
              offset: Offset(0, size * 0.05),
            ),
          ],
        ),
        child: ClipOval(child: image),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(size * 0.12),
        child: image,
      ),
    );
  }
}
