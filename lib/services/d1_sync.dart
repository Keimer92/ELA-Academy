import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../database/database.dart';
import 'd1_defaults.dart';

/// Se activa mientras se aplican filas remotas del pull para que markDirty
/// (registrado en dataChangeCallbacks) no reprograme otro sync en bucle.
bool applyingRemoteChanges = false;

class D1Computed {
  final String column;
  final String parent;
  final String parentKey;
  final String fk;
  final String target;

  const D1Computed({
    required this.column,
    required this.parent,
    required this.parentKey,
    required this.fk,
    required this.target,
  });
}

class D1TableSpec {
  final String name;
  final List<String> cols;
  final List<String> pk;
  final List<D1Computed> computed;

  /// Columnas que identifican la fila además del `sync_id` (p. ej. el nombre
  /// de un nivel). Sirven para no chocar contra un UNIQUE local cuando la
  /// misma entidad llegó del servidor con otro `sync_id`.
  final List<String> naturalKey;

  const D1TableSpec({
    required this.name,
    required this.cols,
    required this.pk,
    this.computed = const [],
    this.naturalKey = const [],
  });
}

const _computedStudent = D1Computed(
  column: 'student_sync_id',
  parent: 'student',
  parentKey: 'id',
  fk: 'student_id',
  target: 'sync_id',
);
// `teacher_sync_id` conserva el nombre histórico, pero ahora resuelve contra
// la tabla unificada `users` (el profesor es una fila de `users`).
const _computedTeacher = D1Computed(
  column: 'teacher_sync_id',
  parent: 'users',
  parentKey: 'id',
  fk: 'teacher_id',
  target: 'sync_id',
);
const _computedCurso = D1Computed(
  column: 'curso_sync_id',
  parent: 'curso',
  parentKey: 'id',
  fk: 'curso_id',
  target: 'sync_id',
);

// El orden importa: el pull aplica las tablas en este orden y las FK
// computadas necesitan que su tabla padre ya exista localmente. Por eso
// `users` va primero (los profesores son filas de `users`).
const d1Tables = <D1TableSpec>[
  D1TableSpec(name: 'monthly_expense', pk: ['sync_id'], cols: [
    'id', 'sync_id', 'month', 'year', 'concept', 'amount',
    'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'users', pk: ['sync_id'], cols: [
    'id', 'sync_id', 'name', 'username', 'role', 'password_hash',
    'permissions', 'is_teacher', 'email', 'phone', 'address',
    'created_at', 'updated_at', 'deleted_at',
  ]),
  D1TableSpec(name: 'level', pk: ['sync_id'], naturalKey: ['name'], cols: [
    'id', 'sync_id', 'name', 'display_order', 'created_at',
    'updated_at', 'deleted_at',
  ]),
  D1TableSpec(name: 'modality', pk: ['sync_id'], naturalKey: ['name'], cols: [
    'id', 'sync_id', 'name', 'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'curso', pk: ['sync_id'], cols: [
    'id', 'sync_id', 'name', 'modality',
    'start_year', 'end_year', 'status', 'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'student', pk: ['sync_id'], computed: [_computedTeacher, _computedCurso], cols: [
    'id', 'sync_id', 'name', 'email', 'phone', 'birth_date',
    'enrollment_date', 'teacher_id', 'level', 'modality', 'gender',
    'status', 'notes', 'curso_id', 'final_grade', 'level_started_at',
    'created_at', 'updated_at', 'deleted_at',
  ]),
  D1TableSpec(name: 'student_curso_history', pk: ['sync_id'], computed: [_computedStudent, _computedCurso], cols: [
    'id', 'sync_id', 'student_id', 'curso_id', 'curso_name',
    'started_at', 'ended_at', 'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'student_teacher_history', pk: ['sync_id'], computed: [_computedStudent, _computedTeacher], cols: [
    'id', 'sync_id', 'student_id', 'teacher_id', 'teacher_name',
    'started_at', 'ended_at', 'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'attendance', pk: ['sync_id'], computed: [_computedStudent], cols: [
    'id', 'sync_id', 'student_id', 'date', 'status', 'notes',
    'created_at', 'updated_at', 'deleted_at',
  ]),
  D1TableSpec(name: 'payment', pk: ['sync_id'], computed: [_computedStudent], cols: [
    'id', 'sync_id', 'student_id', 'amount', 'payment_date',
    'payment_method', 'concept', 'status', 'month', 'year', 'discount',
    'fine', 'created_at', 'updated_at', 'deleted_at', 'whatsapp_pending',
  ]),
  D1TableSpec(name: 'grade', pk: ['sync_id'], computed: [_computedStudent], cols: [
    'id', 'sync_id', 'student_id', 'level', 'score', 'max_score',
    'grading_period', 'comment', 'created_at', 'updated_at',
  ]),
  D1TableSpec(name: 'payment_exemption', pk: ['sync_id'], computed: [_computedStudent], naturalKey: ['student_id', 'month', 'year'], cols: [
    'id', 'sync_id', 'student_id', 'month', 'year', 'created_at',
    'updated_at',
  ]),
  D1TableSpec(name: 'settings', pk: ['key'], cols: ['key', 'value', 'updated_at']),
];

