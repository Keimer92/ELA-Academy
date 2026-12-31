import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart';
import '../../services/analytics.dart';
import '../../services/d1_defaults.dart';
import '../../services/d1_sync.dart';
import '../design/app_card.dart';
import '../design/app_loader.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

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
      Analytics.capture('cloud_sync_configured', {
        'records_pushed': result.pushed,
        'records_pulled': result.pulled,
      });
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
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [cs.surface, cs.primary.withValues(alpha: 0.06)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _loading
                  ? const AppLoader(label: 'Cargando configuración...')
                  : AppCard(
                      padding: const EdgeInsets.all(AppSpace.xl + AppSpace.sm),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    cs.primary,
                                    cs.primary.withValues(alpha: 0.70),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: cs.primary.withValues(alpha: 0.26),
                                    blurRadius: 20,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: const AppIcon(
                                Icons.cloud_outlined,
                                size: 32,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpace.lg),
                          Text(
                            'Conexión a la nube',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            'Cloudflare D1 · $kAppName',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpace.xl),
                          TextField(
                            controller: _urlCtrl,
                            decoration: const InputDecoration(
                              labelText: 'URL del worker',
                              hintText: 'https://...workers.dev',
                              prefixIcon: AppIcon(Icons.link_rounded, size: 19),
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                          TextField(
                            controller: _keyCtrl,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Clave de sincronización',
                              prefixIcon: AppIcon(Icons.key_outlined, size: 19),
                            ),
                          ),
                          if (_databaseId != null) ...[
                            const SizedBox(height: AppSpace.md),
                            Row(
                              children: [
                                AppIcon(
                                  Icons.storage_rounded,
                                  size: 15,
                                  color: cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Base de datos: $_databaseId',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_status != null) ...[
                            const SizedBox(height: AppSpace.md),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.md,
                                vertical: AppSpace.sm,
                              ),
                              decoration: BoxDecoration(
                                color: (_testOk == false
                                        ? colors.dangerSurface
                                        : _testOk == true
                                            ? colors.successSurface
                                            : colors.infoSurface),
                                borderRadius: AppRadius.inputBorder,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AppIcon(
                                    _testOk == true
                                        ? Icons.check_circle_rounded
                                        : _testOk == false
                                            ? Icons.error_rounded
                                            : Icons.info_rounded,
                                    size: 17,
                                    color: _testOk == true
                                        ? colors.success
                                        : _testOk == false
                                            ? colors.danger
                                            : colors.info,
                                  ),
                                  const SizedBox(width: AppSpace.sm),
                                  Expanded(
                                    child: Text(
                                      _status!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: _testOk == true
                                            ? colors.success
                                            : _testOk == false
                                                ? colors.danger
                                                : colors.info,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpace.xl),
                          OutlinedButton.icon(
                            onPressed: _testing || _syncing ? null : _importKey,
                            icon: const AppIcon(Icons.file_open_outlined, size: 18),
                            label: const Text('Importar archivo .key'),
                          ),
                          const SizedBox(height: AppSpace.sm),
                          OutlinedButton.icon(
                            onPressed: _testing ? null : _test,
                            icon: _testing
                                ? const AppButtonLoader(size: 16)
                                : const AppIcon(Icons.wifi_find_rounded, size: 18),
                            label: Text(_testing ? 'Probando...' : 'Probar conexión'),
                          ),
                          const SizedBox(height: AppSpace.sm),
                          FilledButton.icon(
                            onPressed: _syncing ? null : _saveAndSync,
                            icon: _syncing
                                ? const AppButtonLoader(size: 17)
                                : const AppIcon(Icons.cloud_sync_outlined, size: 18),
                            label: Text(
                              _syncing ? 'Sincronizando...' : 'Guardar y sincronizar',
                            ),
                          ),
                          const SizedBox(height: AppSpace.xs),
                          TextButton.icon(
                            onPressed: _syncing ? null : _useOffline,
                            icon: const AppIcon(Icons.offline_bolt_outlined, size: 18),
                            label: const Text('Usar sin conexión'),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
