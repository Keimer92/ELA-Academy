import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/d1_sync.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _remember = true;
  String? _error;
  bool _checkingUsers = true;
  List<UserRecord> _users = [];
  String? _selectedUser;
  final _passwordFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _checkAuth() async {
    final users = await getUsers();
    if (!mounted) return;
    if (users.isEmpty) {
      final configured = await D1Config.isConfigured();
      if (!mounted) return;
      context.go(configured ? '/setup' : '/cloud-setup');
      return;
    }
    setState(() {
      _users = users;
      _checkingUsers = false;
    });
    final stored = await checkAuth();
    if (stored != null && mounted) {
      ref.read(authStateProvider.notifier).state = stored;
      context.go('/');
    }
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
      setState(() => _error = _extractError(e));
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
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sin recuperación configurada'),
          content: const Text(
            'Esta cuenta no tiene una pregunta de seguridad.\n\n'
            'Un administrador puede restablecer la contraseña desde Usuarios, '
            'o la cuenta se puede recuperar desde el equipo donde está la base de datos.',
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

    final answerCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    var saving = false;
    var obscure = true;

    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.help_outline),
          title: const Text('Recuperar acceso'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Cuenta: ${user.name}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Text(question, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 8),
                TextField(
                  controller: answerCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Respuesta',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Nueva contraseña',
                    helperText: 'Mínimo 6 caracteres',
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setD(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmCtrl,
                  obscureText: obscure,
                  decoration: const InputDecoration(
                    labelText: 'Confirmar contraseña',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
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
        ),
      ),
    );

    answerCtrl.dispose();
    passCtrl.dispose();
    confirmCtrl.dispose();

    if (done == true && mounted) {
      setState(() {
        _error = null;
        _passwordCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Contraseña actualizada. Ya puedes iniciar sesión.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _extractError(Object e) {
    final msg = e.toString();
    if (msg.contains('no encontrado')) return 'Usuario no encontrado';
    if (msg.contains('incorrecta')) return 'Contraseña incorrecta';
    return 'Error al iniciar sesión';
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingUsers) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.school, size: 72, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text('ELA Academy',
                    style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('Inicia sesión para continuar',
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withAlpha(150))),
                const SizedBox(height: 40),
                DropdownButtonFormField<String>(
                  initialValue: _selectedUser,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Usuario',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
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
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: u.role == 'Administrador'
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.secondaryContainer,
                            child: Text(
                              u.name.isNotEmpty ? u.name[0].toUpperCase() : 'U',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                color: roleColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${u.name} — ${u.role}',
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
                const SizedBox(height: 16),
                TextField(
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
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v ?? true),
                  title: const Text('Recordar contraseña', style: TextStyle(fontSize: 14)),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: (_selectedUser == null || _loading) ? null : _login,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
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
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _selectedUser == null ? null : _forgotPassword,
                  child: const Text('¿Olvidaste tu contraseña?',
                      style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