const _localOnlySettings = {
  'last_sync',
  'fk_repaired',
  'default_admin_synced',
  'auto_sync_enabled',
  'hide_sync_icon',
  'app_activated',
  'activation_key',
  'supabase_skipped',
  'cloud_skipped',
  'theme',
  'theme_mode',
  'welcome_seen',
  'staff_permissions',
  'sync_history',
  'history_resync_v1',
  'pos_printer_name',
  // Ruta absoluta de Windows: no tiene sentido en otro equipo ni en Android.
  'certificate_last_template',
  'd1_worker_url',
  'd1_school_key',
  'd1_device_id',
  'd1_pull_cursor',
  'd1_push_cursor',
  _utcTsMigrationKey,
  _pendingPushKey,
  _pulledKeysKey,
  // Metadatos propios de cada equipo: no deben viajar a la nube ni
  // re-disparar syncs al escribirse (avisos, caché del actualizador, WhatsApp).
  'reminder_last_check',
  'reminder_due_date',
  'reminder_due_count',
  'reminder_due_ids',
  'reminder_due_alert',
  'whatsapp_daily_count',
  'whatsapp_daily_date',
  'update_last_check',
  'update_etag',
  'update_cache',
  'update_skipped_version',
};

/// Prefijos de claves locales (p. ej. `reminder_sent_<id>`).
const _localOnlyPrefixes = [
  'reminder_sent_',
];

bool _isLocalOnlySetting(String key) {
  if (key.startsWith('d1_')) return true;
  if (_localOnlySettings.contains(key)) return true;
  return _localOnlyPrefixes.any(key.startsWith);
}

/// Claves de filas que llegaron del servidor en el pull, con el `updated_at`
/// con el que se aplicaron. Se guarda localmente para no reenviarlas en el
/// siguiente push: el servidor les pone su propia marca de tiempo y, sin esto,
/// dos equipos se las devolvían mutuamente en un bucle infinito de syncs.
const String _pulledKeysKey = 'sync_pulled_keys_v1';

/// Marca de migración única a timestamps UTC. Antes `updated_at` local iba en
/// hora local y los del servidor en UTC; al mezclarse, el cursor de push podía
/// quedar en el futuro y omitir cambios locales.
const String _utcTsMigrationKey = 'sync_utc_timestamps_v1';

/// Filas locales pendientes detectadas durante la migración a UTC, agrupadas
/// por tabla. Se envían en el próximo push aunque el cursor las dejara fuera.
const String _pendingPushKey = 'sync_pending_push_v1';

class D1Config {
  static Future<Row?> _read() async {
    final d = await getDb();
    final rows = d.select('SELECT * FROM d1_config WHERE id = 1');
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> _write(String sql, List<Object?> args) async {
    final d = await getDb();
    d.execute('INSERT OR IGNORE INTO d1_config (id) VALUES (1)');
    d.execute(sql, [...args, now()]);
  }

  static String _str(Row? row, String col) {
    if (row == null) return '';
    return (row[col] as String?) ?? '';
  }

  static Future<bool> isConfigured() async {
    final row = await _read();
    if (_str(row, 'worker_url').isNotEmpty && _str(row, 'school_key').isNotEmpty) {
      return true;
    }
    const fromDefineUrl = String.fromEnvironment('D1_WORKER_URL', defaultValue: '');
    const fromDefineKey = String.fromEnvironment('D1_SCHOOL_KEY', defaultValue: '');
    if (fromDefineUrl.isNotEmpty && fromDefineKey.isNotEmpty) return true;
    return D1Defaults.isComplete;
  }

  static Future<void> configure(String url, String key) async {
    await _write(
      'UPDATE d1_config SET worker_url = ?, school_key = ?, updated_at = ? WHERE id = 1',
      [url.trim().replaceAll(RegExp(r'/+$'), ''), key.trim()],
    );
  }

  static Future<void> clear() async {
    await _write(
      "UPDATE d1_config SET worker_url = '', school_key = '', device_id = '', "
      'pull_cursor = NULL, push_cursor = NULL, updated_at = ? WHERE id = 1',
      const [],
    );
  }

  static Future<String> get workerUrl async {
    const fromDefine = String.fromEnvironment('D1_WORKER_URL', defaultValue: '');
    if (fromDefine.isNotEmpty) return fromDefine;
    final v = _str(await _read(), 'worker_url');
    if (v.isNotEmpty) return v;
    if (D1Defaults.workerUrl.isNotEmpty) return D1Defaults.workerUrl;
    throw StateError('URL del worker no configurada.');
  }

  static Future<String> get schoolKey async {
    const fromDefine = String.fromEnvironment('D1_SCHOOL_KEY', defaultValue: '');
    if (fromDefine.isNotEmpty) return fromDefine;
    final v = _str(await _read(), 'school_key');
    if (v.isNotEmpty) return v;
    if (D1Defaults.schoolKey.isNotEmpty) return D1Defaults.schoolKey;
    throw StateError('Clave de sincronización no configurada.');
  }

  static Future<String> get deviceId async {
    final v = _str(await _read(), 'device_id');
    if (v.isNotEmpty) return v;
    final id = newSyncId();
    await _write('UPDATE d1_config SET device_id = ?, updated_at = ? WHERE id = 1', [id]);
    return id;
  }

  static Future<String?> get pullCursor async {
    final v = _str(await _read(), 'pull_cursor');
    return v.isEmpty ? null : v;
  }

  static Future<String?> get pushCursor async {
    final v = _str(await _read(), 'push_cursor');
    return v.isEmpty ? null : v;
  }

  static Future<void> setPullCursor(String value) async {
    await _write('UPDATE d1_config SET pull_cursor = ?, updated_at = ? WHERE id = 1', [value]);
  }

  static Future<void> setPushCursor(String value) async {
    await _write('UPDATE d1_config SET push_cursor = ?, updated_at = ? WHERE id = 1', [value]);
  }

  static Future<void> clearCursors() async {
    await _write(
      'UPDATE d1_config SET pull_cursor = NULL, push_cursor = NULL, updated_at = ? WHERE id = 1',
      const [],
    );
  }

  static Future<void> clearPushCursor() async {
    await _write(
      'UPDATE d1_config SET push_cursor = NULL, updated_at = ? WHERE id = 1',
      const [],
    );
  }
}

/// Un cambio concreto que viajó en el sync, con texto legible para la UI
/// (p. ej. «Ramón Vargas · Pago Enero 2026»).
class D1SyncChange {
  final String table;
  final String description;

