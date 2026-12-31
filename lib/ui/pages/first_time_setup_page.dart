import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/analytics.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../design/app_card.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

class FirstTimeSetupPage extends ConsumerStatefulWidget {
  const FirstTimeSetupPage({super.key});

  @override
  ConsumerState<FirstTimeSetupPage> createState() => _FirstTimeSetupPageState();
}

class _FirstTimeSetupPageState extends ConsumerState<FirstTimeSetupPage> {
  final _nameCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameCtrl.text.trim();
    final pass = _passCtrl.text;
    final confirm = _confirmCtrl.text;

    if (name.isEmpty) {
      setState(() => _error = 'Ingresa un nombre de administrador');
      return;
    }
    if (pass.length < 4) {
      setState(() => _error = 'La contraseña debe tener al menos 4 caracteres');
      return;
    }
    if (pass != confirm) {
      setState(() => _error = 'Las contraseñas no coinciden');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await getDb();
      final hash = sha256Hex(pass);
      d.execute(
        'INSERT INTO users (name, username, role, password_hash, permissions, sync_id, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [name, name, 'Administrador', hash, '[]', newSyncId(), now()],
      );
      afterMutation();
      final user = await login(name, pass);
      if (mounted) {
        ref.read(authStateProvider.notifier).state = user;
        Analytics.captureAfterIdentify('admin_account_created');
        context.go('/');
      }
    } catch (e) {
      setState(() => _error = 'Error al crear el administrador: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [cs.surface, cs.primary.withValues(alpha: 0.06)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AppCard(
                padding: const EdgeInsets.all(AppSpace.xl + AppSpace.sm),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [cs.primary, cs.primary.withValues(alpha: 0.70)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: cs.primary.withValues(alpha: 0.28),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const AppIcon(
                          Icons.admin_panel_settings_rounded,
                          size: 34,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    Text(
                      'Configuración inicial',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'Crea el primer usuario administrador de $kAppName',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xl + AppSpace.sm),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del administrador',
                        prefixIcon: AppIcon(Icons.person_outline_rounded, size: 19),
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    TextField(
                      controller: _passCtrl,
                      obscureText: _obscurePass,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const AppIcon(Icons.lock_outline_rounded, size: 19),
                        suffixIcon: IconButton(
                          icon: AppIcon(
                            _obscurePass
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 19,
                          ),
                          onPressed: () => setState(() => _obscurePass = !_obscurePass),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    TextField(
                      controller: _confirmCtrl,
                      obscureText: _obscureConfirm,
                      decoration: InputDecoration(
                        labelText: 'Confirmar contraseña',
                        prefixIcon: const AppIcon(Icons.lock_outline_rounded, size: 19),
                        suffixIcon: IconButton(
                          icon: AppIcon(
                            _obscureConfirm
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 19,
                          ),
                          onPressed: () =>
                              setState(() => _obscureConfirm = !_obscureConfirm),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpace.lg),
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
                            AppIcon(Icons.error_outline, size: 17, color: colors.danger),
                            const SizedBox(width: AppSpace.sm),
                            Expanded(
                              child: Text(
                                _error!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.xl),
                    SizedBox(
                      height: 46,
                      child: FilledButton(
                        onPressed: _loading ? null : _create,
                        child: _loading
                            ? const AppButtonLoader(size: 18)
                            : const Text('Crear administrador'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
