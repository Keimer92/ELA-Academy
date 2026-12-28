import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../design/app_icons.dart';

/// Simulador de densidad para probar el layout en Android sin cambiar de
/// dispositivo.
///
/// Renderiza la app con un ancho lógico menor (dp) y la escala para llenar la
/// pantalla real. Así los `MediaQuery.size` y los `LayoutBuilder` de las
/// páginas ven el ancho simulado y los breakpoints/overflow se comportan como
/// en un teléfono más angosto.
///
/// Solo se activa en builds debug sobre Android; en cualquier otro caso
/// devuelve el child intacto y no dibuja nada.
class DebugDensityOverlay extends StatefulWidget {
  const DebugDensityOverlay({super.key, required this.child});

  final Widget child;

  static bool get isAvailable => kDebugMode && !kIsWeb && Platform.isAndroid;

  @override
  State<DebugDensityOverlay> createState() => _DebugDensityOverlayState();
}

class _DebugDensityOverlayState extends State<DebugDensityOverlay> {
  static const List<({double width, String label})> _presets = [
    (width: 320, label: '320 dp · muy angosto'),
    (width: 360, label: '360 dp · teléfono común'),
    (width: 384, label: '384 dp · 1080p'),
    (width: 411, label: '411 dp · Pixel'),
    (width: 432, label: '432 dp · grande'),
    (width: 480, label: '480 dp · phablet'),
    (width: 600, label: '600 dp · tablet'),
  ];

  /// Ancho lógico simulado; `null` = tamaño real del dispositivo.
  double? _simulatedWidth;
  bool _open = false;

  void _select(double? width) {
    setState(() {
      _simulatedWidth = width;
      _open = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!DebugDensityOverlay.isAvailable) return widget.child;

    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final real = media.size;
    final simWidth = _simulatedWidth;
    // La barra de navegación del sistema queda fuera del área tocable: el chip
    // y su popover se suben por encima de ella.
    final bottomInset = media.padding.bottom;

    final chip = Positioned(
      left: 6,
      bottom: 6 + bottomInset,
      child: _chip(theme),
    );

    // El árbol es siempre el mismo (con o sin simulación): cambiar de preset
    // no debe desmontar la app ni perder su estado (página, scroll, filtros).
    final scale = simWidth == null ? 1.0 : real.width / simWidth;
    final simSize = simWidth == null ? real : Size(simWidth, real.height / scale);
    final content = Transform.scale(
      scale: scale,
      alignment: Alignment.topLeft,
      child: MediaQuery(
        // Los insets del sistema se dividen por la escala: así el `SafeArea`
        // del contenido deja el mismo hueco físico que en el dispositivo real.
        data: simWidth == null
            ? media
            : media.copyWith(
                size: simSize,
                padding: media.padding / scale,
                viewPadding: media.viewPadding / scale,
                viewInsets: media.viewInsets / scale,
              ),
        child: SizedBox.fromSize(size: simSize, child: widget.child),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: ClipRect(
            // `OverflowBox` deja que el lienzo simulado (más alto que la
            // pantalla en dp) se dibuje escalado sin lanzar el aviso de
            // overflow de `UnconstrainedBox`.
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              minHeight: 0,
              maxHeight: double.infinity,
              child: content,
            ),
          ),
        ),
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = false),
            ),
          ),
        if (_open) _popover(theme, real.width, bottomInset),
        chip,
      ],
    );
  }

  Widget _chip(ThemeData theme) {
    final active = _simulatedWidth != null;
    final cs = theme.colorScheme;
    final background =
        active ? cs.primary : cs.inverseSurface.withValues(alpha: 0.75);
    final foreground = active ? cs.onPrimary : cs.onInverseSurface;

    return Material(
      color: background,
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Icons.straighten, size: 14, color: foreground),
              const SizedBox(width: 6),
              Text(
                active ? '${_simulatedWidth!.round()} dp' : 'DPI',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _popover(ThemeData theme, double realWidth, double bottomInset) {
    final cs = theme.colorScheme;
    return Positioned(
      left: 6,
      bottom: 52 + bottomInset,
      child: Material(
        elevation: 12,
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 232,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(Icons.straighten, size: 15, color: cs.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Simular densidad',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Real: ${realWidth.round()} dp',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: theme.dividerColor),
              _option(theme, 'Sin simular', null),
              for (final p in _presets) _option(theme, p.label, p.width),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(ThemeData theme, String label, double? width) {
    final cs = theme.colorScheme;
    final selected = _simulatedWidth == width;
    return InkWell(
      onTap: () => _select(width),
      child: Container(
        color: selected ? cs.primary.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            AppIcon(
              selected ? Icons.check_circle : Icons.smartphone,
              size: 16,
              color: selected ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