  /// `push`, `pull` o `delete`.
  final String action;

  const D1SyncChange({
    required this.table,
    required this.description,
    required this.action,
  });
}

class D1SyncResult {
  final int pushed;
  final int pulled;
  final int deleted;

  /// Filas del pull que no se pudieron aplicar (p. ej. chocan con un UNIQUE
  /// local). Se descartan una a una para que el resto del pull sí se aplique.
  final int failed;

  /// Desglose por tabla de lo que realmente viajó en este sync.
  final Map<String, int> pushedByTable;
  final Map<String, int> pulledByTable;
  final Map<String, int> deletedByTable;

  /// Detalle legible de cada fila enviada, recibida o eliminada.
  final List<D1SyncChange> changes;

  const D1SyncResult({
    this.pushed = 0,
    this.pulled = 0,
    this.deleted = 0,
    this.failed = 0,
    this.pushedByTable = const {},
    this.pulledByTable = const {},
    this.deletedByTable = const {},
    this.changes = const [],
  });
}

class D1Socket {
  final void Function() onRemoteChange;
  final void Function(bool connected)? onStatus;

  D1Socket({required this.onRemoteChange, this.onStatus});

  static const _backoff = [2, 5, 10, 20, 30];

  WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  bool _disposed = false;
  bool _connecting = false;
  int _attempt = 0;

  bool get isConnected => _socket != null;

  Future<void> start() => _connect();

  Future<void> _connect() async {
    if (_disposed || _connecting || _socket != null) return;
    _connecting = true;
    try {
      final base = await D1Config.workerUrl;
      final key = await D1Config.schoolKey;
      final deviceId = await D1Config.deviceId;
      final wsBase = base.replaceFirst(RegExp(r'^http'), 'ws');
      final socket = await WebSocket.connect(
        '$wsBase/ws?key=${Uri.encodeQueryComponent(key)}',
      ).timeout(const Duration(seconds: 15));

      if (_disposed) {
        await socket.close();
        return;
      }

      _socket = socket;
      _attempt = 0;
      onStatus?.call(true);

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        try {
          socket.add('ping');
        } catch (_) {
          _handleDrop();
        }
      });

      socket.listen(
        (data) {
          if (data is! String) return;
          try {
            final msg = jsonDecode(data);
            if (msg is Map && msg['type'] == 'changes' && msg['from'] != deviceId) {
              onRemoteChange();
            }
          } catch (_) {}
        },
        onDone: _handleDrop,
        onError: (_) => _handleDrop(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _handleDrop() {
    _pingTimer?.cancel();
    _pingTimer = null;
    if (_socket != null) {
      _socket = null;
      onStatus?.call(false);
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    final seconds = _backoff[_attempt.clamp(0, _backoff.length - 1)];
    _attempt++;
    _reconnectTimer = Timer(Duration(seconds: seconds), _connect);
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close();
      } catch (_) {}
    }
  }
}

class D1Client {
  final String baseUrl;
  final String schoolKey;

