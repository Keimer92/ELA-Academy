import 'package:material_ui/material_ui.dart';

import '../../services/logo_store.dart';
import 'app_tokens.dart';

/// Medidas y transparencias de la navegación lateral.
///
/// Todo lo que define el aspecto del rail de escritorio y del menú móvil vive
/// aquí: cambiar estos valores (o pasar otra instancia) ajusta la navegación
/// sin tocar el router ni las páginas.
@immutable
class AppNavStyle {
  const AppNavStyle({
    this.railWidth = 92,
    this.drawerWidth = 248,
    this.expandedItemHeight = 60,
    this.collapsedItemHeight = 46,
    this.iconSize = 21,
    this.labelFontSize = 9.5,
    this.labelSpacing = 3,
    this.itemSpacing = 2,
    this.showLabelsFromHeight = 700,
    this.activeGradientStart = 0.16,
    this.activeGradientEnd = 0.06,
    this.activeBorderAlpha = 0.22,
    this.tooltipWait = const Duration(milliseconds: 500),
  });

  /// Ancho del rail en escritorio.
  final double railWidth;

  /// Ancho del drawer en móvil.
  final double drawerWidth;

  /// Alto del ítem cuando la etiqueta es visible.
  final double expandedItemHeight;

  /// Alto del ítem cuando solo se muestra el icono.
  final double collapsedItemHeight;

  final double iconSize;
  final double labelFontSize;
  final double labelSpacing;
  final double itemSpacing;

  /// A partir de esta altura de ventana el rail muestra etiquetas.
  final double showLabelsFromHeight;

  /// Opacidad superior/inferior del degradado del ítem activo.
  final double activeGradientStart;
  final double activeGradientEnd;

  /// Opacidad del borde del ítem activo.
  final double activeBorderAlpha;

  final Duration tooltipWait;

  static const AppNavStyle standard = AppNavStyle();
}

/// Ítem del rail vertical de escritorio: icono (y etiqueta opcional) con
/// degradado tenue cuando está activo.
class AppRailItem extends StatelessWidget {
  const AppRailItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.showLabel,
    required this.onTap,
    this.style = AppNavStyle.standard,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;
  final AppNavStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Indicador de Material 3: pill `secondaryContainer` en el ítem activo.
    final fg = selected ? cs.onSecondaryContainer : cs.onSurfaceVariant;
    final labelFg = selected ? cs.onSurface : cs.onSurfaceVariant;

    final tile = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: style.itemSpacing,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.inputBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.inputBorder,
          child: AnimatedContainer(
            duration: AppDurations.fast,
            curve: Curves.easeOut,
            height: showLabel ? style.expandedItemHeight : style.collapsedItemHeight,
            decoration: BoxDecoration(
              borderRadius: AppRadius.inputBorder,
              color: selected ? cs.secondaryContainer : Colors.transparent,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: style.iconSize,
                  color: fg,
                ),
                if (showLabel) ...[
                  SizedBox(height: style.labelSpacing),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: style.labelFontSize,
                        height: 1.15,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: labelFg,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    // `Tooltip` exige `message` no nulo: si la etiqueta ya se ve, no se usa.
    if (showLabel) return tile;
    return Tooltip(
      message: label,
      waitDuration: style.tooltipWait,
      child: tile,
    );
  }
}

/// Ítem del menú lateral móvil (drawer).
class AppDrawerItem extends StatelessWidget {
  const AppDrawerItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = selected ? cs.primary : cs.onSurface;
    final radius = BorderRadius.circular(12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: AnimatedContainer(
            duration: AppDurations.fast,
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: 11,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: selected
                  ? LinearGradient(
                      colors: [
                        cs.primary.withValues(alpha: 0.16),
                        cs.primary.withValues(alpha: 0.06),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              border: selected
                  ? Border.all(color: cs.primary.withValues(alpha: 0.22))
                  : null,
            ),
            child: Row(
              children: [
                Icon(selected ? selectedIcon : icon, size: 20, color: fg),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.chevron_right_rounded, size: 17, color: cs.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Marca de la app (cuadrado redondeado con degradado y el icono escolar).
///
/// Es el único lugar donde se dibuja el logo del shell: rail, drawer y
/// cualquier cabecera que necesite la marca.
class AppBrandMark extends StatelessWidget {
  const AppBrandMark({
    super.key,
    this.size = 40,
    this.iconSize,
    this.radius,
    this.icon = Icons.school_rounded,
    this.withShadow = true,
  });

  final double size;
  final double? iconSize;
  final BorderRadius? radius;
  final IconData icon;
  final bool withShadow;

  Widget _defaultIcon() =>
      Icon(icon, color: Colors.white, size: iconSize ?? size * 0.55);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final br = radius ?? BorderRadius.circular(AppRadius.input);
    return ValueListenableBuilder<String?>(
      valueListenable: LogoStore.value,
      builder: (context, logo, _) {
        // Logo subido en Configuración; si no hay, el icono real de la app.
        final bytes = LogoStore.bytesOf(logo);
        return Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [cs.primary, cs.primary.withValues(alpha: 0.72)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: br,
            boxShadow: withShadow
                ? [
                    BoxShadow(
                      color: cs.primary.withValues(alpha: 0.30),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: bytes != null
              ? Image.memory(
                  bytes,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _defaultIcon(),
                )
              : Image.asset(
                  'assets/icons/English ELA Academy Icon.png',
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _defaultIcon(),
                ),
        );
      },
    );
  }
}
