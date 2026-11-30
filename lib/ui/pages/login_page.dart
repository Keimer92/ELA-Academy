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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
