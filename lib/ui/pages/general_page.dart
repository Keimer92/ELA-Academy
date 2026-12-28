import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/backup_service.dart';
import '../../services/billing_config.dart';
import '../../services/factory_reset.dart';
import '../../services/sync_provider.dart';
import '../components/confirm_dialog.dart';
import '../components/receipt_template.dart';
import '../design/app_card.dart';
import '../design/app_control_layout.dart';
import '../design/app_dialog.dart';
import '../design/app_loader.dart';
import '../design/app_nav.dart';
import '../design/app_page_header.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../design/sidebar_effect.dart';
import '../../utils/date_format.dart';
import '../components/receipt_viewer.dart';
import '../design/app_icons.dart';

const _monthNames = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

class GeneralPage extends ConsumerStatefulWidget {
  const GeneralPage({super.key});

  @override
  ConsumerState<GeneralPage> createState() => _GeneralPageState();
}

class _GeneralPageState extends ConsumerState<GeneralPage> {
  final _schoolNameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _overridePriceCtrl = TextEditingController();
  final _fineCtrl = TextEditingController();
  final _receivedCtrl = TextEditingController();
  final _cycleCtrl = TextEditingController();
  final _courseDurationCtrl = TextEditingController();

  bool _loading = true;
  bool _cycleSaving = false;
  bool _cycleSaved = false;
  bool _courseDurationSaving = false;
  bool _courseDurationSaved = false;
  bool _schoolSaving = false;
  bool _schoolSaved = false;
  bool _priceSaving = false;
  bool _priceSaved = false;
  bool _overrideSaving = false;
  bool _overrideSaved = false;
  bool _excludedSaving = false;
  bool _excludedSaved = false;
  Map<int, double> _priceOverrides = {};
  Set<int> _excludedMonths = {};
  int _overrideMonth = DateTime.now().month - 1;
  bool _fineSaving = false;
  bool _fineSaved = false;
  bool _receivedSaving = false;
  bool _receivedSaved = false;
  bool _logoSaving = false;
  bool _logoSaved = false;
  bool _unlimitedPrepay = false;
  bool _unlimitedSaving = false;
  bool _unlimitedSaved = false;
  bool _autoStart = false;
  bool _hideSyncIcon = false;
  bool _resetting = false;
  SidebarEffectSettings _sidebarEffect = const SidebarEffectSettings();

  List<String> _printers = [];
  String? _selectedPrinter;
  bool _loadingPrinters = true;
  bool _printerSaved = false;

  // WhatsApp config
  final _dailyLimitCtrl = TextEditingController();
  final _hourStartCtrl = TextEditingController();
  final _hourEndCtrl = TextEditingController();
  bool _imageReceipts = true;
  bool _waSaving = false;
  bool _waSaved = false;

  String? _logoUrl;