  D1Client(this.baseUrl, this.schoolKey);

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl$path'));
      req.headers.contentType = ContentType.json;
      req.headers.set('X-School-Key', schoolKey);
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        throw Exception('Respuesta inválida del servidor (HTTP ${res.statusCode})');
      }
      if (res.statusCode >= 400 || decoded['ok'] == false) {
        throw Exception(decoded['error'] ?? 'HTTP ${res.statusCode}');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> hello() => _post('/hello', {});

  Future<Map<String, dynamic>> stats() => _post('/stats', {});

  Future<Map<String, dynamic>> push(Map<String, dynamic> body) => _post('/push', body);

  Future<Map<String, dynamic>> pull(Map<String, dynamic> body) => _post('/pull', body);

  Future<Map<String, dynamic>> reset() => _post('/reset', {});
}

DateTime? _parseTs(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  var s = raw.trim().replaceFirst(' ', 'T');
  if (!s.endsWith('Z') && !s.contains('+')) s = '${s}Z';
  return DateTime.tryParse(s);
}

class D1SyncEngine {
  static const _maxChanges = 500;
  final Map<int, String> _studentNames = {};
  final Map<String, String> _studentNamesBySync = {};

  void _loadStudentNames(Database d) {
    _studentNames.clear();
    _studentNamesBySync.clear();
    for (final r in d.select('SELECT id, sync_id, name FROM student')) {
      final name = (r['name'] as String?) ?? '';
      final id = r['id'];
      if (id is int) _studentNames[id] = name;
      final sid = r['sync_id'] as String?;
      if (sid != null && sid.isNotEmpty) _studentNamesBySync[sid] = name;
    }
  }

  String _studentLabel(Database d, Map<String, dynamic> row) {
    final sid = row['student_id'];
    if (sid is int) {
      final cached = _studentNames[sid];
      if (cached != null) return cached;
      final r = d.select('SELECT name FROM student WHERE id = ? LIMIT 1', [sid]);
      if (r.isNotEmpty) {
        final name = (r.first['name'] as String?) ?? '';
        _studentNames[sid] = name;
        return name;
      }
    }
    final ssid = row['student_sync_id'] as String?;
    if (ssid != null && ssid.isNotEmpty) {
      return _studentNamesBySync[ssid] ?? '';
    }
    return '';
  }

  static String _monthName(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      final v = raw.trim();
      final n = int.tryParse(v);
      if (n == null) return v;
      if (n >= 1 && n <= 12) return _monthNames[n - 1];
      return v;
    }
    if (raw is int && raw >= 0 && raw < 12) return _monthNames[raw];
    return '';
  }

  String _describeRow(Database d, String table, Map<String, dynamic> row) {
    final student = _studentLabel(d, row);
    String withStudent(String what) => student.isEmpty ? what : '$student · $what';
    String str(String col) => (row[col] ?? '').toString().trim();
    switch (table) {
      case 'users':
        final name = str('name').isNotEmpty ? str('name') : str('username');
        return 'Usuario $name';
      case 'student':
        return 'Estudiante ${str('name')}';
      case 'curso':
        return 'Curso ${str('name')}';
      case 'level':
        return 'Nivel ${str('name')}';
      case 'modality':
        return 'Modalidad ${str('name')}';
      case 'payment':
        final month = _monthName(row['month']);
        final year = str('year');
        final amount = row['amount'];
        final status = str('status');
        final base = 'Pago $month${year.isEmpty ? '' : ' $year'}';
        if (status == 'pending') return withStudent('$base (pendiente)');
        if (amount is num) return withStudent('$base (C\$${amount.toStringAsFixed(2)})');
        return withStudent(base);
      case 'payment_exemption':
        final month = _monthName(row['month']);
        final year = str('year');
        return withStudent('Exoneración $month${year.isEmpty ? '' : ' $year'}');
      case 'attendance':
        return withStudent('Asistencia ${str('date')}');
      case 'grade':
        return withStudent('Nota ${str('level')}');
      case 'student_curso_history':
        final cn = str('curso_name');
        return withStudent('Historial de curso${cn.isEmpty ? '' : ' $cn'}');
      case 'student_teacher_history':
        final tn = str('teacher_name');
        return withStudent('Historial de profesor${tn.isEmpty ? '' : ' $tn'}');
      case 'settings':
        return 'Configuración: ${str('key')}';
      default:
        return _tableLabel(table);
    }
  }

  static String _tableLabel(String table) {
    switch (table) {
      case 'users':
        return 'Usuario';
      case 'curso':
        return 'Curso';
      case 'level':
        return 'Nivel';
      case 'modality':
        return 'Modalidad';
      case 'student':
        return 'Estudiante';
      case 'student_curso_history':
        return 'Historial de curso';
      case 'student_teacher_history':
        return 'Historial de profesor';
      case 'attendance':
        return 'Asistencia';
      case 'payment':
        return 'Pago';
      case 'grade':
        return 'Nota';
      case 'payment_exemption':
        return 'Exoneración';
      case 'monthly_expense':
        return 'Gasto';
      case 'settings':
        return 'Configuración';
      default:
        return table;
    }
  }

  static const _monthNames = [
    'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
    'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
  ];

