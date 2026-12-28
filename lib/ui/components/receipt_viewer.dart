import 'package:material_ui/material_ui.dart';
import '../design/app_icons.dart';

/// Visor de recibo como card modal (escritorio y Android). Mantiene la firma
/// `showReceiptViewer<T>(context, {title, receipt, actions})`.
Future<T?> showReceiptViewer<T>(
  BuildContext context, {
  required String title,
  required Widget receipt,
  Widget Function(BuildContext ctx, StateSetter setState)? actions,
  String eyebrow = 'RECIBO DE PAGO',
  String hint = 'Pellizca para ampliar',
}) {
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => _ReceiptViewerDialog(
        title: title,
        receipt: receipt,
        actions: actions?.call(ctx, setState),
        eyebrow: eyebrow,
        hint: hint,
      ),
    ),
  );
}

class _ReceiptViewerDialog extends StatelessWidget {
  final String title;
  final Widget receipt;
  final Widget? actions;
  final String eyebrow;
  final String hint;

  const _ReceiptViewerDialog({
    required this.title,
    required this.receipt,
    this.actions,
    required this.eyebrow,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.42) ?? cs.primary;

    final header = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primary, headerEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -36,
            top: -46,
            child: IgnorePointer(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.onPrimary.withValues(alpha: 0.08),
                ),
              ),
            ),
          ),
          Positioned(
            right: 52,
            bottom: -58,
            child: IgnorePointer(
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.onPrimary.withValues(alpha: 0.06),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: cs.onPrimary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: cs.onPrimary.withValues(alpha: 0.24),
                        ),
                      ),
                      child: AppIcon(Icons.receipt_long_rounded,
                          size: 22, color: cs.onPrimary),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            eyebrow,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: cs.onPrimary.withValues(alpha: 0.82),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: cs.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: cs.onPrimary.withValues(alpha: 0.14),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).maybePop(),
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: AppIcon(Icons.close_rounded,
                              size: 19, color: cs.onPrimary),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: cs.onPrimary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIcon(Icons.zoom_in_rounded,
                              size: 14, color: cs.onPrimary),
                          const SizedBox(width: 5),
                          Text(
                            hint,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final body = Container(
      color: isDark ? cs.surfaceContainerLow : cs.surfaceContainerLowest,
      child: Stack(
        children: [
          Positioned(
            left: -70,
            top: -60,
            child: IgnorePointer(
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary.withValues(alpha: isDark ? 0.10 : 0.06),
                ),
              ),
            ),
          ),
          Positioned(
            right: -80,
            bottom: -70,
            child: IgnorePointer(
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.tertiary.withValues(alpha: isDark ? 0.10 : 0.06),
                ),
              ),
            ),
          ),
          InteractiveViewer(
            minScale: 0.6,
            maxScale: 6,
            boundaryMargin: const EdgeInsets.all(80),
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    24, 22, 24, actions == null ? 24 : 14),
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: isDark ? cs.surfaceContainerHigh : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.55),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.50 : 0.18),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: receipt,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.24),
                blurRadius: 38,
                offset: const Offset(0, 16),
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
                Flexible(child: body),
                if (actions != null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      border: Border(
                        top: BorderSide(
                          color: cs.outlineVariant.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    child: actions!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
