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
        height: 440,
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

/// Orden y etiqueta legible de cada tabla sincronizada.
const _entityOrder = <String>[
  'users',
  'curso',
  'level',
  'modality',
  'student',
  'student_curso_history',
  'student_teacher_history',
  'attendance',
  'payment',
  'grade',
  'payment_exemption',
  'settings',
];

const _entityLabels = <String, String>{
  'users': 'Personas y profesores',
  'curso': 'Cursos',
  'level': 'Niveles',
  'modality': 'Modalidades',
  'student': 'Estudiantes',
  'student_curso_history': 'Historial de cursos',
  'student_teacher_history': 'Historial de profesores',
  'attendance': 'Asistencias',
  'payment': 'Pagos',
  'grade': 'Notas',
  'payment_exemption': 'Exoneraciones',
  'settings': 'Configuración',
};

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
      _lastSyncTable(context, theme, state),
      const SizedBox(height: AppSpace.md),
      Row(
        children: [
          Text(
            'Historial reciente',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.xs),
      Expanded(
        child: state.history.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history_toggle_off,
                        size: 36,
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
                padding: const EdgeInsets.only(bottom: AppSpace.xs),
                itemCount: state.history.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: theme.dividerColor),
                itemBuilder: (context, i) {
                  final entry = state.history[i];
                  final failed = entry.error != null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          failed ? Icons.error_outline : Icons.check_circle_outline,
                          size: 16,
                          color: failed ? colors.danger : colors.success,
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text(
                            formatDateTime(entry.time.toLocal()),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          failed
                              ? 'Error'
                              : '↑${entry.pushed}  ↓${entry.pulled}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: failed
                                ? colors.danger
                                : theme.colorScheme.onSurfaceVariant,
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

/// Tabla de la última sincronización: qué entidad se envió o recibió y cuánto.
Widget _lastSyncTable(BuildContext context, ThemeData theme, SyncState state) {
  final colors = AppColors.of(context);
  final latest = state.history.isNotEmpty ? state.history.first : null;

  if (latest == null || latest.error != null) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Text(
        latest == null
            ? 'Aún no se ha sincronizado nada.'
            : 'La última sincronización falló.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  final keys = <String>{
    ...latest.pushedByTable.keys,
    ...latest.pulledByTable.keys,
    ...latest.deletedByTable.keys,
  };
  final ordered = [
    ..._entityOrder.where(keys.contains),
    ...keys.where((k) => !_entityOrder.contains(k)),
  ];

  final rows = <Widget>[];
  var totalSent = 0;
  var totalRecv = 0;

  Widget line(String label, int sent, int recv, {bool total = false}) {
    final style = theme.textTheme.labelSmall?.copyWith(
      fontSize: 12,
      fontWeight: total ? FontWeight.w700 : FontWeight.w500,
      color: theme.colorScheme.onSurface,
    );
    final dim = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: total ? 4 : 3),
      child: Row(
        children: [
          Expanded(
            flex: 6,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              sent == 0 ? '—' : '$sent',
              textAlign: TextAlign.right,
              style: style?.copyWith(color: sent == 0 ? dim : colors.success),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              recv == 0 ? '—' : '$recv',
              textAlign: TextAlign.right,
              style: style?.copyWith(
                color: recv == 0 ? dim : theme.colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  for (final key in ordered) {
    final sent = latest.pushedByTable[key] ?? 0;
    final recv = (latest.pulledByTable[key] ?? 0) + (latest.deletedByTable[key] ?? 0);
    if (sent == 0 && recv == 0) continue;
    totalSent += sent;
    totalRecv += recv;
    rows.add(line(_entityLabels[key] ?? key, sent, recv));
  }

  return Container(
    padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm, AppSpace.md, AppSpace.sm),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: theme.dividerColor),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Última sincronización',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                formatDateTime(latest.time.toLocal()),
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _tableHeader(theme),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Sin cambios en esta sincronización.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          ...rows,
          Divider(height: 12, color: theme.dividerColor),
          line('Total', totalSent, totalRecv, total: true),
        ],
      ],
    ),
  );
}

Widget _tableHeader(ThemeData theme) {
  final style = theme.textTheme.labelSmall?.copyWith(
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
    color: theme.colorScheme.onSurfaceVariant,
  );
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(flex: 6, child: Text('Entidad', style: style)),
        Expanded(
          flex: 2,
          child: Text('Enviados', textAlign: TextAlign.right, style: style),
        ),
        Expanded(
          flex: 2,
          child: Text('Recibidos', textAlign: TextAlign.right, style: style),
        ),
      ],
    ),
  );
}

