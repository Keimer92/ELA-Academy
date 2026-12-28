import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';
import './app_icons.dart';

/// Contenedor base con el estilo de tarjeta de la app: superficie tonal de
/// Material 3 (`surfaceContainerLow`), radio 12 y un filo muy tenue, sin sombra.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.onTap,
    this.color,
    this.borderColor,
    this.elevated = true,
    this.clip = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final bool elevated;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = AppRadius.cardBorder;

    final decoration = BoxDecoration(
      color: color ??
          (elevated
              ? theme.colorScheme.surfaceContainerLow
              : theme.colorScheme.surface),
      borderRadius: radius,
      // Filo muy tenue: el fondo de la app y la superficie tonal son casi
      // iguales en claro, y sin él las tarjetas se perderían.
      border: Border.all(
        color: borderColor ??
            theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
      ),
      boxShadow: null,
    );

    Widget content = Padding(padding: padding, child: child);

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: content,
        ),
      );
    } else if (clip) {
      content = ClipRRect(borderRadius: radius, child: content);
    }

    return DecoratedBox(decoration: decoration, child: content);
  }
}

/// Tarjeta con cabecera (título, subtítulo, icono y acciones) y cuerpo.
///
/// Es la pieza que usan las páginas para agrupar secciones: filtros, tablas,
/// resúmenes, formularios. No impone layout al `child`.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.icon,
    this.actions = const [],
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.headerPadding,
    this.color,
    this.elevated = true,
  });

  final String? title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget> actions;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? headerPadding;
  final Color? color;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasHeader =
        title != null || subtitle != null || icon != null || trailing != null;

    return AppCard(
      color: color,
      elevated: elevated,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasHeader)
            Padding(
              padding: headerPadding ??
                  EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.lg,
                    AppSpace.md,
                    title == null && subtitle == null ? AppSpace.sm : AppSpace.md,
                  ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: AppRadius.inputBorder,
                      ),
                      child: AppIcon(
                        icon,
                        size: 19,
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title != null)
                          Text(
                            title!,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (subtitle != null) ...[
                          if (title != null) const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                  if (actions.isNotEmpty) ...[
                    const SizedBox(width: AppSpace.sm),
                    Wrap(spacing: AppSpace.sm, children: actions),
                  ],
                ],
              ),
            ),
          if (hasHeader)
            Divider(
              height: 1,
              thickness: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}