  Future<D1SyncResult> syncNow() async {
    final url = await D1Config.workerUrl;
    final key = await D1Config.schoolKey;
    final deviceId = await D1Config.deviceId;
    final client = D1Client(url, key);
    final d = await getDb();
    _loadStudentNames(d);
    final changes = <D1SyncChange>[];
    void addChange(String table, String description, String action) {
      if (changes.length >= _maxChanges) return;
      changes.add(D1SyncChange(
        table: table,
        description: description,
        action: action,
      ));
    }

    if (await getSetting(_utcTsMigrationKey) != '1') {
      _migrateLocalTimestampsToUtc(d);
      final ts = now();
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [_utcTsMigrationKey, '1', ts],
      );
      // No reenviar filas antiguas traídas del servidor: solo subirán las
      // pendientes que la migración marcó.
      await D1Config.setPushCursor(ts);
    }
    final pendingPush = _loadPendingPush(await getSetting(_pendingPushKey));
    final pulledKeys =
        _loadPulledKeys(await getSetting(_pulledKeysKey));
    final pulledKeysBefore = jsonEncode(pulledKeys);

    final pushCursorRaw = await D1Config.pushCursor;
    final pullCursorRaw = await D1Config.pullCursor;
    final firstSync = pushCursorRaw == null || pushCursorRaw.trim().isEmpty;
    final pushFrom = firstSync
        ? null
        : _parseTs(pushCursorRaw)?.subtract(const Duration(minutes: 5));
    final pullFrom = (pullCursorRaw == null || pullCursorRaw.isEmpty)
        ? '1970-01-01 00:00:00'
        : pullCursorRaw;

    final data = <String, List<Map<String, dynamic>>>{};
    var pushed = 0;
    final pushedByTable = <String, int>{};

    for (final spec in d1Tables) {
      final rows = _selectForPush(
        d,
        spec,
        firstSync ? null : pushFrom,
        pendingPush[spec.name] ?? const <String>{},
        pulledKeys[spec.name] ?? const <String, String>{},
      );
      if (rows.isEmpty) continue;
      final payload = <Map<String, dynamic>>[];
      for (final row in rows) {
        final out = <String, dynamic>{};
        for (final c in spec.cols) {
          out[c] = row[c];
        }
        for (final comp in spec.computed) {
          out[comp.column] = row[comp.column];
        }
        payload.add(out);
      }
      data[spec.name] = payload;
      pushed += payload.length;
      pushedByTable[spec.name] = payload.length;
      for (final row in rows) {
        addChange(spec.name, _describeRow(d, spec.name, row), 'push');
      }
    }

    final deletionRows = d.select(
      'SELECT table_name, sync_id, deleted_at FROM sync_deletions',
    );
    final deletions = <Map<String, dynamic>>[];
    final sentDeletions = <Map<String, dynamic>>[];
    for (final row in deletionRows) {
      final table = row['table_name'] as String?;
      final sid = row['sync_id'] as String?;
      if (table == null || sid == null || sid.isEmpty) continue;
      if (!d1Tables.any((t) => t.name == table)) continue;
      deletions.add({'tabla': table, 'pk': [sid]});
      addChange(table, '${_tableLabel(table)} eliminado', 'delete');
      sentDeletions.add({
        'table': table,
        'sync_id': sid,
        'deleted_at': row['deleted_at'],
      });
    }

    if (data.isNotEmpty || deletions.isNotEmpty) {
      await client.push({
        'since': firstSync ? '1970-01-01 00:00:00' : pushCursorRaw,
        'deviceId': deviceId,
        'data': data,
        'deletions': deletions,
      });
      if (sentDeletions.isNotEmpty) {
        // Borra solo las tumbas enviadas: si el usuario eliminó algo mientras
        // el push estaba en vuelo, esa tumba nueva debe subir en el próximo
        // sync (antes se hacía DELETE FROM sync_deletions y se perdía).
        final delStmt = d.prepare(
          'DELETE FROM sync_deletions '
          'WHERE table_name = ? AND sync_id = ? AND deleted_at = ?',
        );
        for (final sent in sentDeletions) {
          delStmt.execute([
            sent['table'],
            sent['sync_id'],
            sent['deleted_at'],
          ]);
        }
        delStmt.close();
      }
      await D1Config.setPushCursor(now());
    } else if (firstSync) {
      await D1Config.setPushCursor(now());
    }
    if (pendingPush.isNotEmpty) {
      d.execute('DELETE FROM settings WHERE key = ?', [_pendingPushKey]);
    }

    final pull = await client.pull({'deviceId': deviceId, 'since': pullFrom});
    var pulled = 0;
    var deleted = 0;
    var failed = 0;
    final pulledByTable = <String, int>{};
    final deletedByTable = <String, int>{};

    final rowsByTable = (pull['rows'] as Map<String, dynamic>?) ?? const {};
    for (final spec in d1Tables) {
      final rawRows = rowsByTable[spec.name];
      if (rawRows is! List || rawRows.isEmpty) continue;
      for (final raw in rawRows) {
        if (raw is! Map) continue;
        // Una fila que choca con un UNIQUE local (niveles sembrados, dos
        // usuarios para el mismo profesor…) no puede tumbar el pull entero:
        // los settings, que van al final, nunca llegarían.
        final rowMap = Map<String, dynamic>.from(raw);
        try {
          if (_applyPulledRow(d, spec, rowMap)) {
            final rk = spec.name == 'settings'
                ? rowMap['key'] as String?
                : rowMap['sync_id'] as String?;
            if (rk != null && rk.isNotEmpty) {
              pulledKeys
                  .putIfAbsent(spec.name, () => <String, String>{})[rk] =
                  (rowMap['updated_at'] as String?) ?? '';
            }
            pulled++;
            pulledByTable[spec.name] = (pulledByTable[spec.name] ?? 0) + 1;
            addChange(spec.name, _describeRow(d, spec.name, rowMap), 'pull');
          }
        } catch (e) {
          failed++;
          debugPrint('[SYNC] fila descartada en ${spec.name}: $e');
        }
      }
    }

