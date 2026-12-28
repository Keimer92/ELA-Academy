import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';
import './app_icons.dart';

/// Tono semántico de una etiqueta o insignia.
enum AppTone { success, warning, info, danger, neutral, primary }

/// Insignia compacta para estados: "Activo", "Pendiente", "Vencido", etc.
///
/// Usa los colores semánticos de `AppColors` y se adapta a claro/oscuro.
class AppBadge extends StatelessWidget {
  const AppBadge(
    this.label, {
    super.key,
    this.tone = AppTone.neutral,
    this.icon,
    this.dense = false,
  });

  const AppBadge.success(this.label, {super.key, this.icon, this.dense = false})
      : tone = AppTone.success;

  const AppBadge.warning(this.label, {super.key, this.icon, this.dense = false})
      : tone = AppTone.warning;

  const AppBadge.info(this.label, {super.key, this.icon, this.dense = false})
      : tone = AppTone.info;

  const AppBadge.danger(this.label, {super.key, this.icon, this.dense = false})
      : tone = AppTone.danger;

  const AppBadge.neutral(this.label, {super.key, this.icon, this.dense = false})
      : tone = AppTone.neutral;

  final String label;
  final AppTone tone;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final (fg, bg) = switch (tone) {
      AppTone.success => (colors.success, colors.successSurface),
      AppTone.warning => (colors.warning, colors.warningSurface),
      AppTone.info => (colors.info, colors.infoSurface),
      AppTone.danger => (colors.danger, colors.dangerSurface),
      AppTone.neutral => (colors.neutral, colors.neutralSurface),
      AppTone.primary => (
          theme.colorScheme.primary,
          theme.colorScheme.primary.withValues(alpha: 0.12),
        ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? AppSpace.sm : 10,
        vertical: dense ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon, size: dense ? 11 : 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: (dense ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
                ?.copyWith(color: fg, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Chip de información "Etiqueta: valor" para metadatos en listas y fichas.
class AppInfoChip extends StatelessWidget {
  const AppInfoChip({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  });

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: AppRadius.inputBorder,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Píldora seleccionable (filtros, segmentos, etiquetas de un formulario).
class AppPill extends StatelessWidget {
  const AppPill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.tone = AppTone.primary,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final AppTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final accent = switch (tone) {
      AppTone.success => colors.success,
      AppTone.warning => colors.warning,
      AppTone.info => colors.info,
      AppTone.danger => colors.danger,
      AppTone.neutral => colors.neutral,
      AppTone.primary => theme.colorScheme.primary,
    };

    final fg = selected ? accent : theme.colorScheme.onSurfaceVariant;
    final bg = selected
        ? accent.withValues(alpha: 0.12)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45);

    final content = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: selected
              ? accent.withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon, size: 15, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: content,
      ),
    );
  }
}
