import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/sync_provider.dart';
import '../../utils/date_format.dart';
import '../design/app_dialog.dart';
import '../design/app_tokens.dart';

Future<void> showSyncHistoryDialog(BuildContext context) {
  final isMobile = MediaQuery.sizeOf(context).width < 600;
  if (isMobile) {
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => const _SyncHistoryPage(), fullscreenDialog: true),
    );
  }
  return showDialog(
    context: context,
    builder: (_) => const _SyncHistoryDialog(),
  );
}

class _SyncHistoryPage extends ConsumerWidget {
  const _SyncHistoryPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(syncStateProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sincronización'),
        leading: const CloseButton(),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _body(context, theme, state)),
            _actionsBar(context, ref, state),
          ],
        ),
      ),
    );
  }
}

class _SyncHistoryDialog extends ConsumerWidget {
  const _SyncHistoryDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(syncStateProvider);

    return AppDialogFrame(
      title: 'Historial de sincronización',
      subtitle: state.realtime ? 'Tiempo real conectado' : 'Tiempo real sin conexión',
      icon: Icons.history,
      maxWidth: 540,
      content: SizedBox(
        height: 400,
        child: _body(context, theme, state),
      ),
      actions: [
        _resyncButton(context, ref, state),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          onPressed: state.syncing
              ? null
              : () => ref.read(syncStateProvider.notifier).syncNow(),
          icon: state.syncing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync, size: 18),
          label: Text(state.syncing ? 'Sincronizando...' : 'Sincronizar ahora'),
        ),
      ],
    );
  }
}

Widget _resyncButton(BuildContext context, WidgetRef ref, SyncState state,
    {bool compact = false}) {
  return TextButton.icon(
    onPressed: state.syncing
        ? null
        : () async {
            final ok = await showAppDialog<bool>(
              context,
              title: 'Reenviar todo',
              subtitle: 'Fuerza una subida completa al servidor',
              icon: Icons.cloud_upload_outlined,
              maxWidth: 420,
              content: const Text(
                'Se enviarán de nuevo todos los registros locales al servidor, '
                'sin importar cuándo se modificaron.\n\n'
                'Úsalo si otro dispositivo no ve datos que aquí sí existen. '
                'Puede tardar más que una sincronización normal.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Reenviar'),
                ),
              ],
            );
            if (ok != true) return;
            await ref.read(syncStateProvider.notifier).resyncAll();
          },
    icon: const Icon(Icons.cloud_upload_outlined, size: 16),
    label: Text('Reenviar todo', style: TextStyle(fontSize: compact ? 12 : 14)),
  );
}

Widget _actionsBar(BuildContext context, WidgetRef ref, SyncState state) {
  final theme = Theme.of(context);
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    decoration: BoxDecoration(
      color: theme.colorScheme.surface,
      border: Border(top: BorderSide(color: theme.dividerColor)),
    ),
    child: SafeArea(
      top: false,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        children: [
          _resyncButton(context, ref, state, compact: true),
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Cerrar', style: TextStyle(fontSize: 12)),
          ),
          FilledButton.icon(
            onPressed: state.syncing
                ? null
                : () => ref.read(syncStateProvider.notifier).syncNow(),
            icon: state.syncing
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync, size: 16),
            label: Text(state.syncing ? 'Sincronizando...' : 'Sincronizar ahora',
                style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    ),
  );
}

Widget _body(BuildContext context, ThemeData theme, SyncState state) {
  final colors = AppColors.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: AppSpace.sm),
        child: Row(
          children: [
            Icon(
              state.realtime ? Icons.bolt : Icons.cloud_off_outlined,
              size: 16,
              color: state.realtime ? colors.success : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpace.xs),
            Text(
              state.realtime ? 'Tiempo real conectado' : 'Tiempo real sin conexión',
              style: theme.textTheme.labelSmall?.copyWith(
                color: state.realtime ? colors.success : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      if (state.lastError != null) ...[
        const SizedBox(height: AppSpace.sm),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm,
            vertical: AppSpace.sm,
          ),
          decoration: BoxDecoration(
            color: colors.dangerSurface,
            borderRadius: AppRadius.inputBorder,
            border: Border.all(color: colors.danger.withValues(alpha: 0.25)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 15, color: colors.danger),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  state.lastError!,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: AppSpace.md),
      const Divider(height: 1),
      Expanded(
        child: state.history.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history_toggle_off,
                        size: 40,
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
                    const SizedBox(height: AppSpace.sm),
                    Text('Sin sincronizaciones registradas',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        )),
                  ],
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                itemCount: state.history.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: theme.dividerColor),
                itemBuilder: (context, i) {
                  final entry = state.history[i];
                  final failed = entry.error != null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          failed ? Icons.error_outline : Icons.check_circle_outline,
                          size: 18,
                          color: failed ? colors.danger : colors.success,
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                formatDateTime(entry.time.toLocal()),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                failed
                                    ? entry.error!
                                    : '${entry.pushed} enviado(s) · ${entry.pulled} recibido(s)',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: failed
                                      ? colors.danger
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    ],
  );
}
