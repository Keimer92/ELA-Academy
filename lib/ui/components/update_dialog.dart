import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../services/app_version.dart';
import '../../services/update_service.dart';
import '../design/app_badge.dart';
import '../design/app_dialog.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Modal informativo cuando la comprobación confirma que ya se tiene la
/// última versión. Sigue el marco visual común de los diálogos de la app.
Future<void> showUpToDateDialog(
  BuildContext context, {
  String? versionLabel,
}) {
  final colors = AppColors.of(context);
  final theme = Theme.of(context);
  final version = (versionLabel ?? '').trim();
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => AppDialogFrame(
      title: 'Ya tienes la última versión',
      subtitle: 'Actualizaciones',
      icon: Icons.verified_rounded,
      maxWidth: 420,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: colors.successSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Row(
              children: [
                AppIcon(
                  Icons.check_circle_rounded,
                  color: colors.success,
                  size: 28,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Tu aplicación está actualizada',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (version.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Versión instalada: $version',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            'No hay actualizaciones disponibles por el momento.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => closeAppDialog(dialogCtx),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
}

/// Diálogo de actualización: muestra las notas de la versión y permite
/// descargar y aplicar el paquete de la plataforma actual.
Future<void> showUpdateDialog(BuildContext context, UpdateCheckResult result) {
  final info = result.info;
  if (info == null) return Future<void>.value();
  return showDialog<void>(
    context: context,
    barrierDismissible: !result.mandatory,
    builder: (_) => _UpdateDialog(info: info, mandatory: result.mandatory),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info, required this.mandatory});

  final UpdateInfo info;
  final bool mandatory;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _error;
  String? _notice;

  UpdateInfo get _info => widget.info;

  Future<void> _start() async {
    // En Android la descarga va a la barra de notificaciones del sistema y la
    // instalación/reinicio se hacen solos; no se mantiene un modal abierto.
    if (Platform.isAndroid) {
      try {
        await UpdateService.startAndroidBackgroundDownload(_info);
        if (!mounted) return;
        final navContext = appNavigatorKey.currentContext;
        Navigator.of(context).pop();
        if (navContext != null && navContext.mounted) {
          AppSnack.info(
            navContext,
            'Descargando la actualización en las notificaciones. Puedes seguir usando la app.',
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = e is UpdateException ? e.message : 'No se pudo actualizar: $e';
        });
      }
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
      _notice = null;
    });
    try {
      final file = await UpdateService.download(
        _info,
        onProgress: (value) {
          if (!mounted) return;
          setState(() => _progress = value);
        },
      );
      if (!mounted) return;
      final started = await UpdateService.apply(file);
      if (!mounted) return;
      if (!started) {
        // Se abrieron los Ajustes de Android para permitir la instalación; al
        // volver con el permiso, la app relanza el instalador automáticamente.
        setState(() {
          _downloading = false;
          _progress = 0;
          _notice =
              'Habilita «Instalar apps desconocidas» para ELA Academy y vuelve a la app: el instalador se abrirá automáticamente.';
        });
        return;
      }
      // En Windows la app se cierra aquí; en Android ya se abrió el instalador.
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = e is UpdateException ? e.message : 'No se pudo actualizar: $e';
      });
    }
  }

  Future<void> _skip() async {
    await UpdateService.skip(_info);
    if (mounted) Navigator.of(context).pop();
  }

  void _later() {
    UpdateService.postpone(_info);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final package = _info.packageForPlatform;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppBadge('Instalada: ${_installed ?? '…'}', tone: AppTone.neutral),
            AppIcon(Icons.arrow_forward_rounded,
                size: 14, color: theme.colorScheme.onSurfaceVariant),
            AppBadge('Nueva: ${_info.label}', tone: AppTone.success),
          ],
        ),
        if (_info.notes.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          Text('Novedades',
              style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: AppSpace.sm),
          for (final note in _info.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(note, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ],
        if (package != null) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            '${_formatSize(package.size)} · ${Platform.isWindows ? 'instalador de Windows' : Platform.isAndroid ? 'APK de Android' : Platform.isLinux ? 'paquete de Linux (.tar.gz)' : 'paquete'}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (widget.mandatory) ...[
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: colors.warningSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Text(
              'Esta versión es obligatoria: incluye cambios necesarios para seguir usando la app.',
              style: theme.textTheme.labelSmall?.copyWith(color: colors.warning),
            ),
          ),
        ],
        if (_downloading) ...[
          const SizedBox(height: AppSpace.lg),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: _progress == 0 ? null : _progress,
              minHeight: 6,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            _progress == 0
                ? 'Conectando…'
                : 'Descargando ${(_progress * 100).toStringAsFixed(0)}%',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (_notice != null) ...[
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: colors.warningSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(Icons.info_outline, size: 18, color: colors.warning),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    _notice!,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.warning),
                  ),
                ),
              ],
            ),
          ),
        ],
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
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    return AppDialogFrame(
      title: 'Actualización disponible',
      subtitle: 'Versión ${_info.label}',
      icon: Icons.system_update_alt_rounded,
      maxWidth: 460,
      content: body,
      actions: [
        if (!widget.mandatory && !_downloading) ...[
          TextButton(
            onPressed: _skip,
            child: const Text('Omitir esta versión'),
          ),
          TextButton(
            onPressed: _later,
            child: const Text('Más tarde'),
          ),
        ],
        FilledButton(
          onPressed: _downloading || package == null ? null : _start,
          child: _downloading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Actualizar ahora'),
        ),
      ],
    );
  }

  String? _installed;

  @override
  void initState() {
    super.initState();
    _loadInstalled();
  }

  Future<void> _loadInstalled() async {
    final name = await AppVersion.load();
    final build = await AppVersion.loadBuild();
    if (!mounted) return;
    setState(() => _installed = '$name ($build)');
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return 'Tamaño desconocido';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}
