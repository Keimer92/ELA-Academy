import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';
import './app_icons.dart';

/// Navigator raíz de la app: permite mostrar toasts desde lugares sin
/// `BuildContext` propio (p. ej. eventos de servicios) usando este contexto.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

enum _SnackTone { success, error, info, warning }

/// Notificaciones flotantes unificadas de la app.
///
/// Siempre reemplazan la anterior (`hideCurrentSnackBar`) para no encolar
/// avisos repetidos.
abstract final class AppSnack {
  static void success(BuildContext context, String message, {String? action, VoidCallback? onAction}) =>
      _show(context, message, _SnackTone.success, action: action, onAction: onAction);

  static void error(BuildContext context, String message, {String? action, VoidCallback? onAction}) =>
      _show(context, message, _SnackTone.error, action: action, onAction: onAction);

  static void info(BuildContext context, String message, {String? action, VoidCallback? onAction}) =>
      _show(context, message, _SnackTone.info, action: action, onAction: onAction);

  static void warning(BuildContext context, String message, {String? action, VoidCallback? onAction}) =>
      _show(context, message, _SnackTone.warning, action: action, onAction: onAction);

  static void _show(
    BuildContext context,
    String message,
    _SnackTone tone, {
    String? action,
    VoidCallback? onAction,
  }) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final (icon, accent) = switch (tone) {
      _SnackTone.success => (Icons.check_circle_rounded, colors.success),
      _SnackTone.error => (Icons.error_rounded, colors.danger),
      _SnackTone.info => (Icons.info_rounded, colors.info),
      _SnackTone.warning => (Icons.warning_amber_rounded, colors.warning),
    };

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: Duration(milliseconds: tone == _SnackTone.error ? 5000 : 3200),
          backgroundColor: theme.colorScheme.surfaceContainerHigh,
          content: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: AppIcon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          action: action == null
              ? null
              : SnackBarAction(
                  label: action,
                  textColor: accent,
                  onPressed: onAction ?? () {},
                ),
        ),
      );
  }
}