    final deletedRows = pull['deleted'];
    if (deletedRows is List) {
      for (final raw in deletedRows) {
        if (raw is! Map) continue;
        final table = raw['tabla'] as String?;
        final pk = raw['pk'];
        if (table == null || pk is! List || pk.isEmpty) continue;
        var desc = '${_tableLabel(table)} eliminado';
        if (table != 'settings' && pk.first != null) {
          try {
            final local = d.select(
              'SELECT * FROM $table WHERE sync_id = ? LIMIT 1',
              [pk.first],
            );
            if (local.isNotEmpty) {
              desc = _describeRow(d, table, Map<String, dynamic>.from(local.first));
            }
          } catch (_) {}
        }
        if (_applyTombstone(d, table, pk)) {
          deleted++;
          deletedByTable[table] = (deletedByTable[table] ?? 0) + 1;
          addChange(table, desc, 'delete');
        }
      }
    }

    final serverTime = pull['serverTime'] as String?;
    if (serverTime != null && serverTime.isNotEmpty) {
      await D1Config.setPullCursor(serverTime);
    }

    _prunePulledKeys(pulledKeys);
    if (jsonEncode(pulledKeys) != pulledKeysBefore) {
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [_pulledKeysKey, jsonEncode(pulledKeys), now()],
      );
    }

    final ts = now();
    d.execute(
      'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
      ['last_sync', ts, ts],
    );
    applyingRemoteChanges = true;
    try {
      for (final cb in dataChangeCallbacks) {
        cb();
      }
    } finally {
      applyingRemoteChanges = false;
    }

