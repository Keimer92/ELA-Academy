import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../database/database.dart';
import 'analytics.dart';
import 'd1_sync.dart';

class SyncHistoryEntry {
  final DateTime time;
  final int pushed;
  final int pulled;
  final String? error;

  /// Desglose por tabla de lo que viajó en este sync (`payment`, `student`…).
  final Map<String, int> pushedByTable;
  final Map<String, int> pulledByTable;
  final Map<String, int> deletedByTable;

  /// Detalle legible de cada cambio (nombre del estudiante, pago, exoneración…).
  final List<D1SyncChange> changes;

  const SyncHistoryEntry({
    required this.time,
    this.pushed = 0,
    this.pulled = 0,
    this.error,
    this.pushedByTable = const {},
    this.pulledByTable = const {},
    this.deletedByTable = const {},
    this.changes = const [],
  });

  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(),
        'p': pushed,
        'u': pulled,
        if (error != null) 'e': error,
        if (pushedByTable.isNotEmpty) 'pt': pushedByTable,
        if (pulledByTable.isNotEmpty) 'ut': pulledByTable,
        if (deletedByTable.isNotEmpty) 'dt': deletedByTable,
        if (changes.isNotEmpty)
          'c': [
            for (final c in changes)
              {'t': c.table, 'd': c.description, 'a': c.action},
          ],
      };

  static Map<String, int> _counts(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    raw.forEach((key, value) {
      if (key is String && value is num) out[key] = value.toInt();
    });
    return out;
  }

  static List<D1SyncChange> _changes(Object? raw) {
    if (raw is! List) return const [];
    final out = <D1SyncChange>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final table = item['t'] as String?;
      final desc = item['d'] as String?;
      final action = item['a'] as String?;
      if (table == null || desc == null || action == null) continue;
      out.add(D1SyncChange(table: table, description: desc, action: action));
    }
    return out;
  }

  factory SyncHistoryEntry.fromJson(Map<String, dynamic> json) {
    return SyncHistoryEntry(
      time: DateTime.tryParse(json['t'] as String? ?? '') ?? DateTime.now(),
      pushed: (json['p'] as num?)?.toInt() ?? 0,
      pulled: (json['u'] as num?)?.toInt() ?? 0,
      error: json['e'] as String?,
      pushedByTable: _counts(json['pt']),
      pulledByTable: _counts(json['ut']),
      deletedByTable: _counts(json['dt']),
      changes: _changes(json['c']),
    );
  }
}

class SyncState {
  final bool syncing;
  final bool pending;
  final bool realtime;
  final DateTime? lastSyncTime;
  final String? lastResult;
  final String? lastError;
  final int lastPushed;
  final int lastPulled;
  final bool autoSyncEnabled;
  final List<SyncHistoryEntry> history;

  const SyncState({
    this.syncing = false,
    this.pending = false,
    this.realtime = false,
    this.lastSyncTime,
    this.lastResult,
    this.lastError,
    this.lastPushed = 0,
    this.lastPulled = 0,
    this.autoSyncEnabled = false,
    this.history = const [],
  });

  SyncState copyWith({
    bool? syncing,
    bool? pending,
    bool? realtime,
    DateTime? lastSyncTime,
    String? lastResult,
    String? lastError,
    int? lastPushed,
    int? lastPulled,
    bool? autoSyncEnabled,
    List<SyncHistoryEntry>? history,
  }) {
    return SyncState(
      syncing: syncing ?? this.syncing,
      pending: pending ?? this.pending,
      realtime: realtime ?? this.realtime,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      lastResult: lastResult ?? this.lastResult,
      lastError: lastError ?? this.lastError,
      lastPushed: lastPushed ?? this.lastPushed,
      lastPulled: lastPulled ?? this.lastPulled,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      history: history ?? this.history,
    );
  }
}

class SyncStateNotifier extends StateNotifier<SyncState> {
  Timer? _debounce;
  Timer? _remoteDebounce;
  D1Socket? _socket;
  String? _socketSignature;
  static const _debounceDuration = Duration(seconds: 3);

  SyncStateNotifier() : super(const SyncState()) {
    dataChangeCallbacks.add(markDirty);
    _loadLastSync();
    _loadHistory();
    _initAutoSync();
    _ensureSocket();
  }

  /// Un sync puede terminar después de que Riverpod destruya el notifier
  /// (cierre de sesión, fin de los tests). `StateNotifier` lanza un error si
  /// se asigna `state` tras `dispose`, así que todo cambio pasa por aquí.
  void _update(SyncState next) {
    if (!mounted) return;
    state = next;
  }

  static const _historyKey = 'sync_history';
  static const _historyLimit = 50;
  List<SyncHistoryEntry> _history = [];

