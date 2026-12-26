import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';

/// Puntos de corte compartidos para que el comportamiento móvil sea idéntico
/// en todas las páginas.
abstract final class AppBreakpoints {
  /// Teléfono: por debajo de este ancho se usa el layout móvil.
  static const double phone = 600;

  /// Escritorio compacto (tablets y ventanas angostas).
  static const double compact = 1180;
}

/// Medidas de controles según la plataforma.
///
/// En Android todo va un poco más bajo para ahorrar alto de pantalla, pero el
/// valor es único para que botones, desplegables y pills midan lo mismo en
/// todas las páginas.
abstract final class AppControlMetrics {
  static bool get compact =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Alto de controles en rejilla (desplegables y botones).
  static double get controlHeight => compact ? 42 : 44;

  /// Alto de pills y pestañas del panel.
  static double get pillHeight => compact ? 36 : 40;
}

/// Ancho suficiente para que un desplegable muestre completa su opción más
/// larga (texto + padding del InputDecoration + icono de flecha). Un
/// `DropdownButtonFormField` siempre necesita un ancho finito: en `Wrap`/`Row`
/// sin ancho fijo se envuelve en `SizedBox(width: appDropdownWidth(...))` con
/// `isExpanded: true` en vez de dejar la restricción sin acotar.
double appDropdownWidth(
  BuildContext context,
  Iterable<String> labels, {
  TextStyle? style,
  double extra = 64,
}) {
  final effectiveStyle = style ??
      Theme.of(context).textTheme.bodyMedium ??
      const TextStyle(fontSize: 14);
  final textScaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  var maxWidth = 0.0;
  for (final label in labels) {
    if (label.isEmpty) continue;
    final painter = TextPainter(
      text: TextSpan(text: label, style: effectiveStyle),
      textDirection: direction,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    if (painter.width > maxWidth) maxWidth = painter.width;
    painter.dispose();
  }
  return maxWidth + extra;
}

/// Rejilla de controles de igual ancho: [columns] por fila.
///
/// - Cada hijo recibe `Expanded`, así que todos miden lo mismo.
/// - [fillLast]: si la última fila queda incompleta, el último control se
///   estira para ocupar el resto del ancho (útil para la acción primaria).
/// - [itemHeight]: fija la altura de cada control para que desplegables y
///   botones queden alineados.
class AppControlGrid extends StatelessWidget {
  const AppControlGrid({
    super.key,
    required this.children,
    this.columns = 2,
    this.spacing = AppSpace.sm,
    this.runSpacing = AppSpace.sm,
    this.fillLast = true,
    this.itemHeight,
  });

  final List<Widget> children;
  final int columns;
  final double spacing;
  final double runSpacing;
  final bool fillLast;
  final double? itemHeight;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final cols = columns < 1 ? 1 : columns;
    final rows = <Widget>[];
    // En Android se acota la altura para que todos los controles midan igual.
    final height = itemHeight == null
        ? null
        : (AppControlMetrics.compact && itemHeight! > AppControlMetrics.controlHeight
            ? AppControlMetrics.controlHeight
            : itemHeight);

    for (var start = 0; start < children.length; start += cols) {
      final end = (start + cols) > children.length ? children.length : start + cols;
      final rowChildren = children.sublist(start, end);
      final isLastRow = end >= children.length;
      final cells = <Widget>[];

      for (var j = 0; j < rowChildren.length; j++) {
        final isLoneLast = isLastRow &&
            fillLast &&
            rowChildren.length < cols &&
            j == rowChildren.length - 1;
        // El último control de una fila incompleta absorbe las columnas que
        // faltan para que no quede un hueco a la derecha.
        final flex = isLoneLast ? cols - rowChildren.length + 1 : 1;
        var child = rowChildren[j];
        if (height != null) {
          child = SizedBox(height: height, child: child);
        }
        cells.add(Expanded(flex: flex, child: child));
        if (j != rowChildren.length - 1) {
          cells.add(SizedBox(width: spacing));
        }
      }

      rows.add(Row(crossAxisAlignment: CrossAxisAlignment.center, children: cells));
    }

    final column = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      column.add(rows[i]);
      if (i != rows.length - 1) column.add(SizedBox(height: runSpacing));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: column,
    );
  }
}

/// Una sola fila de controles de igual ancho.
class AppControlRow extends StatelessWidget {
  const AppControlRow({
    super.key,
    required this.children,
    this.spacing = AppSpace.sm,
    this.itemHeight,
  });

  final List<Widget> children;
  final double spacing;
  final double? itemHeight;

  @override
  Widget build(BuildContext context) {
    return AppControlGrid(
      columns: children.isEmpty ? 1 : children.length,
      spacing: spacing,
      fillLast: false,
      itemHeight: itemHeight,
      children: children,
    );
  }
}

/// Desplegable con etiqueta que imita a `DropdownButtonFormField`, pero permite
/// abrir el menú con un ancho propio (`menuWidth`) distinto al del botón: así el
/// botón puede truncar el valor seleccionado (p. ej. en una fila angosta de
/// móvil) mientras que el menú muestra el texto completo de cada opción.
class AppDropdownField<T> extends StatefulWidget {
  const AppDropdownField({
    super.key,
    required this.value,
    required this.label,
    required this.items,
    required this.onChanged,
    this.menuWidth,
    this.decoration,
  });

  final T? value;
  final String label;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final double? menuWidth;
  final InputDecoration? decoration;

  @override
  State<AppDropdownField<T>> createState() => _AppDropdownFieldState<T>();
}

class _AppDropdownFieldState<T> extends State<AppDropdownField<T>> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'AppDropdownField');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  /// Abre el menú del `DropdownButton` interno invocando su acción de
  /// activación. Se usa desde el `GestureDetector` que cubre todo el campo:
  /// el `InkWell` del `DropdownButton` solo ocupa el área del texto (dentro
  /// del padding del `InputDecorator`), por lo que en escritorio había que
  /// pulsar exactamente sobre el nombre para desplegarlo.
  void _openMenu() {
    if (widget.onChanged == null) return;
    final ctx = _focusNode.context;
    if (ctx == null) return;
    Actions.maybeInvoke(ctx, const ActivateIntent());
  }

  @override
  Widget build(BuildContext context) {
    final labels = <String>[
      for (final item in widget.items)
        if (item.child is Text) (item.child as Text).data ?? '',
    ];
    final deco = (widget.decoration ??
            InputDecoration(
              labelText: widget.label,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              isDense: true,
            ))
        .copyWith(enabled: widget.onChanged != null);
    final enabled = widget.onChanged != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? _openMenu : null,
      child: InputDecorator(
        decoration: deco,
        isEmpty: false,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            focusNode: _focusNode,
            value: widget.value,
            isExpanded: true,
            isDense: true,
            items: widget.items,
            onChanged: widget.onChanged,
            menuWidth: widget.menuWidth,
            selectedItemBuilder: (context) => [
              for (final l in labels)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Columna de controles a ancho completo.
class AppControlStack extends StatelessWidget {
  const AppControlStack({
    super.key,
    required this.children,
    this.spacing = AppSpace.sm,
  });

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final column = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      column.add(children[i]);
      if (i != children.length - 1) column.add(SizedBox(height: spacing));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: column,
    );
  }
}
