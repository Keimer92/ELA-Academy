import 'dart:convert' show base64Decode;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../services/whatsapp_provider.dart';
import '../../services/whatsapp_service.dart';

class WhatsAppPage extends ConsumerStatefulWidget {
  const WhatsAppPage({super.key});

  @override
  ConsumerState<WhatsAppPage> createState() => _WhatsAppPageState();
}

class _WhatsAppPageState extends ConsumerState<WhatsAppPage> {
  final _pairingCtrl = TextEditingController();
  bool _usePairingCode = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await ref.read(whatsAppStateProvider.notifier).init();
    if (mounted) setState(() => _initialized = true);
  }

  @override
  void dispose() {
    _pairingCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(whatsAppStateProvider);
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 600;

    if (!_initialized) {
      return Scaffold(
        appBar: AppBar(title: const Text('WhatsApp')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (!ref.read(whatsAppServiceProvider).supported) {
      return Scaffold(
        appBar: AppBar(title: const Text('WhatsApp')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.phone_android, size: 64, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text('WhatsApp solo está disponible en Windows', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('WhatsApp')),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _statusCard(theme, state, ref),
            if (state.status == 'qr' && state.qr != null && state.qr!.isNotEmpty) ...[
              const SizedBox(height: 20),
              _qrCard(theme, state.qr!),
              const SizedBox(height: 12),
              if (_usePairingCode) ...[
                _pairingInput(theme),
                const SizedBox(height: 12),
              ],
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => _usePairingCode = !_usePairingCode),
                  icon: Icon(_usePairingCode ? Icons.qr_code : Icons.keyboard, size: 18),
                  label: Text(_usePairingCode ? 'Usar código QR' : 'Usar código de vinculación'),
                ),
              ),
            ],
            if (state.status == 'connected' && state.clientInfo != null) ...[
              const SizedBox(height: 20),
              _clientCard(theme, state.clientInfo!),
            ],
            if (state.status == 'error' && state.message != null) ...[
              const SizedBox(height: 20),
              _errorCard(theme, state.message!),
            ],
            const SizedBox(height: 20),
            _infoCard(theme),
          ],
        ),
      ),
    );
  }

  Widget _statusCard(ThemeData theme, WhatsappStatus state, WidgetRef ref) {
    final color = state.status == 'connected'
        ? Colors.green
        : state.status == 'connecting'
            ? Colors.orange
            : state.status == 'qr'
                ? Colors.purple
                : Colors.grey;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color, width: 4)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _statusLabel(state.status),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              if (state.message != null && state.status != 'qr') ...[
                const SizedBox(height: 8),
                Text(state.message!, style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(180))),
              ],
              const SizedBox(height: 20),
              state.status == 'disconnected'
                  ? FilledButton.icon(
                      onPressed: () => ref.read(whatsAppStateProvider.notifier).start(),
                      icon: const Icon(Icons.flash_on),
                      label: const Text('Iniciar WhatsApp'),
                    )
                  : state.status == 'connected'
                      ? OutlinedButton.icon(
                          onPressed: () => ref.read(whatsAppStateProvider.notifier).logout(),
                          icon: const Icon(Icons.logout),
                          label: const Text('Cerrar sesión'),
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                        )
                      : OutlinedButton.icon(
                          onPressed: () => ref.read(whatsAppStateProvider.notifier).logout(),
                          icon: const Icon(Icons.cancel),
                          label: const Text('Cancelar'),
                        ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qrCard(ThemeData theme, String qrDataUrl) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
        child: Column(
          children: [
            Text(
              'Escanea el código QR con WhatsApp',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 20),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: qrDataUrl.startsWith('data:image/')
                    ? Image.memory(
                        base64Decode(qrDataUrl.split(',').last),
                        width: 260,
                        height: 260,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => _fallbackQr(theme, qrDataUrl),
                      )
                    : _fallbackQr(theme, qrDataUrl),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Abre WhatsApp en tu teléfono > Dispositivos vinculados > Vincular',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withAlpha(150)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackQr(ThemeData theme, String data) {
    return QrImageView(
      data: data,
      version: QrVersions.auto,
      size: 260,
      eyeStyle: QrEyeStyle(color: theme.colorScheme.primary),
      dataModuleStyle: QrDataModuleStyle(color: theme.colorScheme.primary),
    );
  }

  Widget _pairingInput(ThemeData theme) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Código de vinculación',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Si el código QR no funciona, escribe el código de 8 dígitos que aparece en WhatsApp.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withAlpha(150)),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pairingCtrl,
              decoration: const InputDecoration(
                labelText: 'Código de 8 dígitos',
                prefixIcon: Icon(Icons.pin),
                hintText: 'XXXX-XXXX',
              ),
              keyboardType: TextInputType.number,
              maxLength: 9,
              onSubmitted: (_) => _submitPairingCode(),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _submitPairingCode,
              child: const Text('Vincular con código'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _clientCard(ThemeData theme, String clientInfo) {
    final parts = clientInfo.split('||');
    final name = parts.isNotEmpty ? parts[0].trim() : clientInfo;
    final phone = parts.length > 1 ? parts[1].trim() : '';
    final photoUrl = parts.length > 2 ? parts[2].trim() : '';
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        leading: CircleAvatar(
          radius: 24,
          backgroundImage: photoUrl.startsWith('http') ? NetworkImage(photoUrl) : null,
          child: photoUrl.startsWith('http') ? null : Icon(Icons.person, color: theme.colorScheme.primary, size: 28),
        ),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: phone.isNotEmpty ? Text(phone) : null,
      ),
    );
  }

  Widget _errorCard(ThemeData theme, String error) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            const SizedBox(width: 12),
            Expanded(child: Text(error, style: TextStyle(color: theme.colorScheme.error))),
          ],
        ),
      ),
    );
  }

  Widget _infoCard(ThemeData theme) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.info_outline, color: theme.colorScheme.primary, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Los recibos de pago se enviarán automáticamente por WhatsApp cuando se registre un pago.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'connected':
        return 'Conectado';
      case 'connecting':
        return 'Conectando...';
      case 'qr':
        return 'Escanea el código QR';
      case 'error':
        return 'Error de conexión';
      default:
        return 'Desconectado';
    }
  }

  void _submitPairingCode() {
    final code = _pairingCtrl.text.trim();
    if (code.length != 9) return;
    ref.read(whatsAppStateProvider.notifier).sendPairingCode(code);
  }
}
