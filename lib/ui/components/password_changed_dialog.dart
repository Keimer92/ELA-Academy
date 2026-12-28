import 'package:material_ui/material_ui.dart';

import '../design/app_dialog.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Modal informativo cuando una contraseña se cambió correctamente. Sigue el
/// marco visual común de los diálogos de la app (mismo estilo que el modal
/// de «Ya tienes la última versión»).
Future<void> showPasswordChangedDialog(
  BuildContext context, {
  String? accountName,
  String message = 'La nueva contraseña ya está vigente.',
}) {
  final colors = AppColors.of(context);
  final theme = Theme.of(context);
  final name = (accountName ?? '').trim();
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => AppDialogFrame(
      title: 'Contraseña actualizada',
      subtitle: 'Seguridad',
      icon: Icons.lock_reset_rounded,
      maxWidth: 420,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: colors.successSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Row(
              children: [
                AppIcon(
                  Icons.check_circle_rounded,
                  color: colors.success,
                  size: 28,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name.isEmpty
                            ? 'Contraseña actualizada'
                            : 'Contraseña de "$name" actualizada',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Los cambios ya están vigentes',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => closeAppDialog(dialogCtx),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
}
