import 'package:material_ui/material_ui.dart';

import '../../services/activation_service.dart';
import '../../services/analytics.dart';
import '../design/app_dialog.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Diálogo de activación de licencia. Devuelve `true` si se activó.
class ActivationDialog extends StatefulWidget {
  const ActivationDialog({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ActivationDialog(),
    );
  }

  @override
  State<ActivationDialog> createState() => _ActivationDialogState();
}

class _ActivationDialogState extends State<ActivationDialog> {
  final _keyCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    // Enter puede llegar dos veces: la acción del teclado (onSubmitted) y el
    // atajo global del diálogo. Evitamos activar dos veces la licencia.
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ok = await activateWithKey(_keyCtrl.text);
      if (ok) Analytics.capture('license_activated');
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _error = 'Clave de activación incorrecta');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    return AppDialogFrame(
      title: 'Activar licencia',
      subtitle: 'Ingresa la clave para seguir usando ELA Academy.',
      icon: Icons.vpn_key_rounded,
      maxWidth: 400,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _keyCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Clave de activación',
              prefixIcon: AppIcon(Icons.vpn_key_outlined, size: 19),
            ),
            onSubmitted: (_) => _activate(),
          ),
          if (_error != null) ...[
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
              child: Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
              ),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(false),
          child: const Text('Salir'),
        ),
        FilledButton(
          onPressed: _loading ? null : _activate,
          child: _loading
              ? const AppButtonLoader(size: 18)
              : const Text('Activar'),
        ),
      ],
    );
  }
}
