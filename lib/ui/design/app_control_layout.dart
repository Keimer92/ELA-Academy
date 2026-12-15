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