  Future<void> _loadHistory() async {
    try {
      final raw = await getSetting(_historyKey);
      if (!mounted || raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _history = decoded
          .whereType<Map>()
          .map((e) => SyncHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      _update(state.copyWith(history: List.unmodifiable(_history)));
    } catch (_) {}
  }

  Future<void> _recordHistory(SyncHistoryEntry entry) async {
    if (!mounted) return;
    _history.insert(0, entry);
    if (_history.length > _historyLimit) {
      _history = _history.sublist(0, _historyLimit);
    }
    _update(state.copyWith(history: List.unmodifiable(_history)));
    try {
      final d = await getDb();
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [_historyKey, jsonEncode(_history.map((e) => e.toJson()).toList()), now()],
      );
    } catch (_) {}
  }

  Future<void> _loadLastSync() async {
    try {
      final v = await getSetting('last_sync');
      if (!mounted) return;
      if (v != null) {
        _update(state.copyWith(lastSyncTime: DateTime.tryParse(v)));
      }
    } catch (_) {}
  }

  void markDirty() {
    if (!mounted || applyingRemoteChanges) return;
    _debounce?.cancel();
    _debounce = Timer(_debounceDuration, _runSync);
    if (!state.pending && !state.syncing) {
      _update(state.copyWith(pending: true));
    }
  }

  Future<void> syncNow() async {
    _debounce?.cancel();
    await _runSync();
  }

  Future<void> resyncAll() async {
    _debounce?.cancel();
    await D1Config.clearPushCursor();
    await _runSync();
  }

  /// Sync en curso. Varias pantallas pueden pedir "sincroniza ahora" a la vez
  /// (login, chip de la barra, aviso del socket): todas esperan al mismo futuro
  /// en vez de recibir un `return` inmediato y leer la BD antes de tiempo.
  Future<void>? _running;

  Future<void> _runSync() {
    if (!mounted) return Future.value();
    final running = _running;
    if (running != null) return running;
    final future = _doSync();
    _running = future.whenComplete(() => _running = null);
    return _running!;
  }

  Future<void> _doSync() async {
    if (!mounted) return;
    _update(state.copyWith(syncing: true, pending: false, lastError: null));
    if (!await D1Config.isConfigured()) {
      _update(state.copyWith(
        syncing: false,
        pending: false,
        lastError: 'Sincronización no configurada: falta la URL del worker o la clave.',
      ));
      return;
    }
    try {
      final result = await D1SyncEngine().syncNow();
      Analytics.log(
        'cloud sync completed',
        level: result.failed == 0
            ? PostHogLogSeverity.info
            : PostHogLogSeverity.warn,
        attributes: {
          'pushed_count': result.pushed,
          'pulled_count': result.pulled,
          'failed_count': result.failed,
        },
      );
      if (!mounted) return;
      _update(state.copyWith(
        syncing: false,
        pending: false,
        lastSyncTime: DateTime.now(),
        lastResult: result.failed == 0
            ? '${result.pushed} enviados, ${result.pulled} recibidos'
            : '${result.pushed} enviados, ${result.pulled} recibidos, '
                '${result.failed} con conflicto',
        lastPushed: result.pushed,
        lastPulled: result.pulled,
      ));
      _ensureSocket();
      await _recordHistory(SyncHistoryEntry(
        time: DateTime.now(),
        pushed: result.pushed,
        pulled: result.pulled,
        pushedByTable: result.pushedByTable,
        pulledByTable: result.pulledByTable,
        deletedByTable: result.deletedByTable,
        changes: result.changes.length > 60
            ? result.changes.sublist(0, 60)
            : result.changes,
      ));
    } catch (e) {
      debugPrint('[SYNC] ERROR: $e');
      // Solo el tipo: el mensaje puede traer la URL del worker o datos.
      Analytics.log(
        'cloud sync failed',
        level: PostHogLogSeverity.error,
        attributes: {'error_type': e.runtimeType.toString()},
      );
      if (!mounted) return;
      _update(state.copyWith(syncing: false, pending: false, lastError: e.toString()));
      await _recordHistory(SyncHistoryEntry(
        time: DateTime.now(),
        error: e.toString(),
      ));
    }
  }

  Future<void> _ensureSocket() async {
    try {
      if (!mounted || !await D1Config.isConfigured()) return;
      final url = await D1Config.workerUrl;
      final key = await D1Config.schoolKey;
      if (!mounted) return;
      final signature = '$url|$key';
      if (_socket != null && _socketSignature == signature) return;
      await _socket?.dispose();
      final socket = D1Socket(
        onRemoteChange: _onRemoteChange,
        onStatus: (connected) {
          if (!mounted) return;
          _update(state.copyWith(realtime: connected));
          if (connected) _onRemoteChange();
        },
      );
      if (!mounted) {
        await socket.dispose();
        return;
      }
      _socket = socket;
      _socketSignature = signature;
      await socket.start();
    } catch (_) {}
  }

  void _onRemoteChange() {
    if (!mounted) return;
    _remoteDebounce?.cancel();
    _remoteDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      if (!state.syncing) _runSync();
    });
    if (!state.pending && !state.syncing) {
      _update(state.copyWith(pending: true));
    }
  }

  Future<void> _initAutoSync() async {
    try {
      final v = await getSetting('auto_sync_enabled');
      if (!mounted) return;
      if (v != 'false') {
        _update(state.copyWith(autoSyncEnabled: true));
        _runSync();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _remoteDebounce?.cancel();
    _socket?.dispose();
    dataChangeCallbacks.remove(markDirty);
    super.dispose();
  }
}

final syncStateProvider = StateNotifierProvider<SyncStateNotifier, SyncState>((ref) {
  return SyncStateNotifier();
});

final hideSyncIconProvider = StateProvider<bool>((ref) => false);

final hideSyncIconInitProvider = FutureProvider<void>((ref) async {
  final v = await getSetting('hide_sync_icon');
  ref.read(hideSyncIconProvider.notifier).state = v == 'true';
});
