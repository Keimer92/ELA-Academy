import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../design/app_icons.dart';

class ReceiptToggleButton extends ConsumerStatefulWidget {
  const ReceiptToggleButton({super.key});

  @override
  ConsumerState<ReceiptToggleButton> createState() => _ReceiptToggleButtonState();
}

class _ReceiptToggleButtonState extends ConsumerState<ReceiptToggleButton> {
  bool _enabled = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final val = await getSetting('whatsapp_auto_send');
      if (mounted) setState(() => _enabled = val != 'false');
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggle() async {
    if (_loading) return;
    final next = !_enabled;
    setState(() => _enabled = next);
    try {
      await setSetting('whatsapp_auto_send', next ? 'true' : 'false');
    } catch (_) {
      if (mounted) setState(() => _enabled = !next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _enabled ? theme.colorScheme.primary : theme.colorScheme.onSurface.withValues(alpha: 0.47);
    return Tooltip(
      message: _enabled
          ? 'Envío automático de recibos: activado'
          : 'Envío automático de recibos: desactivado',
      child: SizedBox(
        width: 36,
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            GestureDetector(
              onTap: _toggle,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _enabled
                        ? color.withValues(alpha: 0.35)
                        : theme.colorScheme.onSurface.withValues(alpha: 0.08),
                  ),
                  color: _enabled
                      ? theme.colorScheme.primaryContainer.withValues(alpha: 0.47)
                      : theme.colorScheme.onSurface.withValues(alpha: 0.04),
                ),
                child: AppIcon(Icons.receipt_long_outlined, size: 18, color: color),
              ),
            ),
            if (_enabled)
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: const Color(0xFF22C55E),
                    shape: BoxShape.circle,
                    border: Border.all(color: theme.colorScheme.surface, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
