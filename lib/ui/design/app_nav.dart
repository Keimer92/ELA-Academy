import 'package:material_ui/material_ui.dart';

import '../../services/logo_store.dart';
import 'app_icons.dart';
import 'app_tokens.dart';
import 'sidebar_effect.dart';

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

/// Fondo del ítem activo, reutilizable para el indicador deslizante del rail.
class NavActiveIndicator extends StatelessWidget {
  const NavActiveIndicator({
    super.key,
    required this.style,
    required this.expanded,
    this.borderRadius,
  });

  final NavActiveStyle style;
  final bool expanded;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = borderRadius ?? AppRadius.inputBorder;
    switch (style) {
      case NavActiveStyle.classic:
        return DecoratedBox(
          decoration: BoxDecoration(
            color: cs.secondaryContainer,
            borderRadius: radius,
          ),
        );
      case NavActiveStyle.gradient:
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.primary, cs.tertiary],
            ),
            boxShadow: [
              BoxShadow(
                color: cs.primary.withValues(alpha: 0.28),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
        );
      case NavActiveStyle.card:
        return DecoratedBox(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: radius,
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.7),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
        );
      case NavActiveStyle.bar:
        return Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 4,
            height: expanded ? 34 : 24,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [cs.primary, cs.tertiary],
              ),
            ),
          ),
        );
      case NavActiveStyle.minimal:
      case NavActiveStyle.halo:
        return const SizedBox.shrink();
    }
  }
}

/// Ítem del rail vertical de escritorio: icono (y etiqueta opcional) con
/// el estilo de activo configurado.
class AppRailItem extends StatelessWidget {
  const AppRailItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.showLabel,
    required this.onTap,
    this.iconAsset,
    this.style = AppNavStyle.standard,
    this.activeStyle = NavActiveStyle.bar,
    this.showSurface = true,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String? iconAsset;
  final String label;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;
  final AppNavStyle style;
  final NavActiveStyle activeStyle;

  /// Si es `false`, el fondo del activo lo dibuja el indicador deslizante del
  /// rail; el ítem solo pinta el contenido.
  final bool showSurface;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final usesOwnSurface = showSurface &&
        (activeStyle == NavActiveStyle.classic ||
            activeStyle == NavActiveStyle.gradient ||
            activeStyle == NavActiveStyle.card);
    final fg = switch (activeStyle) {
      NavActiveStyle.classic =>
        selected ? cs.onSecondaryContainer : cs.onSurfaceVariant,
      NavActiveStyle.gradient =>
        selected ? cs.onPrimary : cs.onSurfaceVariant,
      NavActiveStyle.card ||
      NavActiveStyle.bar ||
      NavActiveStyle.minimal ||
      NavActiveStyle.halo =>
        selected ? cs.primary : cs.onSurfaceVariant,
    };
    final labelFg = switch (activeStyle) {
      NavActiveStyle.classic =>
        selected ? cs.onSurface : cs.onSurfaceVariant,
      NavActiveStyle.gradient =>
        selected ? cs.onPrimary : cs.onSurfaceVariant,
      NavActiveStyle.card => selected ? cs.onSurface : cs.onSurfaceVariant,
      NavActiveStyle.bar ||
      NavActiveStyle.minimal ||
      NavActiveStyle.halo =>
        selected ? cs.primary : cs.onSurfaceVariant,
    };

    final iconWidget = iconAsset != null
        ? ColorIconAsset(
            iconAsset!,
            size: style.iconSize + 4,
            opacity: selected ? 1 : 0.88,
          )
        : AppIcon(
            selected ? selectedIcon : icon,
            size: style.iconSize,
            color: fg,
          );

