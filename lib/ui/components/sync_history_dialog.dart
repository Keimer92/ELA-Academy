import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/sync_provider.dart';
import '../../utils/date_format.dart';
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
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (_) => const _SyncHistoryDialog(),
  );
}

/// Cabecera degradada compartida por el diálogo y la página móvil.
Widget _syncHeader(
  BuildContext context, {
  required bool realtime,
  bool showBack = false,
}) {
  final cs = Theme.of(context).colorScheme;
  final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
  return Container(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [cs.primary, headerEnd],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: showBack
          ? const BorderRadius.vertical(bottom: Radius.circular(24))
          : null,
    ),
    child: SafeArea(
      bottom: false,
      top: showBack,
      child: Row(
        children: [
          if (showBack) ...[
            Material(
              color: cs.onPrimary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Icon(Icons.arrow_back_rounded,
                      size: 20, color: cs.onPrimary),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: cs.onPrimary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(Icons.cloud_sync_outlined,
                size: 21, color: cs.onPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Cloudflare D1',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                    color: cs.onPrimary.withValues(alpha: 0.82),
                  ),
                ),
                Text(
                  'Sincronización',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: cs.onPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: cs.onPrimary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              realtime ? 'En línea' : 'Sin conexión',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.onPrimary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SyncHistoryPage extends ConsumerWidget {
  const _SyncHistoryPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncStateProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      body: Column(
        children: [
          _syncHeader(context, realtime: state.realtime, showBack: true),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: _body(context, Theme.of(context), state),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.5)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black
                        .withValues(alpha: isDark ? 0.35 : 0.08),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Cerrar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: state.syncing
                            ? null
                            : () => ref
                                .read(syncStateProvider.notifier)
                                .syncNow(),
                        icon: state.syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: Text(state.syncing
                            ? 'Sincronizando...'
                            : 'Sincronizar ahora'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncHistoryDialog extends ConsumerWidget {
  const _SyncHistoryDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(syncStateProvider);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _syncHeader(context, realtime: state.realtime),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 440),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: _body(context, Theme.of(context), state),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Cerrar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: state.syncing
                            ? null
                            : () => ref
                                .read(syncStateProvider.notifier)
                                .syncNow(),
                        icon: state.syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: Text(state.syncing
                            ? 'Sincronizando...'
                            : 'Sincronizar ahora'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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

