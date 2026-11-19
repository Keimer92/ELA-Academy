import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../services/sync_provider.dart';

Future<void> showSyncHistoryDialog(BuildContext context) {
  return showDialog(
    context: context,
    builder: (_) => const _SyncHistoryDialog(),
  );
}

class _SyncHistoryDialog extends ConsumerWidget {
  const _SyncHistoryDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(syncStateProvider);
    final formatter = DateFormat('dd/MM/yyyy · HH:mm');

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.history, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          const Text('Historial de sincronización'),
        ],
      ),
      content: SizedBox(
        width: 540,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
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
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            context.go('/cloud-setup');
          },
          icon: const Icon(Icons.cloud_outlined, size: 16),
          label: const Text('Conexión'),
        ),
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