    Widget iconArea = iconWidget;
    if (activeStyle == NavActiveStyle.card && selected) {
      iconArea = SizedBox(
        width: style.iconSize,
        height: style.iconSize,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Positioned(
              left: -6,
              right: -6,
              top: -6,
              bottom: -6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary.withValues(alpha: 0.14),
                ),
              ),
            ),
            iconWidget,
          ],
        ),
      );
    } else if (activeStyle == NavActiveStyle.halo && selected) {
      iconArea = SizedBox(
        width: style.iconSize,
        height: style.iconSize,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Positioned(
              left: -11,
              right: -11,
              top: -11,
              bottom: -11,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      cs.primary.withValues(alpha: 0.32),
                      cs.primary.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            iconWidget,
          ],
        ),
      );
    }

    final content = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        iconArea,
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
        if (activeStyle == NavActiveStyle.minimal && selected) ...[
          const SizedBox(height: 3),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.primary,
            ),
          ),
        ],
      ],
    );

    final itemHeight =
        showLabel ? style.expandedItemHeight : style.collapsedItemHeight;

    Widget inner = SizedBox(height: itemHeight, child: content);
    if (activeStyle == NavActiveStyle.bar &&
        showSurface &&
        selected) {
      inner = Stack(
        children: [
          Positioned.fill(
            child: NavActiveIndicator(
              style: NavActiveStyle.bar,
              expanded: showLabel,
            ),
          ),
          inner,
        ],
      );
    }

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
            height: itemHeight,
            decoration: usesOwnSurface
                ? BoxDecoration(
                    borderRadius: AppRadius.inputBorder,
                    color: selected && activeStyle == NavActiveStyle.classic
                        ? cs.secondaryContainer
                        : selected && activeStyle == NavActiveStyle.card
                            ? cs.surfaceContainerHigh
                            : null,
                    gradient: selected && activeStyle == NavActiveStyle.gradient
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [cs.primary, cs.tertiary],
                          )
                        : null,
                    border: selected && activeStyle == NavActiveStyle.card
                        ? Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.7),
                          )
                        : null,
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: activeStyle == NavActiveStyle.gradient
                                  ? cs.primary.withValues(alpha: 0.28)
                                  : Colors.black.withValues(alpha: 0.10),
                              blurRadius: activeStyle == NavActiveStyle.gradient
                                  ? 12
                                  : 10,
                              offset: Offset(
                                0,
                                activeStyle == NavActiveStyle.gradient ? 4 : 3,
                              ),
                            ),
                          ]
                        : null,
                  )
                : null,
            child: content,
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
    this.iconAsset,
    this.activeStyle = NavActiveStyle.bar,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String? iconAsset;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final NavActiveStyle activeStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = switch (activeStyle) {
      NavActiveStyle.classic =>
        selected ? cs.primary : cs.onSurface,
      NavActiveStyle.gradient =>
        selected ? cs.onPrimary : cs.onSurface,
      _ => selected ? cs.primary : cs.onSurface,
    };
    final radius = BorderRadius.circular(12);

    final iconWidget = iconAsset != null
        ? ColorIconAsset(
            iconAsset!,
            size: 24,
            opacity: selected ? 1 : 0.88,
          )
        : AppIcon(selected ? selectedIcon : icon, size: 20, color: fg);
    Widget leading = iconWidget;
    if (activeStyle == NavActiveStyle.card && selected) {
      leading = Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: cs.primary.withValues(alpha: 0.14),
        ),
        child: iconWidget,
      );
    } else if (activeStyle == NavActiveStyle.halo && selected) {
      leading = Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              cs.primary.withValues(alpha: 0.32),
              cs.primary.withValues(alpha: 0),
            ],
          ),
        ),
        child: iconWidget,
      );
    }

    final row = Row(
      children: [
        leading,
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
        if (selected && activeStyle == NavActiveStyle.classic)
          AppIcon(Icons.chevron_right_rounded, size: 17, color: cs.primary),
        if (selected && activeStyle == NavActiveStyle.minimal)
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.primary,
            ),
          ),
      ],
    );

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
            padding: EdgeInsets.fromLTRB(
              activeStyle == NavActiveStyle.bar ? AppSpace.sm : AppSpace.md,
              activeStyle == NavActiveStyle.card && selected ? 6 : 11,
              AppSpace.md,
              activeStyle == NavActiveStyle.card && selected ? 6 : 11,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              color: selected && activeStyle == NavActiveStyle.classic
                  ? cs.secondaryContainer
                  : selected && activeStyle == NavActiveStyle.card
                      ? cs.surfaceContainerHigh
                      : null,
              gradient: selected && activeStyle == NavActiveStyle.gradient
                  ? LinearGradient(
                      colors: [cs.primary, cs.tertiary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              border: selected && activeStyle == NavActiveStyle.card
                  ? Border.all(color: cs.outlineVariant.withValues(alpha: 0.7))
                  : null,
              boxShadow: selected && activeStyle == NavActiveStyle.gradient
                  ? [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : selected && activeStyle == NavActiveStyle.card
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.10),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
            ),
            child: activeStyle == NavActiveStyle.bar && selected
                ? Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 2,
                        bottom: 2,
                        child: Container(
                          width: 3.5,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [cs.primary, cs.tertiary],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpace.sm),
                        child: row,
                      ),
                    ],
                  )
                : row,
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
      AppIcon(icon, color: Colors.white, size: iconSize ?? size * 0.55);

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
