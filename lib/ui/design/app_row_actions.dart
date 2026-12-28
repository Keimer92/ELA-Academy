import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';
import './app_icons.dart';

/// Acción individual de fila: icono + tooltip + callback.
class AppRowAction {
  const AppRowAction({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.tone,
    this.isDestructive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Color explícito del icono; si es null se usa el del tema.
  final Color? tone;
  final bool isDestructive;
}

/// Grupo de acciones compactas para el final de una fila o tarjeta.
///
/// Muestra hasta [maxInline] iconos y el resto dentro de un menú "más".
class AppRowActions extends StatelessWidget {
  const AppRowActions({
    super.key,
    required this.actions,
    this.maxInline = 3,
    this.spacing = 2,
  });

  final List<AppRowAction> actions;
  final int maxInline;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    Color resolve(AppRowAction a) =>
        a.tone ?? (a.isDestructive ? colors.danger : theme.colorScheme.onSurfaceVariant);

    final inline = actions.length <= maxInline + 1
        ? actions
        : actions.sublist(0, maxInline);
    final overflow = actions.length > maxInline + 1
        ? actions.sublist(maxInline)
        : const <AppRowAction>[];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in inline)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: spacing / 2),
            child: IconButton(
              onPressed: a.onPressed,
              icon: AppIcon(a.icon, size: 19),
              color: resolve(a),
              tooltip: a.tooltip,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                minimumSize: const Size(32, 32),
                padding: const EdgeInsets.all(6),
              ),
            ),
          ),
        if (overflow.isNotEmpty)
          PopupMenuButton<int>(
            tooltip: 'Más acciones',
            icon: AppIcon(
              Icons.more_horiz_rounded,
              size: 19,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            iconSize: 19,
            onSelected: (i) => overflow[i].onPressed?.call(),
            itemBuilder: (_) => [
              for (var i = 0; i < overflow.length; i++)
                PopupMenuItem<int>(
                  value: i,
                  child: Row(
                    children: [
                      AppIcon(overflow[i].icon, size: 18, color: resolve(overflow[i])),
                      const SizedBox(width: AppSpace.md),
                      Text(overflow[i].tooltip),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
