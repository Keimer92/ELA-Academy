import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/d1_defaults.dart';
import '../../services/d1_sync.dart';

class CloudSetupPage extends StatefulWidget {
  const CloudSetupPage({super.key});

  @override
  State<CloudSetupPage> createState() => _CloudSetupPageState();
}

class _CloudSetupPageState extends State<CloudSetupPage> {
  final _urlCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();

  bool _loading = true;
  bool _testing = false;
  bool _syncing = false;
  bool? _testOk;
  String? _status;
  String? _databaseId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (await D1Config.isConfigured()) {
        _urlCtrl.text = await D1Config.workerUrl;
        _keyCtrl.text = await D1Config.schoolKey;
        await _test();
      } else if (D1Defaults.workerUrl.isNotEmpty) {
        _urlCtrl.text = D1Defaults.workerUrl;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testOk = null;
      _status = null;
      _databaseId = null;
    });
    try {
      final client = D1Client(_urlCtrl.text.trim(), _keyCtrl.text.trim());
      final res = await client.hello().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _testOk = res['ok'] == true;
        _databaseId = res['databaseId'] as String?;
        _status = 'Conexión correcta con Cloudflare D1';
      });
    } on SocketException {
      if (mounted) setState(() => _status = 'URL inválida o servidor inaccesible');
    } on TimeoutException {
      if (mounted) setState(() => _status = 'El servidor no respondió (timeout)');
    } catch (e) {
      if (mounted) setState(() => _status = 'Error: $e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _importKey() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['key', 'json'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final file = res.files.single;
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null) {
        if (mounted) setState(() => _status = 'No se pudo leer el archivo');
        return;
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        if (mounted) setState(() => _status = 'El archivo .key no es válido');
        return;
      }
      final url = (decoded['workerUrl'] ?? '').toString().trim();
      final key = (decoded['schoolKey'] ?? '').toString().trim();
      if (url.isEmpty || key.isEmpty) {
        if (mounted) {
          setState(() => _status = 'El archivo .key debe traer workerUrl y schoolKey');
        }
        return;
      }
      setState(() {
        _urlCtrl.text = url;
        _keyCtrl.text = key;
        _status = 'Archivo .key cargado';
        _testOk = null;
      });
      await _test();
    } catch (e) {
      if (mounted) setState(() => _status = 'Error al leer el archivo: $e');
    }
  }

  Future<void> _saveAndSync() async {
    final url = _urlCtrl.text.trim();
    final key = _keyCtrl.text.trim();
    if (url.isEmpty || key.isEmpty) {
      setState(() => _status = 'Completa la URL del worker y la clave');
      return;
    }
    setState(() {
      _syncing = true;
      _status = 'Sincronizando datos...';
    });
    try {
      await D1Config.configure(url, key);
      final result = await D1SyncEngine().syncNow();
      if (!mounted) return;
      setState(() => _status =
          'Sincronización completada: ${result.pushed} enviados, ${result.pulled} recibidos');
      final users = await getUsers();
      if (!mounted) return;
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      context.go(users.isEmpty ? '/setup' : '/login');
    } catch (e) {
      if (mounted) setState(() => _status = 'Error al sincronizar: $e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _useOffline() async {
    await setSetting('cloud_skipped', 'true');
    if (mounted) context.go('/setup');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.cloud_outlined, size: 64, color: theme.colorScheme.primary),
                      const SizedBox(height: 16),
                      Text('Conexión a la nube',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text('Cloudflare D1 · ELA Academy',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13)),
                      const SizedBox(height: 28),
                      TextField(
                        controller: _urlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'URL del worker',
                          hintText: 'https://...workers.dev',
                          prefixIcon: Icon(Icons.link, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _keyCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Clave de sincronización',
                          prefixIcon: Icon(Icons.key_outlined, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (_databaseId != null) ...[
                        const SizedBox(height: 12),
                        Text('Base de datos: $_databaseId',
                            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                      ],
                      if (_status != null) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Icon(
                              _testOk == true
                                  ? Icons.check_circle
                                  : _testOk == false
                                      ? Icons.error_outline
                                      : Icons.info_outline,
                              size: 18,
                              color: _testOk == false ? Colors.red : theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_status!, style: const TextStyle(fontSize: 13))),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      OutlinedButton.icon(
                        onPressed: _testing || _syncing ? null : _importKey,
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: const Text('Importar archivo .key'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _testing ? null : _test,
                        icon: _testing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.wifi_find, size: 18),
                        label: Text(_testing ? 'Probando...' : 'Probar conexión'),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _syncing ? null : _saveAndSync,
                        icon: _syncing
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.cloud_sync, size: 18),
                        label: Text(_syncing ? 'Sincronizando...' : 'Guardar y sincronizar'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _syncing ? null : _useOffline,
                        icon: const Icon(Icons.offline_bolt_outlined, size: 18),
                        label: const Text('Usar sin conexión'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
