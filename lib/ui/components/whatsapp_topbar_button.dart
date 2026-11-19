import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../database/database.dart';
import 'dart:convert';

import '../../services/whatsapp_provider.dart';
import '../../services/whatsapp_service.dart';

class WhatsAppTopbarButton extends ConsumerStatefulWidget {
  const WhatsAppTopbarButton({super.key});

  @override
  ConsumerState<WhatsAppTopbarButton> createState() => _WhatsAppTopbarButtonState();
}

class _WhatsAppTopbarButtonState extends ConsumerState<WhatsAppTopbarButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  OverlayEntry? _overlay;
  final _buttonKey = GlobalKey();

  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    _pulse = Tween<double>(begin: 1, end: 0.4).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseCtrl.dispose();
    _removeOverlay();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    _removeOverlay();
  }

  void _removeOverlay() {
    _overlay?.remove();
    _overlay = null;
  }

  void _toggleOverlay() {
    if (_overlay != null) {
      _removeOverlay();
      return;
    }
    _showOverlay();
  }

  void _showOverlay() {
    final overlay = Overlay.of(context);
    final buttonRenderBox = _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (buttonRenderBox == null || !buttonRenderBox.attached) return;
    final buttonPos = buttonRenderBox.localToGlobal(Offset.zero);
    final buttonSize = buttonRenderBox.size;

    _overlay = OverlayEntry(
      builder: (ctx) {
        return _WADropdown(
          buttonPos: buttonPos,
          buttonSize: buttonSize,
          onClose: _removeOverlay,
        );
      },
    );
    overlay.insert(_overlay!);
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'connected': return const Color(0xFF22C55E);
      case 'connecting': case 'qr': return const Color(0xFFF59E0B);
      case 'error': return const Color(0xFFEF4444);
      default: return const Color(0xFF94A3B8);
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'connected': return 'Conectado';
      case 'connecting': return 'Conectando...';
      case 'qr': return 'Escanea el código QR';
      case 'error': return 'Error';
      default: return 'Desconectado';
    }
  }

  @override
  Widget build(BuildContext context) {
    final waState = ref.watch(whatsAppStateProvider);
    final theme = Theme.of(context);
    final color = _statusColor(waState.status);
    final isAnimating = waState.status == 'connecting' || waState.status == 'qr';
    if (isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else {
      _pulseCtrl.stop();
      _pulseCtrl.value = 1;
    }

    return GestureDetector(
      key: _buttonKey,
      onTap: _toggleOverlay,
      child: Tooltip(
        message: _statusLabel(waState.status),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: waState.status == 'error'
                        ? const Color(0xFFF87171)
                        : theme.colorScheme.onSurface.withAlpha(20),
                  ),
                  color: waState.status == 'error'
                      ? const Color(0xFFFEE2E2)
                      : theme.colorScheme.onSurface.withAlpha(10),
                ),
                child: Icon(
                  Icons.chat_outlined,
                  size: 18,
                  color: waState.status == 'error'
                      ? const Color(0xFFFCA5A5)
                      : color,
                ),
              ),
              Positioned(
                top: -2,
                right: -2,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, _) => Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.colorScheme.surface,
                        width: 2,
                      ),
                    ),
                    foregroundDecoration: BoxDecoration(
                      color: color.withAlpha((_pulse.value * 80).round()),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WADropdown extends ConsumerStatefulWidget {
  final Offset buttonPos;
  final Size buttonSize;
  final VoidCallback onClose;

  const _WADropdown({
    required this.buttonPos,
    required this.buttonSize,
    required this.onClose,
  });

  @override
  ConsumerState<_WADropdown> createState() => _WADropdownState();
}

class _WADropdownState extends ConsumerState<_WADropdown> {
  final _pairingCtrl = TextEditingController();
  List<PaymentWithStudent> _recentPayments = [];
  bool _loadingPayments = true;
  bool _autoSend = true;
  bool _autoSendLoading = true;
  bool _waProcessing = false;
  bool _usePairingCode = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _pairingCtrl.dispose();
    super.dispose();
  }

  void _submitPairingCode() {
    final code = _pairingCtrl.text.trim();
    if (code.length != 9) return;
    ref.read(whatsAppStateProvider.notifier).sendPairingCode(code);
  }

  Future<void> _loadData() async {
    await Future.wait([_loadPayments(), _loadAutoSend()]);
  }

  Future<void> _loadPayments() async {
    try {
      final payments = await getPayments();
      if (mounted) setState(() => _recentPayments = payments.take(10).toList());
    } catch (_) {}
    if (mounted) setState(() => _loadingPayments = false);
  }

  Future<void> _loadAutoSend() async {
    try {
      final val = await getSetting('whatsapp_auto_send');
      if (mounted) setState(() => _autoSend = val != 'false');
    } catch (_) {}
    if (mounted) setState(() => _autoSendLoading = false);
  }

  Future<void> _toggleAutoSend() async {
    setState(() => _autoSend = !_autoSend);
    await setSetting('whatsapp_auto_send', _autoSend ? 'true' : 'false');
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'connected': return const Color(0xFF22C55E);
      case 'connecting': case 'qr': return const Color(0xFFF59E0B);
      case 'error': return const Color(0xFFEF4444);
      default: return const Color(0xFF94A3B8);
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'connected': return 'Conectado';
      case 'connecting': return 'Conectando...';
      case 'qr': return 'Escanea el código QR';
      case 'error': return 'Error';
      default: return 'Desconectado';
    }
  }

  Widget _qrImage(String qr, double w, double h) {
    try {
      if (qr.startsWith('data:')) {
        final parts = qr.split(',');
        if (parts.length > 1) {
          final bytes = base64Decode(parts[1]);
          return Image.memory(bytes, width: w, height: h, fit: BoxFit.contain);
        }
      }
      return Image.network(qr, width: w, height: h, fit: BoxFit.contain);
    } catch (_) {
      return const SizedBox(width: 180, height: 180);
    }
  }

  Widget _qrWidget(ThemeData theme, String data, double size) {
    if (data.startsWith('data:image/')) {
      return Image.memory(
        base64Decode(data.split(',').last),
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _fallbackQr(theme, data, size),
      );
    }
    return _fallbackQr(theme, data, size);
  }

  Widget _fallbackQr(ThemeData theme, String data, double size) {
    return QrImageView(
      data: data,
      version: QrVersions.auto,
      size: size,
      backgroundColor: Colors.white,
      eyeStyle: const QrEyeStyle(color: Colors.black),
      dataModuleStyle: const QrDataModuleStyle(color: Colors.black),
    );
  }

  String _formatDate(String dateStr) {
    try {
      final d = DateTime.parse(dateStr);
      return '${d.day}/${d.month}/${d.year}';
    } catch (_) {
      return dateStr;
    }
  }

  String _formatCurrency(double amount) {
    return 'C\$${amount.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final waState = ref.watch(whatsAppStateProvider);
    final waNotifier = ref.read(whatsAppStateProvider.notifier);
    final theme = Theme.of(context);
    final screenSize = MediaQuery.of(context).size;
    final right = screenSize.width - widget.buttonPos.dx - widget.buttonSize.width;

    return Stack(
      children: [
        GestureDetector(
          onTap: widget.onClose,
          behavior: HitTestBehavior.translucent,
          child: Container(color: Colors.transparent),
        ),
        Positioned(
          right: right,
          top: widget.buttonPos.dy + widget.buttonSize.height + 8,
          child: Material(
            elevation: 12,
            borderRadius: BorderRadius.circular(12),
            surfaceTintColor: Colors.transparent,
            color: Colors.transparent,
            child: Container(
              width: 380,
              constraints: const BoxConstraints(maxHeight: 520),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(theme, waState),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _buildBody(theme, waState, waNotifier),
                      ),
                    ),
                  ),
                  _buildFooter(theme, waState, waNotifier),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(ThemeData theme, WhatsappStatus waState) {
    final color = _statusColor(waState.status);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: theme.dividerColor))),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_statusLabel(waState.status),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface)),
                if (waState.message != null)
                  Text(waState.message!,
                      style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(153))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBody(ThemeData theme, WhatsappStatus waState, WhatsAppStateNotifier waNotifier) {
    final list = <Widget>[];

    if (waState.status == 'qr' && waState.qr != null) {
      list.add(_buildQrSection(theme, waState.qr!));
      if (_usePairingCode) {
        list.add(_buildPairingInput(theme));
      }
      list.add(Center(
        child: TextButton.icon(
          onPressed: () => setState(() => _usePairingCode = !_usePairingCode),
          icon: Icon(_usePairingCode ? Icons.qr_code : Icons.keyboard, size: 16),
          label: Text(
            _usePairingCode ? 'Usar código QR' : 'Usar código de vinculación',
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ));
    }

    if (waState.clientInfo != null) {
      list.add(_buildClientSection(theme, waState.clientInfo!));
    }

    list.add(Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text('Últimos pagos registrados',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.5,
              color: theme.colorScheme.onSurface.withAlpha(153))),
    ));

    if (_loadingPayments) {
      list.add(const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      ));
    } else if (_recentPayments.isEmpty) {
      list.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text('No hay pagos registrados aún',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface.withAlpha(153))),
      ));
    } else {
      list.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            children: _recentPayments.map((p) => _paymentItem(theme, p)).toList(),
          ),
        ),
      );
    }

    if (!_autoSendLoading) {
      list.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: InkWell(
            onTap: _toggleAutoSend,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Enviar recibo automáticamente al registrar un pago',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface)),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 36,
                    height: 20,
                    child: Switch.adaptive(
                      value: _autoSend,
                      onChanged: (_) => _toggleAutoSend(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return list;
  }

  Widget _buildQrSection(ThemeData theme, String qr) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.dividerColor),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: _qrWidget(theme, qr, 180),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '1. Abre WhatsApp en tu teléfono\n'
              '2. Toca el menú ⋮ (Android) o ⚙️ (iOS)\n'
              '3. Selecciona "WhatsApp Web / Dispositivos vinculados"\n'
              '4. Toca "Vincular un dispositivo"\n'
              '5. Escanea este código QR',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(153), height: 1.8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPairingInput(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Escribe el código de 8 dígitos que aparece en WhatsApp.',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(153)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pairingCtrl,
              decoration: const InputDecoration(
                labelText: 'Código de 8 dígitos',
                prefixIcon: Icon(Icons.pin),
                hintText: 'XXXX-XXXX',
                isDense: true,
              ),
              keyboardType: TextInputType.number,
              maxLength: 9,
              onSubmitted: (_) => _submitPairingCode(),
            ),
            const SizedBox(height: 6),
            FilledButton(
              onPressed: _submitPairingCode,
              child: const Text('Vincular con código', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClientSection(ThemeData theme, String clientInfo) {
    final parts = clientInfo.split('||');
    final name = parts.isNotEmpty ? parts[0] : '';
    final phone = parts.length > 1 ? parts[1] : '';
    final photo = parts.length > 2 ? parts[2] : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            if (photo.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: _qrImage(photo, 40, 40),
              )
            else
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Center(
                  child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
                ),
              ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isNotEmpty ? name : 'Sin nombre',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface)),
                Text('+$phone',
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(153))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentItem(ThemeData theme, PaymentWithStudent p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.studentName,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface),
                        overflow: TextOverflow.ellipsis),
                    Text(_formatDate(p.paymentDate),
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(153))),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_formatCurrency(p.amount),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
                  Text(p.paymentMethod ?? '',
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(153))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(ThemeData theme, WhatsappStatus waState, WhatsAppStateNotifier waNotifier) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.dividerColor))),
      child: Row(
        children: [
          Expanded(
            child: switch (waState.status) {
              'disconnected' || 'error' => _actionButton(
                  label: _waProcessing ? 'Iniciando...' : 'Iniciar WhatsApp',
                  onPressed: _waProcessing ? null : () => _handleStart(waNotifier),
                ),
              'connected' => _actionButton(
                  label: _waProcessing ? 'Cerrando...' : 'Cerrar sesión',
                  onPressed: _waProcessing ? null : () => _handleLogout(waNotifier),
                  danger: true,
                ),
              _ => _actionButton(
                  label: _waProcessing ? 'Cancelando...' : 'Cancelar',
                  onPressed: _waProcessing ? null : () => _handleLogout(waNotifier),
                  danger: true,
                ),
            },
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: widget.onClose,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              side: BorderSide(color: theme.dividerColor),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            ),
            child: Text('Cerrar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface.withAlpha(153))),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({required String label, VoidCallback? onPressed, bool danger = false}) {
    return SizedBox(
      height: 36,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: danger ? const Color(0xFFEF4444) : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Future<void> _handleStart(WhatsAppStateNotifier waNotifier) async {
    setState(() => _waProcessing = true);
    try {
      await waNotifier.start();
    } catch (_) {}
    if (mounted) setState(() => _waProcessing = false);
  }

  Future<void> _handleLogout(WhatsAppStateNotifier waNotifier) async {
    setState(() => _waProcessing = true);
    try {
      await waNotifier.logout();
    } catch (_) {}
    if (mounted) setState(() => _waProcessing = false);
  }
}
