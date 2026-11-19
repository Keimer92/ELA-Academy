import 'package:flutter/material.dart';

import '../../services/activation_service.dart';

class ActivationDialog extends StatefulWidget {
  const ActivationDialog({super.key});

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
    setState(() { _loading = true; _error = null; });
    try {
      final ok = await activateWithKey(_keyCtrl.text);
      if (ok && mounted) {
        Navigator.of(context).pop(true);
      } else if (mounted) {
        setState(() => _error = 'Clave de activación incorrecta');
      }
    } catch (e) {
      setState(() => _error = 'Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.vpn_key, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          const Text('Activar Licencia'),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ingresa la clave de activación para continuar usando ELA Academy.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _keyCtrl,
              decoration: const InputDecoration(
                labelText: 'Clave de activación',
                prefixIcon: Icon(Icons.vpn_key_outlined),
              ),
              autofocus: true,
              onSubmitted: (_) => _activate(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Salir'),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _activate,
          child: _loading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Activar'),
        ),
      ],
    );
  }
}