    return D1SyncResult(
      pushed: pushed,
      pulled: pulled,
      deleted: deleted,
      failed: failed,
      pushedByTable: pushedByTable,
      pulledByTable: pulledByTable,
      deletedByTable: deletedByTable,
      changes: changes,
    );
  }

  List<Map<String, dynamic>> _selectForPush(
    Database d,
    D1TableSpec spec,
    DateTime? from,
    Set<String> pendingKeys,
    Map<String, String> pulledForTable,
  ) {
    String sql;
    if (spec.name == 'settings') {
      sql = 'SELECT * FROM settings';
    } else {
      final joins = <String>[];
      final extras = <String>[];
      for (final c in spec.computed) {
        final alias = 'p_${c.column}';
        joins.add('LEFT JOIN ${c.parent} $alias ON $alias.${c.parentKey} = ${spec.name}.${c.fk}');
        extras.add('$alias.${c.target} AS ${c.column}');
      }
      final select = ['${spec.name}.*', ...extras].join(', ');
      sql = 'SELECT $select FROM ${spec.name} ${joins.join(' ')} '
          'WHERE ${spec.name}.sync_id IS NOT NULL';
    }

    final rows = d.select(sql);
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      String? rowKey;
      if (spec.name == 'settings') {
        final k = row['key'] as String?;
        if (k == null || k.isEmpty) continue;
        if (_isLocalOnlySetting(k)) continue;
        rowKey = k;
      } else {
        rowKey = row['sync_id'] as String?;
      }
      final isPending = rowKey != null && pendingKeys.contains(rowKey);
      if (!isPending && rowKey != null) {
        // La fila llegó del servidor y no se ha editado localmente desde
        // entonces: reenviarla solo provocaría un eco entre dispositivos.
        final pulledTs = pulledForTable[rowKey];
        if (pulledTs != null &&
            pulledTs == (row['updated_at'] as String?)) {
          continue;
        }
      }
      if (!isPending && from != null) {
        final ts = _parseTs(row['updated_at'] as String?);
        if (ts == null || ts.isBefore(from)) continue;
      }
      out.add(row);
    }
    return out;
  }

  /// Convierte una sola vez los timestamps locales heredados (hora local sin
  /// zona) a UTC y marca las filas sincronizadas como pendientes de subir.
  /// Los timestamps del servidor vienen en formato `YYYY-MM-DD HH:MM:SS` (sin
  /// `T`) y ya están en UTC, así que no se tocan.
  void _migrateLocalTimestampsToUtc(Database d) {
    final ts = now();
    final pending = <String, List<String>>{};

    for (final col in const ['updated_at', 'push_cursor']) {
      final rows = d.select(
        "SELECT rowid AS rid, $col AS ts FROM d1_config "
        "WHERE $col LIKE '%T%' AND $col NOT LIKE '%Z%'",
      );
      for (final r in rows) {
        final utc = _legacyLocalToUtc(r['ts'] as String?);
        if (utc != null) {
          d.execute('UPDATE d1_config SET $col = ? WHERE rowid = ?', [utc, r['rid']]);
        }
      }
    }

    for (final spec in d1Tables) {
      final cols = d
          .select('PRAGMA table_info(${spec.name})')
          .map((r) => r['name'] as String)
          .toSet();
      if (cols.contains('created_at')) {
        final rows = d.select(
          "SELECT rowid AS rid, created_at AS ts FROM ${spec.name} "
          "WHERE created_at LIKE '%T%' AND created_at NOT LIKE '%Z%'",
        );
        for (final r in rows) {
          final utc = _legacyLocalToUtc(r['ts'] as String?);
          if (utc != null) {
            d.execute('UPDATE ${spec.name} SET created_at = ? WHERE rowid = ?', [utc, r['rid']]);
          }
        }
      }
      if (!cols.contains('updated_at')) continue;
      final keyCol = spec.name == 'settings' ? 'key' : 'sync_id';
      final rows = d.select(
        "SELECT rowid AS rid, $keyCol AS k, updated_at AS ts FROM ${spec.name} "
        "WHERE updated_at LIKE '%T%' AND updated_at NOT LIKE '%Z%'",
      );
      for (final r in rows) {
        final utc = _legacyLocalToUtc(r['ts'] as String?);
        if (utc == null) continue;
        final k = r['k'] as String?;
        final synced = k != null &&
            k.isNotEmpty &&
            (spec.name != 'settings' ||
                !_isLocalOnlySetting(k));
        if (synced) {
          d.execute('UPDATE ${spec.name} SET updated_at = ? WHERE rowid = ?', [ts, r['rid']]);
          pending.putIfAbsent(spec.name, () => []).add(k);
        } else {
          d.execute('UPDATE ${spec.name} SET updated_at = ? WHERE rowid = ?', [utc, r['rid']]);
        }
      }
    }

    if (pending.isNotEmpty) {
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [_pendingPushKey, jsonEncode(pending), ts],
      );
    }
  }

  String? _legacyLocalToUtc(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    return parsed.toUtc().toIso8601String();
  }

  Map<String, Set<String>> _loadPendingPush(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, Set<String>>{};
      decoded.forEach((k, v) {
        if (k is String && v is List) {
          out[k] = v.whereType<String>().toSet();
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  Map<String, Map<String, String>> _loadPulledKeys(String? raw) {
    if (raw == null || raw.isEmpty) return <String, Map<String, String>>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, Map<String, String>>{};
      final out = <String, Map<String, String>>{};
      decoded.forEach((table, rows) {
        if (table is! String || rows is! Map) return;
        final map = <String, String>{};
        rows.forEach((k, v) {
          if (k is String && v is String) map[k] = v;
        });
        if (map.isNotEmpty) out[table] = map;
      });
      return out;
    } catch (_) {
      return <String, Map<String, String>>{};
    }
  }

  /// Descarta claves viejas: pasadas 48 h su `updated_at` ya queda fuera de la
  /// ventana de solapamiento del push y no hace falta recordarlas.
  void _prunePulledKeys(Map<String, Map<String, String>> pulledKeys) {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(hours: 48));
    for (final table in pulledKeys.keys.toList()) {
      final map = pulledKeys[table]!;
      map.removeWhere((_, ts) {
        final parsed = _parseTs(ts);
        return parsed != null && parsed.isBefore(cutoff);
      });
      if (map.isEmpty) pulledKeys.remove(table);
    }
  }

  bool _applyPulledRow(Database d, D1TableSpec spec, Map<String, dynamic> row) {
    row.remove('sk');
    row.remove('device_id');

    for (final c in spec.computed) {
      final code = row.remove(c.column);
      if (code == null) {
        row[c.fk] = null;
        continue;
      }
      final local = d.select(
        'SELECT ${c.parentKey} AS id FROM ${c.parent} WHERE ${c.target} = ?',
        [code],
      );
      if (local.isNotEmpty) {
        row[c.fk] = local.first['id'];
      } else if (c.fk == 'teacher_id' || c.fk == 'curso_id') {
        // El profesor/curso no existe en este equipo: la fila sigue siendo
        // válida, solo queda sin asignar (antes conservaba el id numérico ajeno).
        row[c.fk] = null;
      } else {
        // Nota, asistencia, pago o historial de un estudiante desconocido:
        // insertarlo con un id numérico ajeno lo colgaría de otro estudiante.
        return false;
      }
    }

    if (spec.name == 'settings') {
      final k = row['key'] as String?;
      if (k == null || k.isEmpty) return false;
      if (_isLocalOnlySetting(k)) return false;
      final exists = d.select('SELECT updated_at FROM settings WHERE key = ?', [k]);
      if (exists.isEmpty) {
        _insert(d, spec.name, row);
      } else if (_remoteIsNewer(row['updated_at'], exists.first['updated_at'])) {
        _update(d, spec.name, 'key', k, row);
      }
      return true;
    }

    final sid = row['sync_id'] as String?;
    if (sid == null || sid.isEmpty) return false;
    // Si hay una eliminación local pendiente de subir, no reinsertar la fila
    // que un pull anterior trajo de vuelta (p. ej. un pago recién borrado).
    final pendingDeletion = d.select(
      'SELECT 1 FROM sync_deletions WHERE table_name = ? AND sync_id = ? LIMIT 1',
      [spec.name, sid],
    );
    if (pendingDeletion.isNotEmpty) return false;
    row.remove('id');
    _adoptRemoteSyncId(d, spec, row, sid);
    if (spec.name == 'grade' && !_dropDuplicateGrade(d, row, sid)) return false;
    final exists = d.select('SELECT id, updated_at FROM ${spec.name} WHERE sync_id = ?', [sid]);
    if (exists.isEmpty) {
      _insert(d, spec.name, row);
    } else if (_remoteIsNewer(row['updated_at'], exists.first['updated_at'])) {
      _update(d, spec.name, 'sync_id', sid, row);
    }
    return true;
  }

  /// Los niveles y las modalidades se siembran localmente con nombres fijos, así
  /// que la misma fila llega del servidor con otro `sync_id` y el INSERT choca
  /// contra el UNIQUE local. Se adopta el `sync_id` del servidor para que la
  /// fila converja y los pulls siguientes la encuentren por `sync_id`.
  void _adoptRemoteSyncId(
    Database d,
    D1TableSpec spec,
    Map<String, dynamic> row,
    String sid,
  ) {
    if (spec.naturalKey.isEmpty) return;
    final args = spec.naturalKey.map((c) => row[c]).toList();
    if (args.any((v) => v == null)) return;
    final where = spec.naturalKey.map((c) => '$c = ?').join(' AND ');
    final same = d.select('SELECT id, sync_id FROM ${spec.name} WHERE $where', args);
    if (same.isEmpty) return;
    if (same.first['sync_id'] == sid) return;
    d.execute('UPDATE ${spec.name} SET sync_id = ? WHERE id = ?', [
      sid,
      same.first['id'],
    ]);
  }

  /// Las notas se identifican localmente por (estudiante, nivel) pero viajan por
  /// `sync_id`: si dos equipos crearon la misma nota quedan dos filas. Se
  /// conserva la más reciente y la otra se marca como borrada para que el
  /// servidor también la elimine.
  bool _dropDuplicateGrade(Database d, Map<String, dynamic> row, String sid) {
    final studentId = row['student_id'];
    final level = row['level'];
    if (studentId == null || level == null) return true;
    final dup = d.select(
      'SELECT id, sync_id, updated_at FROM grade '
      'WHERE student_id = ? AND level = ? AND sync_id != ?',
      [studentId, level, sid],
    );
    if (dup.isEmpty) return true;
    final incoming = _parseTs(row['updated_at'] as String?);
    for (final r in dup) {
      final dupTs = _parseTs(r['updated_at'] as String?);
      if (dupTs != null && (incoming == null || dupTs.isAfter(incoming))) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          ['grade', sid, now()],
        );
        return false;
      }
    }
    for (final r in dup) {
      final dupSid = r['sync_id'] as String?;
      if (dupSid != null && dupSid.isNotEmpty) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          ['grade', dupSid, now()],
        );
      }
      d.execute('DELETE FROM grade WHERE id = ?', [r['id'] as int]);
    }
    return true;
  }

  bool _remoteIsNewer(Object? remote, Object? local) {
    final r = _parseTs(remote as String?);
    final l = _parseTs(local as String?);
    if (r == null) return false;
    if (l == null) return true;
    return r.isAfter(l);
  }

  bool _applyTombstone(Database d, String table, List<dynamic> pk) {
    final spec = d1Tables.where((t) => t.name == table).firstOrNull;
    if (spec == null) return false;
    final key = pk.first;
    if (key == null) return false;
    if (table == 'settings') {
      final k = key as String;
      if (_isLocalOnlySetting(k)) return false;
      d.execute('DELETE FROM settings WHERE key = ?', [k]);
    } else {
      d.execute('DELETE FROM $table WHERE sync_id = ?', [key]);
    }
    d.execute('DELETE FROM sync_deletions WHERE table_name = ? AND sync_id = ?', [table, key]);
    return true;
  }

  void _insert(Database d, String table, Map<String, dynamic> row) {
    final clean = Map<String, dynamic>.from(row);
    if (clean.isEmpty) return;
    final cols = clean.keys.join(', ');
    final marks = clean.keys.map((_) => '?').join(', ');
    d.execute('INSERT INTO $table ($cols) VALUES ($marks)', clean.values.toList());
  }

  void _update(Database d, String table, String pkCol, Object pkValue, Map<String, dynamic> row) {
    final keys = row.keys.where((k) => k != pkCol).toList();
    if (keys.isEmpty) return;
    final set = keys.map((k) => '$k = ?').join(', ');
    final vals = keys.map((k) => row[k]).toList();
    d.execute('UPDATE $table SET $set WHERE $pkCol = ?', [...vals, pkValue]);
  }
}
