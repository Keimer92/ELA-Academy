import 'package:material_ui/material_ui.dart';
import '../design/app_icons.dart';

class SearchOverlayButton extends StatefulWidget {
  const SearchOverlayButton({
    super.key,
    required this.hintText,
    required this.onChanged,
    this.initialQuery = '',
    this.size = 40,
  });

  final String hintText;
  final ValueChanged<String> onChanged;
  final String initialQuery;
  final double size;

  @override
  State<SearchOverlayButton> createState() => _SearchOverlayButtonState();
}

class _SearchOverlayButtonState extends State<SearchOverlayButton> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialQuery);
  final FocusNode _focus = FocusNode();
  OverlayEntry? _entry;

  @override
  void dispose() {
    _removeOverlay();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _removeOverlay() {
    _entry?.remove();
    _entry = null;
  }

  void _close() {
    _focus.unfocus();
    _removeOverlay();
  }

  void _open() {
    if (_entry != null) return;
    _controller.text = widget.initialQuery;
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    _entry = OverlayEntry(builder: (ctx) => _buildBar(ctx));
    Overlay.of(context, rootOverlay: true).insert(_entry!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  Widget _buildBar(BuildContext ctx) {
    final theme = Theme.of(ctx);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        elevation: 6,
        color: theme.colorScheme.surface,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                IconButton(
                  icon: const AppIcon(Icons.arrow_back),
                  onPressed: _close,
                  tooltip: 'Cerrar búsqueda',
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    style: const TextStyle(fontSize: 15),
                    onChanged: (v) {
                      widget.onChanged(v);
                      _entry?.markNeedsBuild();
                    },
                    onSubmitted: (_) => _close(),
                  ),
                ),
                if (_controller.text.isNotEmpty)
                  IconButton(
                    icon: const AppIcon(Icons.close, size: 20),
                    tooltip: 'Limpiar',
                    onPressed: () {
                      _controller.clear();
                      widget.onChanged('');
                      _entry?.markNeedsBuild();
                    },
                  ),
                IconButton(
                  icon: const AppIcon(Icons.check),
                  tooltip: 'Listo',
                  onPressed: _close,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = widget.initialQuery.isNotEmpty;
    return Tooltip(
      message: 'Buscar',
      child: InkWell(
        onTap: _open,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? theme.colorScheme.primary : theme.dividerColor,
            ),
            color: active ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
          ),
          child: AppIcon(
            Icons.search,
            size: 20,
            color: active ? theme.colorScheme.primary : null,
          ),
        ),
      ),
    );
  }
}
