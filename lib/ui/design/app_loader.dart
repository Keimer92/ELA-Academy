import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';

/// Indicador de carga centrado con etiqueta opcional.
class AppLoader extends StatelessWidget {
  const AppLoader({super.key, this.label, this.size = 26, this.padding});

  final String? label;
  final double size;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: padding ?? const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            if (label != null) ...[
              const SizedBox(height: AppSpace.md),
              Text(
                label!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Spinner del tamaño de un icono, para usar dentro de botones.
class AppButtonLoader extends StatelessWidget {
  const AppButtonLoader({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color ?? DefaultTextStyle.of(context).style.color,
      ),
    );
  }
}
