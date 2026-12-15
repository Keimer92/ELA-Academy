import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_tokens.dart';

/// A partir de este ancho los diálogos se muestran como ventana centrada.
/// Por debajo se abren a pantalla completa, como en iOS/macOS.
const double kAppDialogBreakpoint = 600;

/// Marco visual de cualquier diálogo de la app.
///
/// - Escritorio: `Dialog` con radio 20, ancho fijo y contenido flexible.
/// - Móvil (< 600 px): página completa con `AppBar` y acciones abajo.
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
    final colors = AppColors.of(context);
    final accent = destructive ? colors.danger : theme.colorScheme.primary;
    final compact = MediaQuery.sizeOf(context).width < kAppDialogBreakpoint;

    final Widget frame;
    if (compact) {
      frame = Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          body: content == null
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.md,
                    AppSpace.lg,
                    AppSpace.xl,
                  ),
                  child: content,
                ),
          bottomNavigationBar: actions.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg,
                      AppSpace.sm,
                      AppSpace.lg,
                      AppSpace.lg,
                    ),
                    // Con dos acciones caben en fila; con más se apilan a ancho
                    // completo, como en las hojas de iOS.
                    child: actions.length > 2
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < actions.length; i++)
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: i == 0 ? 0 : AppSpace.sm,
                                  ),
                                  child: actions[i],
                                ),
                            ],
                          )
                        : Row(
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) const SizedBox(width: AppSpace.sm),
                                Expanded(child: actions[i]),
                              ],
                            ],
                          ),
                  ),
                ),
        ),
      );
    } else {
      // `AlertDialog` envuelve su contenido en `IntrinsicWidth`, y un viewport
      // (ListView/GridView) no puede devolver dimensiones intrínsecas. Por eso
      // el marco de escritorio se construye con `Dialog` y ancho fijo.
      frame = Dialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.dialogBorder),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth + 48,
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: SizedBox(
            width: maxWidth + 48,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    24,
                    24,
                    subtitle == null ? 12 : 4,
                  ),
                  child: _DialogHeader(
                    title: title,
                    subtitle: subtitle,
                    icon: icon,
                    accent: accent,
                  ),
                ),
                if (content != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: content,
                    ),
                  ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      overflowSpacing: 8,
                      children: actions,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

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

class _DialogHeader extends StatelessWidget {
  const _DialogHeader({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    if (icon == null) return text;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: AppRadius.inputBorder,
          ),
          child: Icon(icon, size: 21, color: accent),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(child: text),
      ],
    );
  }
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
                Icon(Icons.error_outline, size: 18, color: colors.danger),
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
