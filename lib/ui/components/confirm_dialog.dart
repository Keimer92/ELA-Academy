import 'package:material_ui/material_ui.dart';

import '../design/app_dialog.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Diálogo de confirmación de la app.
///
/// Admite `onConfirm` asíncrono: mientras corre, el botón queda bloqueado y,
/// si lanza, el error se muestra dentro del propio diálogo sin cerrarlo.
class ConfirmDialog extends StatefulWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.confirmText = 'Eliminar',
    this.cancelText = 'Cancelar',
    this.isDestructive = true,
    this.icon,
    this.onConfirm,
  });

  final String title;
  final String? message;
  final Widget? content;
  final String confirmText;
  final String cancelText;
  final bool isDestructive;
  final IconData? icon;
  final Future<bool> Function()? onConfirm;

  /// Devuelve `true` si el usuario confirmó y `onConfirm` terminó bien.
  static Future<bool?> show(
    BuildContext context, {
    required String title,
    String? message,
    Widget? content,
    String confirmText = 'Eliminar',
    String cancelText = 'Cancelar',
    bool isDestructive = true,
    IconData? icon,
    Future<bool> Function()? onConfirm,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: title,
        message: message,
        content: content,
        confirmText: confirmText,
        cancelText: cancelText,
        isDestructive: isDestructive,
        icon: icon,
        onConfirm: onConfirm,
      ),
    );
  }

  @override
  State<ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<ConfirmDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await (widget.onConfirm?.call() ?? Future.value(true));
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _busy = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    return AppDialogFrame(
      title: widget.title,
      icon: widget.icon ??
          (widget.isDestructive ? Icons.delete_outline_rounded : Icons.help_outline_rounded),
      destructive: widget.isDestructive,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.message != null)
            Text(
              widget.message!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          if (widget.content != null) ...[
            if (widget.message != null) const SizedBox(height: AppSpace.lg),
            widget.content!,
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.md),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              decoration: BoxDecoration(
                color: colors.dangerSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.danger.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.danger.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: AppIcon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: colors.danger,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(widget.cancelText),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          style: widget.isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                )
              : null,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.confirmText),
        ),
      ],
    );
  }
}
