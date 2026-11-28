import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../services/sync_provider.dart';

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
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('Sincronización', style: TextStyle(fontSize: 16)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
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

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.history, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          const Text('Historial de sincronización'),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      content: SizedBox(
        width: 540,
        height: 420,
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
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Reenviar todo'),
                content: const Text(
                  'Se enviarán de nuevo todos los registros locales al servidor, '
                  'sin importar cuándo se modificaron.\n\n'
                  'Úsalo si otro dispositivo no ve datos que aquí sí existen. '
                  'Puede tardar más que una sincronización normal.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Reenviar'),
                  ),
                ],
              ),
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
  final formatter = DateFormat('dd/MM/yyyy · HH:mm');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
        child: Row(
          children: [
            Icon(
              state.realtime ? Icons.bolt : Icons.cloud_off_outlined,
              size: 16,
              color: state.realtime ? Colors.green : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              state.realtime ? 'Tiempo real conectado' : 'Tiempo real sin conexión',
              style: TextStyle(
                fontSize: 12,
                color: state.realtime ? Colors.green.shade700 : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      if (state.lastError != null) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.red.withValues(alpha: 0.25)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 15, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  state.lastError!,
                  style: TextStyle(fontSize: 11.5, color: Colors.red.shade700),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 12),
      const Divider(height: 1),
      Expanded(
        child: state.history.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history_toggle_off,
                        size: 40, color: theme.colorScheme.onSurfaceVariant.withAlpha(120)),
                    const SizedBox(height: 10),
                    Text('Sin sincronizaciones registradas',
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: state.history.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: theme.dividerColor),
                itemBuilder: (context, i) {
                  final entry = state.history[i];
                  final failed = entry.error != null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          failed ? Icons.error_outline : Icons.check_circle_outline,
                          size: 18,
                          color: failed ? Colors.red : Colors.green,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                formatter.format(entry.time.toLocal()),
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                failed
                                    ? entry.error!
                                    : '${entry.pushed} enviado(s) · ${entry.pulled} recibido(s)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: failed
                                      ? Colors.red.shade700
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