  List<File> _backups = [];
  String _backupPath = '';
  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAutoStart();
    if (_isWindows) _loadPrinters();
    _loadBackups();
  }

  @override
  void dispose() {
    _schoolNameCtrl.dispose();
    _priceCtrl.dispose();
    _overridePriceCtrl.dispose();
    _fineCtrl.dispose();
    _receivedCtrl.dispose();
    _cycleCtrl.dispose();
    _courseDurationCtrl.dispose();
    _dailyLimitCtrl.dispose();
    _hourStartCtrl.dispose();
    _hourEndCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAutoStart() async {
    if (!_autoStartSupported) return;
    try {
      if (Platform.isWindows) {
        final result = await Process.run(
          'powershell',
          ['-Command', 'Get-ItemProperty -Path "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run" -Name "SchoolTrackerPro" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty SchoolTrackerPro'],
        );
        if (mounted) {
          setState(() {
            _autoStart = result.exitCode == 0 && result.stdout.toString().trim().isNotEmpty;
          });
        }
      } else {
        final exists = await _linuxAutoStartFile.exists();
        if (mounted) setState(() => _autoStart = exists);
      }
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final name = await getSetting('school_name') ?? '';
      final price = await getSetting('monthly_price') ?? '';
      final fine = await getSetting('fine_per_week') ?? '';
      final received = await getSetting('received_by') ?? '';
      final logo = await getSetting('receipt_logo');
      final prepay = await getSetting('unlimited_prepay');
      final waLimit = await getSetting('whatsapp_daily_limit');
      final waHStart = await getSetting('whatsapp_hour_start');
      final waHEnd = await getSetting('whatsapp_hour_end');
      final waImg = await getSetting('whatsapp_image_receipts');
      final hideSync = await getSetting('hide_sync_icon');
      final cycle = await getSetting('level_cycle_months');
      final courseDuration = await getSetting('course_duration_years');
      final overridesRaw = await getSetting(BillingConfig.priceOverridesKey);
      final excludedRaw = await getSetting(BillingConfig.excludedMonthsKey);
      final sidebarEffect = await loadSidebarEffectSettings();

      if (mounted) {
        final overrides = BillingConfig.parsePriceOverrides(overridesRaw);
        final excluded = BillingConfig.parseExcludedMonths(excludedRaw);
        final currentOverride = overrides[_overrideMonth];
        setState(() {
          _schoolNameCtrl.text = name;
          _priceCtrl.text = price;
          _fineCtrl.text = fine;
          _receivedCtrl.text = received;
          _cycleCtrl.text = (cycle == null || cycle.isEmpty) ? '3' : cycle;
          _courseDurationCtrl.text =
              (courseDuration == null || courseDuration.isEmpty) ? '3' : courseDuration;
          _priceOverrides = overrides;
          _excludedMonths = excluded;
          _overridePriceCtrl.text = currentOverride != null
              ? _formatPriceValue(currentOverride)
              : '';
          _logoUrl = logo;
          _unlimitedPrepay = prepay == 'true';
          _dailyLimitCtrl.text = waLimit ?? '100';
          _hourStartCtrl.text = waHStart ?? '0';
          _hourEndCtrl.text = waHEnd ?? '24';
          _imageReceipts = waImg != 'false';
          _hideSyncIcon = hideSync == 'true';
          _sidebarEffect = sidebarEffect;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveCourseDuration() async {
    final val = int.tryParse(_courseDurationCtrl.text.trim());
    if (val == null || val < 1 || val > 10) {
      if (mounted) {
        AppSnack.warning(context, 'La duración del curso debe estar entre 1 y 10 años');
      }
      return;
    }
    setState(() { _courseDurationSaving = true; _courseDurationSaved = false; });
    try {
      await setSetting('course_duration_years', val.toString());
      _courseDurationSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _courseDurationSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _courseDurationSaving = false);
  }

  Future<void> _saveSchoolName() async {
    final val = _schoolNameCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() { _schoolSaving = true; _schoolSaved = false; });
    try {
      await setSetting('school_name', val);
      _schoolSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _schoolSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _schoolSaving = false);
  }

  Future<void> _savePrice() async {
    final val = _priceCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() { _priceSaving = true; _priceSaved = false; });
    try {
      await setSetting('monthly_price', val);
      _priceSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _priceSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _priceSaving = false);
  }

  String _formatPriceValue(double value) =>
      value == value.roundToDouble() ? value.round().toString() : value.toString();

  Future<void> _savePriceOverride() async {
    final raw = _overridePriceCtrl.text.trim();
    final next = Map<int, double>.from(_priceOverrides);
    if (raw.isEmpty) {
      next.remove(_overrideMonth);
    } else {
      final val = double.tryParse(raw);
      if (val == null || val <= 0) {
        if (mounted) {
          AppSnack.warning(context, 'Ingresa un precio válido o deja vacío para usar el normal');
        }
        return;
      }
      next[_overrideMonth] = val;
    }
    setState(() { _overrideSaving = true; _overrideSaved = false; });
    try {
      await setSetting(
        BillingConfig.priceOverridesKey,
        BillingConfig.encodePriceOverrides(next),
      );
      if (mounted) setState(() => _priceOverrides = next);
      _overrideSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _overrideSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _overrideSaving = false);
  }

  Future<void> _saveExcludedMonths() async {
    setState(() { _excludedSaving = true; _excludedSaved = false; });
    try {
      await setSetting(
        BillingConfig.excludedMonthsKey,
        BillingConfig.encodeExcludedMonths(_excludedMonths),
      );
      _excludedSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _excludedSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _excludedSaving = false);
  }

  Future<void> _saveFine() async {
    final val = _fineCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() { _fineSaving = true; _fineSaved = false; });
    try {
      await setSetting('fine_per_week', val);
      _fineSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _fineSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _fineSaving = false);
  }

  Future<void> _saveReceived() async {
    final val = _receivedCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() { _receivedSaving = true; _receivedSaved = false; });
    try {
      await setSetting('received_by', val);
      _receivedSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _receivedSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _receivedSaving = false);
  }

  Future<void> _saveCycle() async {
    final val = int.tryParse(_cycleCtrl.text.trim());
    if (val == null || val < 1 || val > 24) {
      if (mounted) {
        AppSnack.warning(context, 'La cadencia debe estar entre 1 y 24 meses');
      }
      return;
    }
    setState(() { _cycleSaving = true; _cycleSaved = false; });
    try {
      await setSetting('level_cycle_months', val.toString());
      _cycleSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _cycleSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _cycleSaving = false);
  }

  Future<void> _handleLogoUpload() async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    if (file.size > 2 * 1024 * 1024) {
      if (mounted) {
        AppSnack.warning(context, 'La imagen no debe superar los 2 MB');
      }
      return;
    }
    final bytes = file.bytes;
    if (bytes == null) return;
    final ext = file.extension?.toLowerCase() ?? 'png';
    final mime = ext == 'jpg' || ext == 'jpeg' ? 'image/jpeg'
        : ext == 'png' ? 'image/png'
        : ext == 'gif' ? 'image/gif'
        : ext == 'webp' ? 'image/webp'
        : 'image/png';
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    setState(() { _logoUrl = dataUrl; _logoSaving = true; _logoSaved = false; });
    try {
      await setSetting('receipt_logo', dataUrl);
      _logoSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _logoSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _logoSaving = false);
  }

  Future<void> _saveWhatsAppConfig() async {
    setState(() { _waSaving = true; _waSaved = false; });
    try {
      await setSetting('whatsapp_daily_limit', _dailyLimitCtrl.text.trim());
      await setSetting('whatsapp_hour_start', _hourStartCtrl.text.trim());
      await setSetting('whatsapp_hour_end', _hourEndCtrl.text.trim());
      await setSetting('whatsapp_image_receipts', _imageReceipts.toString());
      _waSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _waSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _waSaving = false);
  }

  Future<void> _handleRemoveLogo() async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Eliminar logo',
      message: '¿Eliminar el logo?',
      confirmText: 'Eliminar',
    );
    if (ok == true) {
      try {
        await setSetting('receipt_logo', '');
        if (mounted) setState(() => _logoUrl = null);
      } catch (e) { _showError(e); }
    }
  }

  Future<void> _handleToggleImageReceipts(bool v) async {
    setState(() => _imageReceipts = v);
    try {
      await setSetting('whatsapp_image_receipts', v.toString());
    } catch (e) {
      if (mounted) setState(() => _imageReceipts = !v);
      _showError(e);
    }
  }

  Future<void> _handleToggleUnlimitedPrepay() async {
    final next = !_unlimitedPrepay;
    setState(() { _unlimitedSaving = true; _unlimitedSaved = false; });
    try {
      await setSetting('unlimited_prepay', next.toString());
      _unlimitedPrepay = next;
      _unlimitedSaved = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _unlimitedSaved = false);
      });
    } catch (e) { _showError(e); }
    if (mounted) setState(() => _unlimitedSaving = false);
  }

  Future<void> _handleToggleAutoStart() async {
    if (!_autoStartSupported) return;
    final next = !_autoStart;
    try {
      if (Platform.isWindows) {
        final exePath = Platform.resolvedExecutable;
        if (next) {
          await Process.run('powershell', [
            '-Command',
            'New-ItemProperty -Path "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run" '
            '-Name "SchoolTrackerPro" -Value "$exePath" -PropertyType String -Force',
          ]);
        } else {
          await Process.run('powershell', [
            '-Command',
            'Remove-ItemProperty -Path "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run" '
            '-Name "SchoolTrackerPro" -ErrorAction SilentlyContinue',
          ]);
        }
      } else if (next) {
        final file = _linuxAutoStartFile;
        await file.parent.create(recursive: true);
        final exePath = Platform.resolvedExecutable.replaceAll('"', '');
        await file.writeAsString(
          '[Desktop Entry]\n'
          'Type=Application\n'
          'Name=ELA Academy\n'
          'Exec="$exePath"\n'
          'Terminal=false\n'
          'X-GNOME-Autostart-enabled=true\n',
        );
      } else {
        final file = _linuxAutoStartFile;
        if (await file.exists()) await file.delete();
      }
      if (mounted) setState(() => _autoStart = next);
    } catch (e) { _showError(e); }
  }

  Future<void> _handleToggleHideSyncIcon() async {
    final next = !_hideSyncIcon;
    try {
      await setSetting('hide_sync_icon', next.toString());
      ref.read(hideSyncIconProvider.notifier).state = next;
      if (mounted) setState(() => _hideSyncIcon = next);
    } catch (e) { _showError(e); }
  }

  Future<void> _updateSidebarEffect(SidebarEffectSettings next) async {
    final prev = _sidebarEffect;
    setState(() => _sidebarEffect = next);
    ref.read(sidebarEffectProvider.notifier).state = next;
    try {
      await saveSidebarEffectSettings(next);
    } catch (e) {
      if (mounted) setState(() => _sidebarEffect = prev);
      ref.read(sidebarEffectProvider.notifier).state = prev;
      _showError(e);
    }
  }

  Future<void> _loadPrinters() async {
    setState(() => _loadingPrinters = true);
    try {
      final saved = await getSetting('pos_printer_name');
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Get-CimInstance -Class Win32_Printer | Select-Object -ExpandProperty Name',
      ]);
      if (mounted) {
        final detected = result.exitCode == 0
            ? (result.stdout as String)
                .trim()
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList()
            : <String>[];
        final savedName =
            (saved == null || saved.trim().isEmpty) ? null : saved.trim();
        if (savedName != null && !detected.contains(savedName)) {
          detected.insert(0, savedName);
        }
        setState(() {
          _selectedPrinter = savedName;
          _printers = detected;
          _loadingPrinters = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingPrinters = false);
    }
  }

  Future<void> _handlePrinterChange(String? printer) async {
    setState(() {
      _selectedPrinter = printer;
      _printerSaved = false;
    });
    await setSetting('pos_printer_name', printer ?? '');
    if (mounted) {
      setState(() => _printerSaved = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _printerSaved = false);
      });
    }
  }

  Future<void> _handleFactoryReset() async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Restaurar a cero',
      message: 'Se borrarán todos los datos de la base de datos '
          '(estudiantes, profesores, pagos, asistencias, niveles, usuarios, configuraciones).\n\n'
          'Esta acción no se puede deshacer.',
      confirmText: 'Sí, restaurar a cero',
    );
    if (ok == true) {
      setState(() => _resetting = true);
      try {
        await factoryReset();
        afterMutation();
        if (mounted) {
          AppSnack.success(context, 'Todos los datos han sido restaurados');
        }
        await _load();
      } catch (e) {
        _showError(e);
      }
      if (mounted) setState(() => _resetting = false);
    }
  }

  void _showError(Object e) {
    if (mounted) {
      AppSnack.error(context, 'Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = ref.watch(authStateProvider);
    final isAdmin = currentUser?.isAdmin ?? false;

    final isWindows = _isWindows;
    final tabs = <Widget>[
      const Tab(icon: AppIcon(Icons.settings_outlined, size: 20), text: 'General'),
      if (isWindows)
        const Tab(icon: AppIcon(Icons.print_outlined, size: 20), text: 'Impresora'),
      const Tab(icon: AppIcon(Icons.message_outlined, size: 20), text: 'WhatsApp'),
      const Tab(icon: AppIcon(Icons.backup_outlined, size: 20), text: 'Respaldos'),
      if (isAdmin)
        const Tab(icon: AppIcon(Icons.warning_amber_rounded, size: 20), text: 'Peligro'),
    ];
    final views = <Widget>[
      _buildGeneralTab(theme),
      if (isWindows) _buildPrinterTab(theme),
      _buildWhatsAppTab(theme),
      _buildBackupTab(theme),
      if (isAdmin) _buildDangerTab(theme),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        body: _loading
            ? const AppLoader(label: 'Cargando configuración...')
            : Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      _isNarrow ? AppSpace.lg : AppSpace.xxl,
                      _isNarrow ? AppSpace.md : AppSpace.xl,
                      _isNarrow ? AppSpace.lg : AppSpace.xxl,
                      0,
                    ),
                    child: AppPageHeader(
                      title: 'Configuración',
                      subtitle: 'Academia, respaldos, impresora y WhatsApp',
                      icon: Icons.settings_outlined,
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                    ),
                  ),
                  Material(
                    color: theme.colorScheme.surface,
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      unselectedLabelStyle: const TextStyle(fontSize: 13),
                      tabs: tabs,
                    ),
                  ),
                  Divider(height: 1, color: theme.dividerColor),
                  Expanded(
                    child: TabBarView(children: views),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildGeneralTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: _isNarrow ? 0 : 40,
        vertical: _isNarrow ? 12 : 32,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GroupLabel(theme: theme, text: 'Academia', narrow: _isNarrow),
          _SettingsCard(
            flat: _isNarrow,
            children: [
              _buildRow(
                icon: Icons.school_outlined,
                title: 'Nombre de la Academia',
                desc: 'Nombre largo y siglas separados por slash',
                child: _fieldWithAction(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: _schoolNameCtrl,
                        decoration: const InputDecoration(
                          hintText: 'English Learning Academy / ELA',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  _SaveButton(
                    saving: _schoolSaving,
                    saved: _schoolSaved,
                    onPressed: _saveSchoolName,
                  ),
                ),
              ),
              _buildRow(
                icon: Icons.image_outlined,
                title: 'Logo de la Academia',
                desc: 'Se usa en los recibos (por defecto, el escudo de la academia)',
                child: _Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LogoPreview(logoUrl: _logoUrl, onTap: _showLogoPreview),
                        const SizedBox(width: 10),
                        _SmallButton(
                          onPressed: _logoSaving ? null : _handleLogoUpload,
                          child: Text(_logoSaving ? 'Guardando...' : 'Subir',
                              style: const TextStyle(fontSize: 12)),
                        ),
                        if (_logoUrl != null && _logoUrl!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          _SmallOutlinedButton(
                            onPressed: _handleRemoveLogo,
                            child: const Text('Eliminar', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                        if (_logoSaved) ...[
                          const SizedBox(width: 8),
                          const _CheckIcon(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('PNG, JPG, WebP — Máximo 2 MB',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              _buildRow(
                icon: Icons.trending_up_outlined,
                title: 'Cadencia de niveles',
                desc: 'Meses que un grupo cursa un nivel antes de poder promover',
                child: _fieldWithAction(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: _cycleCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'meses',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  _SaveButton(
                    saving: _cycleSaving,
                    saved: _cycleSaved,
                    onPressed: _saveCycle,
                  ),
                ),
              ),
              _buildRow(
                icon: Icons.date_range_outlined,
                title: 'Duración del curso',
                desc: 'Años que dura una generación (el año final se calcula solo)',
                child: _fieldWithAction(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: _courseDurationCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'años',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  _SaveButton(
                    saving: _courseDurationSaving,
                    saved: _courseDurationSaved,
                    onPressed: _saveCourseDuration,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _GroupLabel(theme: theme, text: 'Cobros y recibos', narrow: _isNarrow),
          _SettingsCard(
            flat: _isNarrow,
            children: [
              _buildRow(
                icon: Icons.attach_money,
                title: 'Precio Mensual',
                desc: 'Costo de la mensualidad escolar',
                child: _fieldWithAction(
                  _PriceInput(controller: _priceCtrl),
                  _SaveButton(
                    saving: _priceSaving,
                    saved: _priceSaved,
                    onPressed: _savePrice,
                  ),
                ),
              ),
              _buildRow(
                icon: Icons.calendar_month_outlined,
                title: 'Precio especial',
                desc: 'Precio distinto para un mes específico (vacío = precio normal)',
                child: _Column(
                  children: [
                    _fieldWithAction(
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 150,
                            child: DropdownButtonFormField<int>(
                              key: ValueKey('overrideMonth:$_overrideMonth'),
                              initialValue: _overrideMonth,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                              items: List.generate(12, (i) {
                                final hasOverride = _priceOverrides.containsKey(i);
                                return DropdownMenuItem<int>(
                                  value: i,
                                  child: Text(
                                    hasOverride
                                        ? '${_monthNames[i]} · C\$${_formatPriceValue(_priceOverrides[i]!)}'
                                        : _monthNames[i],
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                );
                              }),
                              onChanged: (i) {
                                if (i == null) return;
                                setState(() {
                                  _overrideMonth = i;
                                  final existing = _priceOverrides[i];
                                  _overridePriceCtrl.text = existing != null
                                      ? _formatPriceValue(existing)
                                      : '';
                                });
                              },
                            ),
                          ),
                          _PriceInput(
                            controller: _overridePriceCtrl,
                            hintText: 'Precio normal',
                          ),
                        ],
                      ),
                      _SaveButton(
                        saving: _overrideSaving,
                        saved: _overrideSaved,
                        onPressed: _savePriceOverride,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(12, (i) {
                        final override = _priceOverrides[i];
                        final hasOverride = override != null;
                        return FilterChip(
                          label: Text(
                            hasOverride
                                ? '${_monthNames[i]} · C\$${_formatPriceValue(override)}'
                                : _monthNames[i],
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: hasOverride,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          onSelected: (_) {
                            setState(() {
                              _overrideMonth = i;
                              _overridePriceCtrl.text =
                                  override != null ? _formatPriceValue(override) : '';
                            });
                          },
                        );
                      }),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Los meses resaltados ya tienen precio especial. Toca un mes para editarlo.',
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              _buildRow(
                icon: Icons.money_off_outlined,
                title: 'Meses sin cobro',
                desc: 'Meses que no se cobran (ej. Diciembre)',
                child: _Column(
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(12, (i) {
                        final selected = _excludedMonths.contains(i);
                        return FilterChip(
                          label: Text(_monthNames[i], style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          onSelected: (v) {
                            setState(() {
                              if (v) {
                                _excludedMonths.add(i);
                              } else {
                                _excludedMonths.remove(i);
                              }
                            });
                            _saveExcludedMonths();
                          },
                        );
                      }),
                    ),
                    const SizedBox(height: 8),
                    _SaveButton(
                      saving: _excludedSaving,
                      saved: _excludedSaved,
                      onPressed: _saveExcludedMonths,
                    ),
                  ],
                ),
              ),
              _buildRow(
                icon: Icons.warning_amber_outlined,
                title: 'Multa por Retraso',
                desc: 'Multa semanal por mora desde semana 3',
                child: _fieldWithAction(
                  _PriceInput(controller: _fineCtrl),
                  _SaveButton(
                    saving: _fineSaving,
                    saved: _fineSaved,
                    onPressed: _saveFine,
                  ),
                ),
              ),
              _buildRow(
                icon: Icons.edit_outlined,
                title: 'Recibí Conforme',
                desc: 'Nombre de quien recibe el pago',
                child: _fieldWithAction(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: _receivedCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Nombre de quien recibe los pagos',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  _SaveButton(
                    saving: _receivedSaving,
                    saved: _receivedSaved,
                    onPressed: _saveReceived,
                  ),
                ),
              ),
              _buildRow(
                icon: Icons.calendar_view_month_outlined,
                title: 'Adelanto de Pagos',
                desc: 'Permitir pagar cualquier mes sin límite de adelanto',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: _unlimitedPrepay,
                      onChanged: _unlimitedSaving ? null : (_) => _handleToggleUnlimitedPrepay(),
                    ),
                    if (_unlimitedSaved) const _CheckIcon(),
                  ],
                ),
              ),
              _buildRow(
                icon: Icons.image_outlined,
                title: 'Recibos como imagen',
                desc: 'Pagos de 2+ meses se envían como una sola imagen',
                child: Switch(
                  value: _imageReceipts,
                  onChanged: _handleToggleImageReceipts,
                ),
              ),
              _buildRow(
                icon: Icons.receipt_long_outlined,
                title: 'Vista previa del recibo',
                desc: 'Así se verá el recibo de cada pago',
                child: _SmallOutlinedButton(
                  onPressed: _showReceiptPreview,
                  child: const Text('Ver recibo', style: TextStyle(fontSize: 12)),
                ),
              ),
              _buildRow(
                icon: Icons.sync_outlined,
                title: 'Ocultar chip de sincronización',
                desc: 'No mostrar el icono de sync en la barra superior',
                child: Switch(
                  value: _hideSyncIcon,
                  onChanged: (_) => _handleToggleHideSyncIcon(),
                ),
              ),
              if (_autoStartSupported)
                _buildRow(
                  icon: Icons.computer_outlined,
                  title: Platform.isWindows ? 'Inicio con Windows' : 'Inicio con el sistema',
                  desc: 'Abrir automáticamente al iniciar sesión',
                  child: Switch(
                    value: _autoStart,
                    onChanged: (_) => _handleToggleAutoStart(),
                  ),
                ),
            ],
          ),
          _GroupLabel(theme: theme, text: 'Apariencia del menú', narrow: _isNarrow),
          _SettingsCard(
            flat: _isNarrow,
            children: [
              _NavActiveStylePicker(
                style: _sidebarEffect.activeStyle,
                onChanged: (style) => _updateSidebarEffect(
                  _sidebarEffect.copyWith(activeStyle: style),
                ),
              ),
              _buildRow(
                icon: Icons.swap_vert_rounded,
                title: 'Indicador deslizante',
                desc: 'El fondo del ítem activo se desliza al cambiar de página',
                child: Switch(
                  value: _sidebarEffect.slideIndicator,
                  onChanged: _sidebarEffect.activeStyle == NavActiveStyle.minimal ||
                          _sidebarEffect.activeStyle == NavActiveStyle.halo
                      ? null
                      : (value) => _updateSidebarEffect(
                            _sidebarEffect.copyWith(slideIndicator: value),
                          ),
                ),
              ),
              _SidebarEffectPicker(
                settings: _sidebarEffect,
                onChanged: _updateSidebarEffect,
              ),
              _buildRow(
                icon: Icons.opacity,
                title: 'Intensidad',
                desc: 'Qué tan visible es el efecto sobre el menú',
                child: SegmentedButton<SidebarEffectIntensity>(
                  showSelectedIcon: false,
                  segments: [
                    for (final intensity in SidebarEffectIntensity.values)
                      ButtonSegment(
                        value: intensity,
                        label: Text(
                          intensity.label,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  selected: {_sidebarEffect.intensity},
                  onSelectionChanged: _sidebarEffect.type == SidebarEffectType.none
                      ? null
                      : (selection) => _updateSidebarEffect(
                            _sidebarEffect.copyWith(intensity: selection.first),
                          ),
                ),
              ),
              _buildRow(
                icon: Icons.motion_photos_on_outlined,
                title: 'Animación',
                desc: 'Desactivar para dejar el efecto fijo y ahorrar recursos',
                child: Switch(
                  value: _sidebarEffect.animated,
                  onChanged: _sidebarEffect.type == SidebarEffectType.none
                      ? null
                      : (value) => _updateSidebarEffect(
                            _sidebarEffect.copyWith(animated: value),
                          ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fieldWithAction(Widget field, Widget action) {
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: field),
        ),
        const SizedBox(width: 10),
        action,
      ],
    );
  }

  Future<void> _showReceiptPreview() async {
    final schoolName = _schoolNameCtrl.text.trim().isEmpty
        ? kAppName
        : _schoolNameCtrl.text.trim();
    final receivedBy = _receivedCtrl.text.trim();
    final fineAmount = double.tryParse(_fineCtrl.text.trim()) ?? 0;
    final now = DateTime.now();
    final payment = PaymentWithStudent(
      id: 1,
      studentId: 1,
      amount: 460,
      paymentDate: '${now.year}-${now.month.toString().padLeft(2, '0')}'
          '-${now.day.toString().padLeft(2, '0')}',
      month: _monthNames[now.month - 1],
      year: now.year,
      studentName: 'María Fernanda López Gutiérrez',
    );

    await showReceiptViewer(
      context,
      title: 'Vista previa del recibo',
      receipt: ReceiptTemplate(
        payment: payment,
        schoolName: schoolName,
        receivedBy: receivedBy,
        fineAmount: fineAmount,
        logoDataUrl: _logoUrl,
      ),
    );
  }

  Future<void> _showLogoPreview() async {
    final hasLogo = _logoUrl != null && _logoUrl!.isNotEmpty;
    Widget fallback() => Image.asset(
          'assets/receipt/ela_emblem.png',
          fit: BoxFit.contain,
          width: 340,
          height: 340,
        );
    final logo = Container(
      width: 340,
      height: 340,
      color: Colors.white,
      padding: const EdgeInsets.all(18),
      child: hasLogo
          ? Image.memory(
              base64Decode(_logoUrl!.split(',').last),
              fit: BoxFit.contain,
              width: 340,
              height: 340,
              errorBuilder: (_, _, _) => fallback(),
            )
          : fallback(),
    );
    await showReceiptViewer(
      context,
      title: 'Logo de la Academia',
      eyebrow: 'LOGO PARA RECIBOS',
      hint: 'Pellizca para ampliar',
      receipt: logo,
    );
  }

  Widget _buildPrinterTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: _isNarrow ? 0 : 40, vertical: _isNarrow ? 8 : 32),
      child: _SettingsCard(
        flat: _isNarrow,
        children: [
          _buildRow(
            icon: Icons.print_outlined,
            title: 'Impresora de Recibos',
            desc: _selectedPrinter ?? 'Usar predeterminada del sistema',
            child: _Column(
              children: [
                SizedBox(
                  width: 260,
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedPrinter,
                    isExpanded: true,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: const OutlineInputBorder(),
                      hintText: _loadingPrinters
                          ? 'Cargando...'
                          : 'Seleccionar impresora...',
                    ),
                    items: [
                      const DropdownMenuItem<String>(
                        value: null,
                        child: Text('Predeterminada del sistema', style: TextStyle(fontSize: 12)),
                      ),
                      if (!_loadingPrinters)
                        ..._printers.map((p) => DropdownMenuItem(
                          value: p,
                          child: Text(p, style: const TextStyle(fontSize: 12)),
                        )),
                    ],
                    onChanged: _loadingPrinters ? null : _handlePrinterChange,
                  ),
                ),
                if (_printerSaved) ...[
                  const SizedBox(height: 4),
                  const _CheckIcon(),
                ],
                if (!_loadingPrinters && _printers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('No se encontraron impresoras',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.error)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsAppTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: _isNarrow ? 0 : 40, vertical: _isNarrow ? 8 : 32),
      child: _SettingsCard(
        flat: _isNarrow,
        children: [
          _buildRow(
            icon: Icons.message_outlined,
            title: 'Límite diario',
            desc: 'Máximo de mensajes por día (0 = ilimitado)',
            child: _Column(
              children: [
                SizedBox(
                  width: _isNarrow ? double.infinity : 100,
                  child: TextField(
                    controller: _dailyLimitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          _buildRow(
            icon: Icons.access_time,
            title: 'Ventana horaria',
            desc: 'Solo enviar mensajes entre estas horas',
            child: _Column(
              children: [
                if (_isNarrow)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _hourStartCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            hintText: '8',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('a', style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant)),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _hourEndCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            hintText: '20',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('hrs', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 70,
                        child: TextField(
                          controller: _hourStartCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            hintText: '8',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('a', style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant)),
                      ),
                      SizedBox(
                        width: 70,
                        child: TextField(
                          controller: _hourEndCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            hintText: '20',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('hrs', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(_isNarrow ? 16 : 74, 0, _isNarrow ? 16 : 24, 16),
            child: Row(
              children: [
                if (_isNarrow)
                  Expanded(
                    child: _SaveButton(
                      saving: _waSaving,
                      saved: _waSaved,
                      onPressed: _saveWhatsAppConfig,
                    ),
                  )
                else
                  _SaveButton(
                    saving: _waSaving,
                    saved: _waSaved,
                    onPressed: _saveWhatsAppConfig,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: _isNarrow ? 0 : 40, vertical: _isNarrow ? 8 : 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsCard(
            flat: _isNarrow,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SectionTitle(
                      icon: Icons.folder_outlined,
                      title: 'Carpeta de respaldos',
                      subtitle: _backupPath.isEmpty ? 'Documents/ELA Academy/Backups' : _backupPath,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: _isNarrow
                          ? AppControlStack(
                              children: [
                                SizedBox(
                                  height: 38,
                                  child: FilledButton.icon(
                                    onPressed: _backupBusy ? null : _createBackup,
                                    icon: _backupBusy
                                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                        : const AppIcon(Icons.save_alt, size: 18),
                                    label: Text(_backupBusy ? 'Guardando...' : 'Crear respaldo ahora'),
                                  ),
                                ),
                                SizedBox(
                                  height: 38,
                                  child: OutlinedButton.icon(
                                    onPressed: _backupPath.isEmpty ? null : _openBackupsFolder,
                                    icon: const AppIcon(Icons.folder_open, size: 18),
                                    label: const Text('Abrir carpeta'),
                                  ),
                                ),
                              ],
                            )
                          : Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                SizedBox(
                                  height: 38,
                                  child: FilledButton.icon(
                                    onPressed: _backupBusy ? null : _createBackup,
                                    icon: _backupBusy
                                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                        : const AppIcon(Icons.save_alt, size: 18),
                                    label: Text(_backupBusy ? 'Guardando...' : 'Crear respaldo ahora'),
                                  ),
                                ),
                                SizedBox(
                                  height: 38,
                                  child: OutlinedButton.icon(
                                    onPressed: _backupPath.isEmpty ? null : _openBackupsFolder,
                                    icon: const AppIcon(Icons.folder_open, size: 18),
                                    label: const Text('Abrir carpeta'),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SettingsCard(
            flat: _isNarrow,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SectionTitle(
                      icon: Icons.file_download_outlined,
                      title: 'Importar base de datos',
                      subtitle: 'Selecciona un archivo .db y elige qué tablas importar',
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              height: 38,
                              child: OutlinedButton.icon(
                                onPressed: _backupBusy ? null : _pickBackupFile,
                                icon: const AppIcon(Icons.folder_zip_outlined, size: 18),
                                label: const Text('Seleccionar archivo…'),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Los registros existentes no se sobrescriben: los duplicados se omiten.',
                            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SettingsCard(
            flat: _isNarrow,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SectionTitle(
                      icon: Icons.history,
                      title: 'Respaldos disponibles',
                      subtitle: 'Toca un respaldo para importar sus tablas',
                    ),
                    if (_backups.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        child: Text(
                          'Todavía no hay respaldos en la carpeta.',
                          style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                        ),
                      )
                    else
                      ..._backups.map((file) {
                        final stat = file.statSync();
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: ListTile(
                            dense: true,
                            leading: AppIcon(Icons.storage_outlined, size: 20, color: theme.colorScheme.primary),
                            title: Text(file.uri.pathSegments.last, style: const TextStyle(fontSize: 13)),
                            subtitle: Text(
                              '${_formatBackupDate(stat.modified)} · ${_formatSize(stat.size)}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const AppIcon(Icons.upload_file_outlined, size: 18),
                            onTap: _backupBusy ? null : () => _inspectBackup(file.path),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatBackupDate(DateTime d) => formatDateTime(d);

  void _backupSnack(String message, {bool error = false}) {
    if (!mounted) return;
    if (error) {
      AppSnack.error(context, message);
    } else {
      AppSnack.success(context, message);
    }
  }

  Future<void> _loadBackups() async {
    try {
      final dir = await BackupService.backupsDirectory();
      final files = await BackupService.listBackups();
      if (!mounted) return;
      setState(() {
        _backupPath = dir.path;
        _backups = files;
      });
    } catch (_) {}
  }

  Future<void> _createBackup() async {
    setState(() => _backupBusy = true);
    try {
      final file = await BackupService.exportBackup();
      await _loadBackups();
      _backupSnack('Respaldo creado: ${file.uri.pathSegments.last}');
    } catch (e) {
      _backupSnack('No se pudo crear el respaldo: $e', error: true);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _openBackupsFolder() async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', [_backupPath.replaceAll('/', '\\')]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [_backupPath]);
      } else {
        await Process.run('xdg-open', [_backupPath]);
      }
    } catch (e) {
      _backupSnack('No se pudo abrir la carpeta: $e', error: true);
    }
  }

  Future<void> _pickBackupFile() async {
    try {
      final dir = await BackupService.backupsDirectory();
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Seleccionar base de datos',
        initialDirectory: dir.path,
        type: FileType.custom,
        allowedExtensions: ['db', 'sqlite', 'sqlite3'],
      );
      if (picked == null || picked.files.isEmpty) return;
      final path = picked.files.first.path;
      if (path == null || path.isEmpty) return;
      await _inspectBackup(path);
    } catch (e) {
      _backupSnack('No se pudo abrir el archivo: $e', error: true);
    }
  }

  Future<void> _inspectBackup(String path) async {
    setState(() => _backupBusy = true);
    try {
      final inspection = await BackupService.inspect(path);
      if (!mounted) return;
      if (inspection.supportedTables.isEmpty) {
        _backupSnack('El archivo no contiene tablas compatibles', error: true);
        return;
      }
      _showImportDialog(inspection);
    } catch (e) {
      _backupSnack('No se pudo leer el archivo: $e', error: true);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  void _showImportDialog(BackupInspection inspection) {
    final selected = inspection.supportedTables.map((t) => t.name).toSet();
    var importing = false;
    final theme = Theme.of(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) {
          final chosen = inspection.tables.where((t) => selected.contains(t.name)).toList();
          final rows = chosen.fold<int>(0, (sum, t) => sum + t.rows);
          return AppDialogFrame(
            title: 'Importar base de datos',
            subtitle: inspection.path.split(RegExp(r'[\\/]')).last,
            icon: Icons.restore_page_outlined,
            maxWidth: 620,
            content: SizedBox(
              height: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Elige qué quieres importar. Los duplicados se omiten.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: inspection.tables.length,
                      itemBuilder: (context, i) {
                        final table = inspection.tables[i];
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: selected.contains(table.name),
                          onChanged: (table.supported && !importing)
                              ? (v) => setDState(() {
                                    if (v == true) {
                                      selected.add(table.name);
                                    } else {
                                      selected.remove(table.name);
                                    }
                                  })
                              : null,
                          title: Text('${table.name}  ·  ${table.rows} fila(s)',
                              style: theme.textTheme.bodySmall),
                          subtitle: Text(
                            table.supported ? table.note : 'No compatible — ${table.note}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: table.supported
                                  ? theme.colorScheme.onSurfaceVariant
                                  : theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.6),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.sm),
                    child: Text(
                      '$rows fila(s) en ${selected.length} tabla(s) seleccionada(s)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: importing ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: (importing || selected.isEmpty)
                    ? null
                    : () async {
                        setDState(() => importing = true);
                        final summary = await BackupService.importTables(inspection.path, selected);
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        await Future<void>.delayed(Duration.zero);
                        _showImportResult(summary);
                      },
                child: Text(importing ? 'Importando...' : 'Importar ${selected.length}'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showImportResult(ImportSummary summary) {
    if (!mounted) return;
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    showAppDialog(
      context,
      title: 'Importación completada',
      icon: Icons.check_circle_outline,
      maxWidth: 520,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(summary.summary,
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (summary.messages.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: summary.messages
                      .take(40)
                      .map((m) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(m,
                                style: theme.textTheme.labelSmall?.copyWith(color: colors.danger)),
                          ))
                      .toList(),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => closeAppDialog(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Widget _buildDangerTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: _isNarrow ? 0 : 40, vertical: _isNarrow ? 8 : 32),
      child: AppCard(
        padding: EdgeInsets.all(_isNarrow ? 16 : 20),
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderColor: theme.colorScheme.error.withValues(alpha: 0.25),
        child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 500) {
                return Row(
                  children: [
                    Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.error.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: AppIcon(Icons.warning_amber_rounded, color: theme.colorScheme.error, size: 22),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Restaurar a cero',
                              style: TextStyle(fontWeight: FontWeight.w700, color: theme.colorScheme.error, fontSize: 14)),
                          const SizedBox(height: 4),
                          Text('Borra todos los datos locales. Esta acción no se puede deshacer.',
                              style: TextStyle(fontSize: 12, color: theme.colorScheme.onErrorContainer)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      height: 36,
                      child: FilledButton(
                        onPressed: _resetting ? null : _handleFactoryReset,
                        style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
                        child: Text(_resetting ? 'Restaurando...' : 'Restaurar a cero',
                            style: const TextStyle(fontSize: 13)),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40, height: 40,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: AppIcon(Icons.warning_amber_rounded, color: theme.colorScheme.error, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Restaurar a cero',
                                style: TextStyle(fontWeight: FontWeight.w700, color: theme.colorScheme.error, fontSize: 14)),
                            const SizedBox(height: 2),
                            Text('Borra todos los datos locales. Esta acción no se puede deshacer.',
                                style: TextStyle(fontSize: 12, color: theme.colorScheme.onErrorContainer)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 36,
                    child: FilledButton(
                      onPressed: _resetting ? null : _handleFactoryReset,
                      style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
                      child: Text(_resetting ? 'Restaurando...' : 'Restaurar a cero',
                          style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              );
            },
          ),
      ),
    );
  }

  bool get _isNarrow => MediaQuery.of(context).size.width < 600;

  bool get _isWindows => !kIsWeb && Platform.isWindows;

  bool get _autoStartSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  File get _linuxAutoStartFile => File(
      '${Platform.environment['HOME'] ?? ''}/.config/autostart/ela_academy.desktop');

  Widget _buildRow({
    required IconData icon,
    required String title,
    required String desc,
    required Widget child,
  }) {
    final t = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        return Padding(
          padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 16, isWide ? 24 : 16, 16),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: t.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: AppIcon(icon, size: 18, color: t.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 1),
                          Text(desc, style: TextStyle(fontSize: 12, color: t.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: child,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: t.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: AppIcon(icon, size: 18, color: t.colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 1),
                              Text(desc, style: TextStyle(fontSize: 12, color: t.colorScheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    child,
                  ],
                ),
        );
      },
    );
  }
}

class _NavActiveStylePicker extends StatelessWidget {
  const _NavActiveStylePicker({required this.style, required this.onChanged});

  final NavActiveStyle style;
  final ValueChanged<NavActiveStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: AppIcon(
                  Icons.touch_app_outlined,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Estilo del ítem activo',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Cómo se resalta la página seleccionada en el menú',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final option in NavActiveStyle.values)
                Tooltip(
                  message: option.description,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => onChanged(option),
                      borderRadius: BorderRadius.circular(14),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 112,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: style == option
                              ? Color.alphaBlend(
                                  cs.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                                  cs.surface,
                                )
                              : cs.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: style == option
                                ? cs.primary.withValues(alpha: 0.65)
                                : cs.outlineVariant.withValues(alpha: 0.7),
                            width: style == option ? 1.4 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              height: 52,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: cs.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: cs.outlineVariant.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      if (option == NavActiveStyle.minimal ||
                                          option == NavActiveStyle.halo)
                                        const SizedBox.shrink()
                                      else
                                        Positioned.fill(
                                          child: NavActiveIndicator(
                                            style: option,
                                            expanded: true,
                                          ),
                                        ),
                                      if (option == NavActiveStyle.halo)
                                        Container(
                                          width: 34,
                                          height: 34,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: RadialGradient(
                                              colors: [
                                                cs.primary.withValues(alpha: 0.32),
                                                cs.primary.withValues(alpha: 0),
                                              ],
                                            ),
                                          ),
                                        ),
                                      Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          AppIcon(
                                            option.icon,
                                            size: 18,
                                            color: switch (option) {
                                              NavActiveStyle.gradient => cs.onPrimary,
                                              NavActiveStyle.classic =>
                                                cs.onSecondaryContainer,
                                              _ => cs.primary,
                                            },
                                          ),
                                          if (option == NavActiveStyle.minimal) ...[
                                            const SizedBox(height: 3),
                                            Container(
                                              width: 5,
                                              height: 5,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: cs.primary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: style == option
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: style == option ? cs.primary : cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SidebarEffectPicker extends StatelessWidget {
  const _SidebarEffectPicker({required this.settings, required this.onChanged});

  final SidebarEffectSettings settings;
  final ValueChanged<SidebarEffectSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: AppIcon(
                  Icons.palette_outlined,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Efecto del menú lateral',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Fondo decorativo del menú de navegación (escritorio y Android)',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final type in SidebarEffectType.values)
                _SidebarEffectOption(
                  type: type,
                  selected: settings.type == type,
                  previewSettings: settings.copyWith(type: type, animated: false),
                  onTap: () => onChanged(settings.copyWith(type: type)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SidebarEffectOption extends StatelessWidget {
  const _SidebarEffectOption({
    required this.type,
    required this.selected,
    required this.previewSettings,
    required this.onTap,
  });

  final SidebarEffectType type;
  final bool selected;
  final SidebarEffectSettings previewSettings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Tooltip(
      message: type.description,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 112,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: selected
                  ? Color.alphaBlend(
                      cs.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                      cs.surface,
                    )
                  : cs.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? cs.primary.withValues(alpha: 0.65)
                    : cs.outlineVariant.withValues(alpha: 0.7),
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 52,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: cs.surface,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.alphaBlend(
                            cs.primary.withValues(alpha: isDark ? 0.12 : 0.07),
                            cs.surface,
                          ),
                          cs.surface,
                          Color.alphaBlend(
                            cs.tertiary.withValues(alpha: isDark ? 0.08 : 0.05),
                            cs.surface,
                          ),
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: SidebarEffectBackground(
                      settings: previewSettings,
                      focusFraction: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppIcon(
                      type.icon,
                      size: 14,
                      color: selected ? cs.primary : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? cs.primary : cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final ThemeData theme;
  final String text;
  final bool narrow;
  const _GroupLabel({required this.theme, required this.text, required this.narrow});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 2, 0, narrow ? 16 : 2, 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;
  final bool flat;
  const _SettingsCard({required this.children, this.flat = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final body = Column(
      children: List.generate(children.length, (i) {
        return Column(
          children: [
            if (i > 0)
              Padding(
                padding: EdgeInsets.only(left: flat ? 16 : 74),
                child: Divider(height: 1, color: t.colorScheme.outlineVariant.withValues(alpha: 0.4)),
              ),
            children[i],
          ],
        );
      }),
    );
    if (flat) {
      return Container(
        decoration: BoxDecoration(
          color: t.colorScheme.surface,
          border: Border(
            top: BorderSide(color: t.colorScheme.outlineVariant.withValues(alpha: 0.5)),
            bottom: BorderSide(color: t.colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
        ),
        child: body,
      );
    }
    return AppCard(
      padding: EdgeInsets.zero,
      elevated: false,
      child: body,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _SectionTitle({required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: AppIcon(icon, size: 18, color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: t.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Column extends StatelessWidget {
  final List<Widget> children;
  const _Column({required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

class _SaveButton extends StatelessWidget {
  final bool saving;
  final bool saved;
  final VoidCallback onPressed;

  const _SaveButton({required this.saving, required this.saved, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 32,
          child: FilledButton.tonalIcon(
            onPressed: saving ? null : onPressed,
            icon: saving
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const SizedBox(width: 14),
            label: const Text('Guardar', style: TextStyle(fontSize: 12)),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
        ),
        if (saved) ...[
          const SizedBox(width: 8),
          const _CheckIcon(),
        ],
      ],
    );
  }
}

class _SmallButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  const _SmallButton({required this.onPressed, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: const AppIcon(Icons.upload_outlined, size: 16),
        label: child,
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
      ),
    );
  }
}

class _SmallOutlinedButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  const _SmallOutlinedButton({required this.onPressed, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
        child: child,
      ),
    );
  }
}

class _CheckIcon extends StatelessWidget {
  const _CheckIcon();

  @override
  Widget build(BuildContext context) {
    return AppIcon(Icons.check, size: 18, color: AppColors.of(context).success);
  }
}

class _LogoPreview extends StatelessWidget {
  final String? logoUrl;
  final VoidCallback? onTap;
  const _LogoPreview({required this.logoUrl, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = Container(
      width: 80, height: 44,
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(6),
        color: theme.colorScheme.surfaceContainerLowest,
      ),
      child: logoUrl != null && logoUrl!.isNotEmpty
          ? ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.memory(
                base64Decode(logoUrl!.split(',').last),
                fit: BoxFit.contain,
                width: 80, height: 44,
                errorBuilder: (_, _, _) => Image.asset(
                  'assets/receipt/ela_emblem.png',
                  fit: BoxFit.contain,
                  width: 80,
                  height: 44,
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(3),
              child: Image.asset(
                'assets/receipt/ela_emblem.png',
                fit: BoxFit.contain,
                width: 80,
                height: 44,
              ),
            ),
    );
    if (onTap == null) return preview;
    return Tooltip(
      message: 'Ver logo más grande',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: preview,
        ),
      ),
    );
  }
}

class _PriceInput extends StatelessWidget {
  final TextEditingController controller;
  final String? hintText;
  const _PriceInput({required this.controller, this.hintText});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: SizedBox(
      width: double.infinity,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          hintText: hintText,
          prefixText: 'C\$ ',
          prefixStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
      ),
    );
  }
}
