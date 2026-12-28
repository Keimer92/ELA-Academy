import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_tokens.dart';
import './app_icons.dart';

/// Marco visual de cualquier diálogo de la app.
///
/// Usa la misma card moderna en todas las plataformas (escritorio y móvil):
/// `Dialog` transparente, card con radio 24, cabecera con degradado, cuerpo
/// desplazable y acciones abajo. En pantallas pequeñas se mantiene como card
/// centrada para que Android y escritorio se vean igual.
class AppDialogFrame extends StatelessWidget {
  const AppDialogFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.maxWidth = 460,
    this.content,
    this.actions = const [],
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final double maxWidth;
  final Widget? content;
  final List<Widget> actions;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // Todos los diálogos usan el acento activo de la app (colorScheme.primary);
    // `destructive` solo marca la acción de confirmar como peligrosa.
    final accent = cs.primary;
    final headerEnd = Color.lerp(accent, cs.tertiary, 0.35) ?? accent;
    final foreground = cs.onPrimary;

    final header = Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accent, headerEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(13),
              ),
              child: AppIcon(icon, size: 21, color: foreground),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: foreground.withValues(alpha: 0.82),
                    ),
                  ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final frame = Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                if (content != null)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                      child: content,
                    ),
                  ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      content == null ? 18 : 14,
                      20,
                      20,
                    ),
                    child: _buildActions(actions),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    // Atajos comunes a todos los diálogos: Enter ejecuta la acción principal
    // y Escape cancela. Envolver el marco aquí evita repetirlo en cada modal.
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          // Los diálogos no descartables (activación, importaciones en curso)
          // tampoco se cierran con Escape.
          final route = ModalRoute.of(context);
          if (route != null && !route.barrierDismissible) {
            return KeyEventResult.handled;
          }
          closeAppDialog(context);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) {
          final action = _primaryAction(context);
          if (action != null) {
            action();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: frame,
    );
  }

  /// Con dos acciones se reparten en fila (la principal con más espacio); con
  /// una sola ocupa todo el ancho y con más de dos se apilan.
  static Widget _buildActions(List<Widget> actions) {
    if (actions.length == 1) {
      return SizedBox(width: double.infinity, child: actions.first);
    }
    if (actions.length == 2) {
      return Row(
        children: [
          Expanded(child: actions[0]),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: actions[1]),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < actions.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: actions[i],
          ),
      ],
    );
  }

  /// Último `FilledButton` habilitado del diálogo (el botón de confirmar por
  /// convención); si no hay, el primer botón habilitado.
  static VoidCallback? _primaryAction(BuildContext context) {
    VoidCallback? filled;
    VoidCallback? first;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is ButtonStyleButton && widget.onPressed != null) {
        first ??= widget.onPressed;
        if (widget is FilledButton) filled = widget.onPressed;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return filled ?? first;
  }
}

/// Diálogo estándar de la app.
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  IconData? icon,
  double maxWidth = 460,
  Widget? content,
  List<Widget> actions = const [],
  bool destructive = false,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (_) => AppDialogFrame(
      title: title,
      subtitle: subtitle,
      icon: icon,
      maxWidth: maxWidth,
      content: content,
      actions: actions,
      destructive: destructive,
    ),
  );
}

/// Cierra el diálogo abierto devolviendo [result].
///
/// Los diálogos se montan en el Navigator **raíz** (`showDialog` usa
/// `useRootNavigator: true`), pero el `context` de una página vive dentro del
/// Navigator anidado de GoRouter, que solo contiene esa página. Hacer
/// `Navigator.of(context).pop()` con ese contexto saca la página del stack y
/// GoRouter lanza «You have popped the last page off of the stack».
///
/// Usa siempre este helper (o el `context` del builder del diálogo) en las
/// acciones que se construyen desde la página.
void closeAppDialog<T>(BuildContext context, [T? result]) {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (!navigator.canPop()) return;
  navigator.pop(result);
}

/// Diálogo con formulario: valida, muestra estado de guardado y error.
///
/// Devuelve `true` si `onSave` terminó bien y el diálogo se cerró.
Future<bool?> showAppFormDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  IconData? icon,
  required GlobalKey<FormState> formKey,
  required WidgetBuilder contentBuilder,
  required Future<bool> Function() onSave,
  String saveLabel = 'Guardar',
  String cancelLabel = 'Cancelar',
  double maxWidth = 480,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _AppFormDialog(
      title: title,
      subtitle: subtitle,
      icon: icon,
      maxWidth: maxWidth,
      formKey: formKey,
      contentBuilder: contentBuilder,
      onSave: onSave,
      saveLabel: saveLabel,
      cancelLabel: cancelLabel,
    ),
  );
}

class _AppFormDialog extends StatefulWidget {
  const _AppFormDialog({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.maxWidth,
    required this.formKey,
    required this.contentBuilder,
    required this.onSave,
    required this.saveLabel,
    required this.cancelLabel,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final double maxWidth;
  final GlobalKey<FormState> formKey;
  final WidgetBuilder contentBuilder;
  final Future<bool> Function() onSave;
  final String saveLabel;
  final String cancelLabel;

  @override
  State<_AppFormDialog> createState() => _AppFormDialogState();
}

class _AppFormDialogState extends State<_AppFormDialog> {
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!(widget.formKey.currentState?.validate() ?? true)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ok = await widget.onSave();
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _saving = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Form(
          key: widget.formKey,
          child: widget.contentBuilder(context),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: colors.dangerSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(Icons.error_outline, size: 18, color: colors.danger),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    return AppDialogFrame(
      title: widget.title,
      subtitle: widget.subtitle,
      icon: widget.icon,
      maxWidth: widget.maxWidth,
      content: body,
      actions: [
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.saveLabel),
        ),
      ],
    );
  }
}
