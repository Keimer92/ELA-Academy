import 'dart:convert';
import 'dart:io';
import 'dart:math' as dart_math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:uuid/uuid.dart';

// ────────────────────────── HELPERS ──────────────────────────

/// Timestamp en UTC con sufijo `Z`. El servidor sella `updated_at` en UTC y la
/// sincronización compara marcas de tiempo entre dispositivos; usar hora local
/// hacía que el cursor de push quedara horas en el futuro y se saltara cambios.
String now() => DateTime.now().toUtc().toIso8601String();

String newSyncId() => const Uuid().v4();

/// Identificador fijo del usuario Admin por defecto (para local y Supabase).
const String kDefaultAdminSyncId = '00000000-0000-4000-8000-000000000001';

String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();

String generateRandomPassword({int length = 12}) {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789";
  final random = dart_math.Random.secure();
  return List.generate(
    length,
    (_) => chars[random.nextInt(chars.length)],
  ).join();
}

const _nameConnectors = {
  'de', 'del', 'la', 'las', 'el', 'los', 'y', 'o', 'u', 'e', 'a', 'al',
  'un', 'una', 'unos', 'unas', 'en', 'por', 'para', 'con', 'sin', 'sobre',
  'entre', 'hacia', 'desde', 'hasta',
};

String capitalizeName(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return input;
  final words = trimmed.split(RegExp(r'\s+'));
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w.isEmpty) continue;
    final lower = w.toLowerCase();
    if (i > 0 && _nameConnectors.contains(lower)) {
      out.add(lower);
    } else {
      out.add(w.split('-').map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1)).join('-'));
    }
  }
  return out.join(' ');
}

// ────────────────────────── DATA CHANGE HOOK ──────────────────────────

typedef DataChangeCallback = void Function();
final List<DataChangeCallback> dataChangeCallbacks = [];

// ────────────────────────── DB SINGLETON ──────────────────────────

Database? _db;

/// Nombre visible de la app. Define la carpeta de datos (regla universal de
/// Compass Go: las carpetas usan el nombre de la app, no el identificador).
const String kAppName = 'ELA Academy';

/// Slug técnico de la app. **El archivo de base de datos siempre se llama
/// `<slug>.db`**: si algún día cambia el nombre de la app, cambia este valor y
/// la base se migra sola (ver `_legacyDbFiles`).
const String kAppSlug = 'ela_academy';

const String _dbFileName = '$kAppSlug.db';

/// Carpeta de datos usada antes de adoptar el nombre de la app como carpeta.
const String _legacyAppFolder = 'com.keimerlabs.ela_academy';

/// Nombres de archivo usados antes de adoptar `<slug>.db`. Se prueban en orden
/// cuando la base nueva todavía no existe.
const List<String> _legacyDbFiles = ['school_tracker.db'];

/// Base de datos de escritorio por plataforma: Windows `%LOCALAPPDATA%`,
/// macOS `~/Library/Application Support`, Linux `$XDG_DATA_HOME` (o
/// `~/.local/share`). Devuelve null en Android/iOS (carpeta sandbox propia).
String? _desktopDataBase() {
  final env = Platform.environment;
  if (Platform.isWindows) {
    final local = env['LOCALAPPDATA']?.trim();
    if (local != null && local.isNotEmpty) return local;
    final home = (env['USERPROFILE'] ?? env['HOME'])?.trim();
    if (home != null && home.isNotEmpty) {
      return p.join(home, 'AppData', 'Local');
    }
    return null;
  }
  if (Platform.isMacOS) {
    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      return p.join(home, 'Library', 'Application Support');
    }
    return null;
  }
  if (Platform.isLinux) {
    final xdg = env['XDG_DATA_HOME']?.trim();
    if (xdg != null && xdg.isNotEmpty) return xdg;
    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      return p.join(home, '.local', 'share');
    }
    return null;
  }
  return null;
}

/// Carpeta de datos de la app. En escritorio vive en la base de datos de la
/// plataforma bajo `ELA Academy` (p. ej. `%LOCALAPPDATA%\ELA Academy`,
/// `$XDG_DATA_HOME/ELA Academy`). En Android/iOS se usa el soporte de la app.
Future<Directory> appDataDirectory() async {
  if (Platform.isAndroid || Platform.isIOS) {
    final support = await getApplicationSupportDirectory();
    if (!await support.exists()) await support.create(recursive: true);
    return support;
  }
  final base = _desktopDataBase();
  if (base == null) {
    final support = await getApplicationSupportDirectory();
    if (!await support.exists()) await support.create(recursive: true);
    return support;
  }
  final dir = Directory(p.join(base, kAppName));
  await _migrateLegacyAppDir(dir, Directory(p.join(base, _legacyAppFolder)));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Mueve la carpeta de datos antigua (`com.keimerlabs.ela_academy`) a la nueva
/// con el nombre de la app. Solo actúa si la nueva no tiene contenido.
Future<void> _migrateLegacyAppDir(Directory target, Directory legacy) async {
  if (!await legacy.exists()) return;
  var targetHasFiles = false;
  if (await target.exists()) {
    targetHasFiles = !(await target.list().isEmpty);
  }
  if (targetHasFiles) return;
  if (await target.exists()) {
    try {
      await target.delete();
    } catch (_) {}
  }
  try {
    await target.parent.create(recursive: true);
    await legacy.rename(target.path);
    await _removeStaleShm(target);
    await _linkLegacyToTarget(legacy, target);
    return;
  } catch (_) {}
  try {
    await _copyDirectory(legacy, target);
    if (await target.exists()) {
      await _removeStaleShm(target);
      try {
        await legacy.delete(recursive: true);
      } catch (_) {}
      await _linkLegacyToTarget(legacy, target);
    }
  } catch (_) {}
}

/// Elimina los `-shm` que quedaron de una carpeta antigua. El `-shm` es el
/// índice mmap de SQLite para el WAL: si se mueve/copia con un tamaño o
/// cabecera inconsistente, abrir la base puede provocar SIGBUS. SQLite lo
/// reconstruye solo a partir del `.db` y del `-wal`.
Future<void> _removeStaleShm(Directory dir) async {
  try {
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.db-shm')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  } catch (_) {}
}

/// Deja un enlace en la ruta antigua hacia la carpeta nueva para que plugins
/// que usan path_provider (p. ej. shared_preferences en Linux/macOS, que
/// resuelve por applicationId) sigan leyendo/escribiendo dentro de la carpeta
/// con el nombre de la app.
Future<void> _linkLegacyToTarget(Directory legacy, Directory target) async {
  if (Platform.isWindows) return;
  try {
    if (await Link(legacy.path).exists() || await legacy.exists()) return;
    await Link(legacy.path).create(target.path);
  } catch (_) {}
}

Future<void> _copyDirectory(Directory src, Directory dst) async {
  await dst.create(recursive: true);
  await for (final entity in src.list(followLinks: false)) {
    final name = p.basename(entity.path);
    final to = p.join(dst.path, name);
    if (entity is Directory) {
      await _copyDirectory(entity, Directory(to));
    } else if (entity is File) {
      await entity.copy(to);
    } else if (entity is Link) {
      try {
        await Link(to).create(await entity.target());
      } catch (_) {}
    }
  }
}

/// Candidatos legacy, en orden de preferencia: carpeta de datos antigua con el
/// identificador y, después, Documentos (ubicación original).
Future<List<String>> _legacyDbPaths() async {
  final paths = <String>[];
  final base = _desktopDataBase();
  if (base != null) {
    final legacyDir = p.join(base, _legacyAppFolder);
    paths.add(p.join(legacyDir, _dbFileName));
    for (final name in _legacyDbFiles) {
      paths.add(p.join(legacyDir, name));
    }
  }
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.trim().isNotEmpty) {
      for (final name in _legacyDbFiles) {
        paths.add(p.join(local, kAppName, name));
      }
    }
  }
  try {
    final docs = await getApplicationDocumentsDirectory();
    for (final name in _legacyDbFiles) {
      paths.add(p.join(docs.path, name));
    }
  } catch (_) {}
  return paths;
}

/// Mueve la base de datos (y su WAL/SHM) al nombre nuevo. Solo actúa una vez:
/// si ya existe la base nueva, no toca nada.
Future<void> _migrateLegacyDb(String newPath) async {
  if (File(newPath).existsSync()) return;
  for (final legacyPath in await _legacyDbPaths()) {
    if (!File(legacyPath).existsSync()) continue;
    // El `-shm` no se migra: es un índice transitorio mmap que SQLite
    // reconstruye desde el `-wal`; moverlo puede dejar un tamaño inconsistente
    // y hacer que la primera apertura termine en SIGBUS.
    final staleShm = File('$newPath-shm');
    if (await staleShm.exists()) {
      try {
        await staleShm.delete();
      } catch (_) {}
    }
    for (final suffix in ['', '-wal']) {
      final src = File('$legacyPath$suffix');
      if (!src.existsSync()) continue;
      try {
        await src.rename('$newPath$suffix');
      } catch (_) {
        // Distinto volumen o archivo bloqueado: copiar y borrar.
        try {
          await src.copy('$newPath$suffix');
          await src.delete();
        } catch (_) {}
      }
    }
    if (File(newPath).existsSync()) return;
  }
}

Future<Database> getDb() async {
  if (_db != null) return _db!;
  await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  final folder = await appDataDirectory();
  final path = p.join(folder.path, _dbFileName);
  await _migrateLegacyDb(path);
  _db = sqlite3.open(path);
  _db!.execute('PRAGMA journal_mode=WAL');
  _db!.execute('PRAGMA foreign_keys=ON');
  await _ensureSchema(_db!);
  return _db!;
}

void resetDb() {
  _db?.close();
  _db = null;
}

// ────────────────────────── SCHEMA ──────────────────────────

Future<void> _ensureSchema(Database d) async {
  for (final sql in _localSchema.values) {
    try {
      d.execute(sql);
    } catch (_) {}
  }
  for (final sql in _syncIdIndexes) {
    try {
      d.execute(sql);
    } catch (_) {}
  }
  for (final sql in _localMigrations) {
    try {
      d.execute(sql);
    } catch (_) {}
  }
  for (final sql in _seedSql) {
    try {
      d.execute(sql);
    } catch (_) {}
  }
  await _migrateGradeDropFk(d);
  await _migrateD1Config(d);
  _migrateMembersMergeV1(d);
  _backfillMembersColumns(d);
  _migrateDropLegacyTeacherColumns(d);
  _backfillSyncIds(d);
  _backfillEnrollmentDates(d);
  _backfillLevelStartedAt(d);
  _backfillCursoNames(d);
}

/// El nombre del curso ahora incluye la modalidad («Curso Adolescentes 2026 -
/// 2028»). Los cursos con el formato viejo («Curso 2026 - 2028») se renombran
/// al arrancar y se re-sella `updated_at` para que el cambio viaje a la nube.
/// Es idempotente: si el nombre ya es el esperado no toca la fila.
void _backfillCursoNames(Database d) {
  try {
    final rows = d.select(
      'SELECT id, name, modality, start_year, end_year FROM curso '
      "WHERE modality IS NOT NULL AND modality != '' "
      'AND start_year IS NOT NULL AND end_year IS NOT NULL',
    );
    if (rows.isEmpty) return;
    final ts = now();
    final stmt = d.prepare(
      'UPDATE curso SET name = ?, updated_at = ? WHERE id = ?',
    );
    var changed = false;
    for (final r in rows) {
      final modality = (r['modality'] as String).trim();
      final desired = 'Curso $modality ${r['start_year']} - ${r['end_year']}';
      if ((r['name'] as String?) == desired) continue;
      stmt.execute([desired, ts, r['id']]);
      changed = true;
    }
    stmt.close();
    if (changed) afterMutation();
  } catch (_) {}
}

/// `level_started_at` marca cuándo empezó el nivel actual del estudiante y es lo que
/// usa el aviso de "toca promover". En los estudiantes viejos se deriva de la
/// inscripción (o del alta) para que el aviso no arranque en cero.
void _backfillLevelStartedAt(Database d) {
  try {
    d.execute(
      "UPDATE student SET level_started_at = substr("
      "COALESCE(NULLIF(enrollment_date, ''), NULLIF(substr(created_at, 1, 10), '')), 1, 10) "
      "WHERE (level_started_at IS NULL OR level_started_at = '') "
      "AND (enrollment_date IS NOT NULL AND enrollment_date != '' "
      "     OR created_at IS NOT NULL AND created_at != '')",
    );
  } catch (_) {}
}

/// `enrollment_date` existía en el esquema pero nunca se escribía, así que los
/// estudiantes viejos la tienen NULL. Se rellena con la fecha de alta para que el
/// cobro pueda empezar en el mes correcto. No se toca `updated_at`: el valor se
/// deriva de `created_at`, así que cada equipo lo calcula igual sin re-subirlo.
void _backfillEnrollmentDates(Database d) {
  try {
    d.execute(
      "UPDATE student SET enrollment_date = substr(created_at, 1, 10) "
      "WHERE (enrollment_date IS NULL OR enrollment_date = '') "
      "AND created_at IS NOT NULL AND created_at != ''",
    );
  } catch (_) {}
}

/// Los niveles y modalidades del seed nacieron sin `sync_id`, así que el motor
/// de sync los descartaba (`WHERE sync_id IS NOT NULL`). Se les asigna uno para
/// que viajen a la nube y al resto de equipos.
///
/// El historial de cursos se creó por migración con el `updated_at` viejo del
/// estudiante, así que quedó siempre por detrás del cursor de push. Se re-sella
/// una sola vez (marca local `history_resync_v1`, no se sincroniza) para que se
/// suba y deje de estar solo en este equipo.
void _backfillSyncIds(Database d) {
  final ts = now();
  for (final table in ['level', 'modality']) {
    try {
      d.execute(
        "UPDATE $table SET sync_id = lower(hex(randomblob(16))), updated_at = ? "
        "WHERE sync_id IS NULL OR sync_id = ''",
        [ts],
      );
    } catch (_) {}
  }
  try {
    d.execute(
      "UPDATE monthly_expense SET sync_id = lower(hex(randomblob(16))), "
      'updated_at = ?, created_at = COALESCE(created_at, ?) '
      "WHERE sync_id IS NULL OR sync_id = ''",
      [ts, ts],
    );
  } catch (_) {}
  try {
    final done = d.select(
      "SELECT value FROM settings WHERE key = 'history_resync_v1'",
    );
    if (done.isEmpty) {
      d.execute('UPDATE student_curso_history SET updated_at = ?', [ts]);
      d.execute(
        'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        ['history_resync_v1', '1', ts],
      );
    }
  } catch (_) {}
}

Future<void> _migrateD1Config(Database d) async {
  try {
    d.execute('INSERT OR IGNORE INTO d1_config (id) VALUES (1)');
    String? read(String key) {
      final rows = d.select('SELECT value FROM settings WHERE key = ?', [key]);
      if (rows.isEmpty) return null;
      final v = rows.first['value'] as String?;
      return (v == null || v.trim().isEmpty) ? null : v;
    }

    final url = read('d1_worker_url');
    final key = read('d1_school_key');
    final device = read('d1_device_id');
    final pull = read('d1_pull_cursor');
    final push = read('d1_push_cursor');
    if (url == null && key == null && device == null && pull == null && push == null) return;

    final row = d.select('SELECT worker_url FROM d1_config WHERE id = 1').first;
    final current = (row['worker_url'] as String?) ?? '';
    if (current.isEmpty) {
      d.execute(
        'UPDATE d1_config SET worker_url = ?, school_key = ?, device_id = ?, '
        'pull_cursor = ?, push_cursor = ?, updated_at = ? WHERE id = 1',
        [url ?? '', key ?? '', device ?? '', pull, push, now()],
      );
    }
    d.execute(
      "DELETE FROM settings WHERE key IN ('d1_worker_url','d1_school_key',"
      "'d1_device_id','d1_pull_cursor','d1_push_cursor')",
    );
  } catch (_) {}
}

final Map<String, String> _localSchema = {
  // La tabla `teacher` ya no se crea: profesores y usuarios viven en `users`.
  // En instalaciones viejas la migración la renombra a `teacher_legacy_merge_v1`.
  'student':
      'CREATE TABLE IF NOT EXISTS student ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'name TEXT NOT NULL, email TEXT, phone TEXT, birth_date TEXT, '
      'enrollment_date TEXT, teacher_id INTEGER, teacher_sync_id TEXT, '
      'level TEXT, modality TEXT, '
      'gender TEXT CHECK(gender IN (\'Masculino\',\'Femenino\',\'Otro\')), '
      'status TEXT DEFAULT \'active\' CHECK(status IN (\'active\',\'inactive\',\'graduated\')), '
      'notes TEXT, curso_id INTEGER, curso_sync_id TEXT, level_started_at TEXT, '
      'created_at TEXT, updated_at TEXT, deleted_at TEXT'
      ')',
  'attendance':
      'CREATE TABLE IF NOT EXISTS attendance ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'date TEXT NOT NULL, '
      'status TEXT NOT NULL CHECK(status IN (\'present\',\'absent\',\'late\',\'excused\')), '
      'notes TEXT, created_at TEXT, updated_at TEXT, deleted_at TEXT'
      ')',
  'payment':
      'CREATE TABLE IF NOT EXISTS payment ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'amount REAL NOT NULL CHECK(amount>0), payment_date TEXT NOT NULL, '
      'payment_method TEXT CHECK(payment_method IN (\'cash\',\'card\',\'transfer\',\'other\')), '
      'concept TEXT, status TEXT DEFAULT \'completed\' CHECK(status IN (\'pending\',\'completed\',\'cancelled\')), '
      'month TEXT, year INTEGER, discount REAL DEFAULT 0, fine REAL DEFAULT 0, '
      'created_at TEXT, updated_at TEXT, deleted_at TEXT, '
      'whatsapp_pending INTEGER DEFAULT 0'
      ')',
  'level':
      'CREATE TABLE IF NOT EXISTS level ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'name TEXT NOT NULL UNIQUE, display_order INTEGER NOT NULL, '
      'created_at TEXT, updated_at TEXT, deleted_at TEXT'
      ')',
  'modality':
      'CREATE TABLE IF NOT EXISTS modality ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'name TEXT NOT NULL UNIQUE, '
      'created_at TEXT, updated_at TEXT'
      ')',
  'settings':
      'CREATE TABLE IF NOT EXISTS settings ('
      'key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT'
      ')',
  'd1_config':
      'CREATE TABLE IF NOT EXISTS d1_config ('
      'id INTEGER PRIMARY KEY CHECK (id = 1), '
      "worker_url TEXT NOT NULL DEFAULT '', "
      "school_key TEXT NOT NULL DEFAULT '', "
      "device_id TEXT NOT NULL DEFAULT '', "
      'pull_cursor TEXT, push_cursor TEXT, updated_at TEXT'
      ')',
  'users':
      'CREATE TABLE IF NOT EXISTS users ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'name TEXT NOT NULL, username TEXT, '
      'role TEXT NOT NULL CHECK(role IN (\'Administrador\',\'Staff\')), '
      'password_hash TEXT, permissions TEXT, '
      'is_teacher INTEGER DEFAULT 0, email TEXT, phone TEXT, address TEXT, '
      'created_at TEXT, updated_at TEXT, deleted_at TEXT'
      ')',
  'sync_deletions':
      'CREATE TABLE IF NOT EXISTS sync_deletions ('
      'table_name TEXT NOT NULL, sync_id TEXT NOT NULL, deleted_at TEXT NOT NULL, '
      'PRIMARY KEY (table_name, sync_id)'
      ')',
  'sync_batch':
      'CREATE TABLE IF NOT EXISTS sync_batch ('
      'table_name TEXT NOT NULL, last_sync TEXT, '
      'data TEXT, row_count INTEGER, created_at TEXT, '
      'PRIMARY KEY (table_name, last_sync)'
      ')',
  'grade':
      'CREATE TABLE IF NOT EXISTS grade ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'level TEXT NOT NULL, '
      'score REAL NOT NULL CHECK(score >= 0 AND score <= 100), '
      'max_score REAL DEFAULT 100, grading_period TEXT, comment TEXT, '
      'created_at TEXT, updated_at TEXT'
      ')',
  'receipt_history':
      'CREATE TABLE IF NOT EXISTS receipt_history ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'student_name TEXT NOT NULL, '
      'amount REAL NOT NULL DEFAULT 0, '
      "sent_at TEXT NOT NULL, "
      "channel TEXT NOT NULL DEFAULT 'whatsapp'"
      ')',
  'monthly_expense':
      'CREATE TABLE IF NOT EXISTS monthly_expense ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'month INTEGER NOT NULL, year INTEGER NOT NULL, '
      'concept TEXT NOT NULL, amount REAL NOT NULL, '
      'created_at TEXT, updated_at TEXT'
      ')',
  'payment_exemption':
      'CREATE TABLE IF NOT EXISTS payment_exemption ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'month TEXT NOT NULL, year INTEGER NOT NULL, '
      'created_at TEXT, updated_at TEXT, '
      'UNIQUE(student_id, month, year)'
      ')',
  'curso':
      'CREATE TABLE IF NOT EXISTS curso ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'name TEXT NOT NULL, '
      'modality TEXT, '
      'start_year INTEGER, end_year INTEGER, '
      'status TEXT DEFAULT \'active\' CHECK(status IN (\'active\',\'closed\')), '
      'created_at TEXT, updated_at TEXT'
      ')',
  'student_curso_history':
      'CREATE TABLE IF NOT EXISTS student_curso_history ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'curso_id INTEGER, curso_sync_id TEXT, curso_name TEXT, '
      'started_at TEXT, ended_at TEXT, '
      'created_at TEXT, updated_at TEXT'
      ')',
  'student_teacher_history':
      'CREATE TABLE IF NOT EXISTS student_teacher_history ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'teacher_id INTEGER, teacher_sync_id TEXT, teacher_name TEXT, '
      'started_at TEXT, ended_at TEXT, '
      'created_at TEXT, updated_at TEXT'
      ')',
};

final List<String> _syncIdIndexes = [
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_level_sync_id ON level(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_modality_sync_id ON modality(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_users_sync_id ON users(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_student_sync_id ON student(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_sync_id ON attendance(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_sync_id ON payment(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_exemption_sync_id ON payment_exemption(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_grade_sync_id ON grade(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_curso_sync_id ON curso(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_sch_sync_id ON student_curso_history(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_sth_sync_id ON student_teacher_history(sync_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_monthly_expense_sync_id ON monthly_expense(sync_id)',
];

final List<String> _localMigrations = [
  'ALTER TABLE payment ADD COLUMN fine REAL DEFAULT 0',
  'ALTER TABLE grade ADD COLUMN sync_id TEXT',
  'ALTER TABLE grade ADD COLUMN student_sync_id TEXT',
  'ALTER TABLE grade ADD COLUMN updated_at TEXT',
  'ALTER TABLE student ADD COLUMN curso_id INTEGER',
  'ALTER TABLE teacher ADD COLUMN permissions TEXT',
  'ALTER TABLE student ADD COLUMN final_grade REAL',
  'ALTER TABLE student ADD COLUMN curso_sync_id TEXT',
  'ALTER TABLE users ADD COLUMN is_teacher INTEGER DEFAULT 0',
  'ALTER TABLE users ADD COLUMN email TEXT',
  'ALTER TABLE users ADD COLUMN phone TEXT',
  'ALTER TABLE users ADD COLUMN address TEXT',
  'ALTER TABLE student ADD COLUMN level_started_at TEXT',
  'INSERT INTO student_curso_history (student_id, student_sync_id, curso_id, curso_sync_id, '
      'curso_name, started_at, sync_id, created_at, updated_at) '
      'SELECT s.id, s.sync_id, s.curso_id, c.sync_id, c.name, '
      "COALESCE(s.updated_at, s.created_at, datetime('now')), "
      "lower(hex(randomblob(16))), COALESCE(s.updated_at, s.created_at, datetime('now')), "
      "COALESCE(s.updated_at, s.created_at, datetime('now')) "
      'FROM student s JOIN curso c ON c.id = s.curso_id '
      'WHERE s.curso_id IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM student_curso_history h WHERE h.student_id = s.id)',
  'INSERT INTO student_teacher_history (student_id, student_sync_id, teacher_id, teacher_sync_id, '
      'teacher_name, started_at, sync_id, created_at, updated_at) '
      'SELECT s.id, s.sync_id, s.teacher_id, u.sync_id, u.name, '
      "COALESCE(s.updated_at, s.created_at, datetime('now')), "
      "lower(hex(randomblob(16))), COALESCE(s.updated_at, s.created_at, datetime('now')), "
      "COALESCE(s.updated_at, s.created_at, datetime('now')) "
      'FROM student s JOIN users u ON u.id = s.teacher_id '
      'WHERE s.teacher_id IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM student_teacher_history h WHERE h.student_id = s.id)',
  // El nivel y la modalidad ya no son datos del profesor ni del curso:
  // pertenecen al estudiante (la modalidad se hereda del curso). Se eliminan
  // de las bases existentes; en una base nueva el DROP falla y se ignora.
  'ALTER TABLE users DROP COLUMN level',
  'ALTER TABLE users DROP COLUMN modality',
  'ALTER TABLE curso DROP COLUMN level',
  'ALTER TABLE monthly_expense ADD COLUMN sync_id TEXT',
  'ALTER TABLE monthly_expense ADD COLUMN updated_at TEXT',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_monthly_expense_sync_id ON monthly_expense(sync_id)',
];

final List<String> _seedSql = [
  "INSERT OR IGNORE INTO level (name, display_order) VALUES "
      "('1er Nivel',1),('2do Nivel',2),('3er Nivel',3),('4to Nivel',4),"
      "('5to Nivel',5),('6to Nivel',6),('7mo Nivel',7),('8vo Nivel',8),"
      "('9no Nivel',9),('10mo Nivel',10)",
  "INSERT OR IGNORE INTO modality (name) VALUES ('Niños'),('Adolescentes')",
  "INSERT OR IGNORE INTO settings (key, value) VALUES ('monthly_price','460.00')",
];

Future<void> _migrateGradeDropFk(Database d) async {
  try {
    final rows = d.select(
      'SELECT COUNT(*) as cnt FROM sqlite_master '
      "WHERE type='table' AND name='grade_v2'",
    );
    if ((rows.first['cnt'] as int) > 0) return;
    d.execute('PRAGMA foreign_keys = OFF');
    d.execute(
      'CREATE TABLE grade_v2 ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, sync_id TEXT UNIQUE, '
      'student_id INTEGER NOT NULL, student_sync_id TEXT, '
      'level TEXT NOT NULL, '
      'score REAL NOT NULL CHECK(score >= 0 AND score <= 100), '
      'max_score REAL DEFAULT 100, grading_period TEXT, comment TEXT, '
      'created_at TEXT, updated_at TEXT'
      ')',
    );
    d.execute('INSERT INTO grade_v2 SELECT * FROM grade');
    d.execute('DROP TABLE grade');
    d.execute('ALTER TABLE grade_v2 RENAME TO grade');
    d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_grade_sync_id ON grade(sync_id)',
    );
    d.execute('PRAGMA foreign_keys = ON');
  } catch (_) {}
}

bool _membersMergeDone(Database d) {
  try {
    final rows = d.select(
      "SELECT value FROM settings WHERE key IN ('members_merge_v1', 'people_merge_v1') "
      "AND value = '1' LIMIT 1",
    );
    return rows.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Fase 2: fusión física. Reapunta `student`/`curso` de `teacher.id` a
/// `users.id`, copia el flag de profesor y archiva la tabla `teacher` como
/// `teacher_legacy_merge_v1`. Idempotente por el flag `members_merge_v1`
/// (se acepta el antiguo `people_merge_v1` para bases existentes).
void _migrateMembersMergeV1(Database d) {
  if (_membersMergeDone(d)) return;
  try {
    final exists = d.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'teacher'",
    );
    if (exists.isEmpty) {
      d.execute(
        "INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES ('members_merge_v1', '1', ?)",
        [now()],
      );
      return;
    }
    d.execute('BEGIN');
    try {
      d.execute('DROP TABLE IF EXISTS mig_teacher_map');
      d.execute(
        'CREATE TEMP TABLE mig_teacher_map ('
        'old_teacher_id INTEGER PRIMARY KEY, new_user_id INTEGER, new_user_sync_id TEXT)',
      );
      d.execute('''
        INSERT OR IGNORE INTO mig_teacher_map (old_teacher_id, new_user_id, new_user_sync_id)
        SELECT t.id, u.id, u.sync_id
        FROM teacher t
        JOIN users u ON (u.teacher_id = t.id OR u.username = t.name)
          AND u.deleted_at IS NULL
        GROUP BY t.id
      ''');
      d.execute(
        'UPDATE users SET is_teacher = 1 WHERE id IN '
        '(SELECT new_user_id FROM mig_teacher_map)',
      );
      d.execute('''
        UPDATE student SET
          teacher_id = (SELECT m.new_user_id FROM mig_teacher_map m
                        WHERE m.old_teacher_id = student.teacher_id),
          teacher_sync_id = (SELECT m.new_user_sync_id FROM mig_teacher_map m
                             WHERE m.old_teacher_id = student.teacher_id)
        WHERE teacher_id IN (SELECT old_teacher_id FROM mig_teacher_map)
      ''');
      d.execute('''
        UPDATE curso SET
          teacher_id = (SELECT m.new_user_id FROM mig_teacher_map m
                        WHERE m.old_teacher_id = curso.teacher_id),
          teacher_sync_id = (SELECT m.new_user_sync_id FROM mig_teacher_map m
                             WHERE m.old_teacher_id = curso.teacher_id)
        WHERE teacher_id IN (SELECT old_teacher_id FROM mig_teacher_map)
      ''');
      // Referencias que solo tenían sync_id (sin id local).
      d.execute('''
        UPDATE student SET teacher_sync_id = (
          SELECT u.sync_id FROM teacher t
          JOIN users u ON (u.teacher_id = t.id OR u.username = t.name)
            AND u.deleted_at IS NULL
          WHERE t.sync_id = student.teacher_sync_id LIMIT 1)
        WHERE teacher_id IS NULL AND teacher_sync_id IS NOT NULL
      ''');
      d.execute('''
        UPDATE curso SET teacher_sync_id = (
          SELECT u.sync_id FROM teacher t
          JOIN users u ON (u.teacher_id = t.id OR u.username = t.name)
            AND u.deleted_at IS NULL
          WHERE t.sync_id = curso.teacher_sync_id LIMIT 1)
        WHERE teacher_id IS NULL AND teacher_sync_id IS NOT NULL
      ''');
      // Referencias huérfanas que no correspondían a ningún profesor.
      d.execute(
        'UPDATE student SET teacher_id = NULL, teacher_sync_id = NULL '
        'WHERE teacher_id IS NOT NULL AND teacher_id NOT IN (SELECT id FROM users)',
      );
      d.execute(
        'UPDATE curso SET teacher_id = NULL, teacher_sync_id = NULL '
        'WHERE teacher_id IS NOT NULL AND teacher_id NOT IN (SELECT id FROM users)',
      );
      d.execute('UPDATE users SET teacher_id = NULL, teacher_sync_id = NULL');
      d.execute('ALTER TABLE teacher RENAME TO teacher_legacy_merge_v1');
      d.execute(
        "INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES ('members_merge_v1', '1', ?)",
        [now()],
      );
      // Forzar un pull/push completo contra el esquema nuevo.
      try {
        d.execute('UPDATE d1_config SET pull_cursor = NULL, push_cursor = NULL');
      } catch (_) {}
      d.execute('COMMIT');
    } catch (_) {
      try {
        d.execute('ROLLBACK');
      } catch (_) {}
    }
  } catch (_) {}
}

/// Fase 1: rellena los campos de profesor en `users` a partir de las filas
/// todavía existentes en `teacher`. Es idempotente: no sobrescribe valores
/// que el usuario ya tenga, y el `is_teacher` se deriva del vínculo real.
void _backfillMembersColumns(Database d) {
  if (_membersMergeDone(d)) return;
  try {
    d.execute('''
      UPDATE users SET
        is_teacher = CASE WHEN is_teacher = 1 OR teacher_id IS NOT NULL
          OR EXISTS (SELECT 1 FROM teacher t
                     WHERE t.deleted_at IS NULL AND t.name = users.username)
          THEN 1 ELSE 0 END,
        email = COALESCE(NULLIF(email, ''),
          (SELECT t.email FROM teacher t WHERE t.id = users.teacher_id AND t.deleted_at IS NULL)),
        phone = COALESCE(NULLIF(phone, ''),
          (SELECT t.phone FROM teacher t WHERE t.id = users.teacher_id AND t.deleted_at IS NULL)),
        address = COALESCE(NULLIF(address, ''),
          (SELECT t.address FROM teacher t WHERE t.id = users.teacher_id AND t.deleted_at IS NULL))
      WHERE deleted_at IS NULL
    ''');
  } catch (_) {}
}

/// El curso ya no pertenece a un profesor y el usuario ya no apunta a un
/// profesor legacy: la relación vive en `student.teacher_id`. Se eliminan las
/// columnas antiguas de `users` y `curso` (solo si existen).
void _migrateDropLegacyTeacherColumns(Database d) {
  for (final sql in const [
    'ALTER TABLE users DROP COLUMN teacher_sync_id',
    'ALTER TABLE users DROP COLUMN teacher_id',
    'ALTER TABLE curso DROP COLUMN teacher_sync_id',
    'ALTER TABLE curso DROP COLUMN teacher_id',
  ]) {
    try {
      d.execute(sql);
    } catch (_) {}
  }
}

// ────────────────────────── MODELS ──────────────────────────
class TeacherWithCount {
  final int id;
  final String? syncId;
  final String name;
  final String? email;
  final String? phone;
  final String? address;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  final String? role;
  final String? permissions;
  final String? username;
  final int studentCount;
  TeacherWithCount({
    required this.id,
    this.syncId,
    required this.name,
    this.email,
    this.phone,
    this.address,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.role,
    this.permissions,
    this.username,
    this.studentCount = 0,
  });
}

class PaymentWithStudent {
  final int id;
  final String? syncId;
  final int studentId;
  final String? studentSyncId;
  final double amount;
  final String paymentDate;
  final String? paymentMethod;
  final String? concept;
  final String? status;
  final String? month;
  final int? year;
  final double discount;
  final double fine;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  final int whatsappPending;
  final String studentName;
  final String? studentPhone;
  PaymentWithStudent({
    required this.id,
    this.syncId,
    required this.studentId,
    this.studentSyncId,
    required this.amount,
    required this.paymentDate,
    this.paymentMethod,
    this.concept,
    this.status,
    this.month,
    this.year,
    this.discount = 0,
    this.fine = 0,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.whatsappPending = 0,
    required this.studentName,
    this.studentPhone,
  });
}

class AppUserRow {
  final int id;
  final String name;
  final String? username;
  final String role;
  final String? permissions;
  final String? teacherName;
  AppUserRow({
    required this.id,
    required this.name,
    this.username,
    required this.role,
    this.permissions,
    this.teacherName,
  });
}

class AttendanceRecord {
  final int id;
  final String? syncId;
  final int studentId;
  final String? studentSyncId;
  final String date;
  final String status;
  final String? notes;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  AttendanceRecord({
    required this.id,
    this.syncId,
    required this.studentId,
    this.studentSyncId,
    required this.date,
    required this.status,
    this.notes,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });
}

// ────────────────────────── UTILITY ──────────────────────────

void afterMutation() {
  // TODO: Phase 4 - trigger sync
}

Future<void> recreateSchema(Database d) async {
  for (final sql in _localSchema.values) {
    try { d.execute(sql); } catch (_) {}
  }
  for (final sql in _syncIdIndexes) {
    try { d.execute(sql); } catch (_) {}
  }
  for (final sql in _localMigrations) {
    try { d.execute(sql); } catch (_) {}
  }
  for (final sql in _seedSql) {
    try { d.execute(sql); } catch (_) {}
  }
  await _migrateGradeDropFk(d);
  await _migrateD1Config(d);
  _migrateMembersMergeV1(d);
  _backfillMembersColumns(d);
  _migrateDropLegacyTeacherColumns(d);
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: SETTINGS
// ═══════════════════════════════════════════════════════════════

Future<String?> getSetting(String key) async {
  final d = await getDb();
  final rows = d.select('SELECT value FROM settings WHERE key = ?', [key]);
  return rows.isEmpty ? null : rows.first['value'] as String?;
}

Future<void> setSetting(String key, String value) async {
  final d = await getDb();
  d.execute(
    'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
    [key, value, now()],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

/// Duración en años de una generación (curso). Se usa para calcular el año
/// final a partir del año de inicio. Configurable en Configuración.
Future<int> getCourseDurationYears() async {
  final raw = await getSetting('course_duration_years');
  final n = int.tryParse(raw ?? '');
  return (n == null || n <= 0) ? 3 : n;
}

/// Meses que un estudiante permanece en un nivel antes de que el sistema avise
/// que toca promover. Configurable en Configuración.
Future<int> getLevelCycleMonths() async {
  final raw = await getSetting('level_cycle_months');
  final n = int.tryParse(raw ?? '');
  return (n == null || n <= 0) ? 3 : n;
}

// ═══════════════════════════════════════════════════════════════
//  HISTORIAL DE RECIBOS ENVIADOS (local, no se sincroniza)
// ═══════════════════════════════════════════════════════════════

class ReceiptHistoryEntry {
  final int id;
  final String studentName;
  final double amount;
  final DateTime sentAt;
  final String channel;

  const ReceiptHistoryEntry({
    required this.id,
    required this.studentName,
    required this.amount,
    required this.sentAt,
    required this.channel,
  });
}

Future<void> logReceiptSent({
  required String studentName,
  required double amount,
  DateTime? sentAt,
  String channel = 'whatsapp',
}) async {
  final d = await getDb();
  final name = studentName.trim();
  d.execute(
    'INSERT INTO receipt_history (student_name, amount, sent_at, channel) '
    'VALUES (?, ?, ?, ?)',
    [
      name.isEmpty ? 'Estudiante' : name,
      amount,
      (sentAt ?? DateTime.now()).toIso8601String(),
      channel,
    ],
  );
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<List<ReceiptHistoryEntry>> getReceiptHistory({int limit = 50}) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT id, student_name, amount, sent_at, channel FROM receipt_history '
    'ORDER BY sent_at DESC, id DESC LIMIT ?',
    [limit],
  );
  return rows.map((r) {
    final parsed = DateTime.tryParse((r['sent_at'] as String?) ?? '');
    return ReceiptHistoryEntry(
      id: (r['id'] as num).toInt(),
      studentName: (r['student_name'] as String?) ?? '',
      amount: ((r['amount'] as num?) ?? 0).toDouble(),
      sentAt: parsed ?? DateTime.now(),
      channel: (r['channel'] as String?) ?? 'whatsapp',
    );
  }).toList();
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: LEVELS
// ═══════════════════════════════════════════════════════════════

class LevelRecord {
  final int id;
  final String? syncId;
  final String name;
  final int displayOrder;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  LevelRecord({
    required this.id,
    this.syncId,
    required this.name,
    required this.displayOrder,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });
}

Future<List<LevelRecord>> getLevels() async {
  final d = await getDb();
  return d.select('SELECT * FROM level ORDER BY display_order ASC').map((r) {
    return LevelRecord(
      id: r['id'] as int,
      syncId: r['sync_id'] as String?,
      name: r['name'] as String,
      displayOrder: r['display_order'] as int,
      createdAt: r['created_at'] as String?,
      updatedAt: r['updated_at'] as String?,
      deletedAt: r['deleted_at'] as String?,
    );
  }).toList();
}

Future<int> createLevel(String name, int displayOrder) async {
  final d = await getDb();
  d.execute(
    'INSERT INTO level (name, display_order, sync_id, updated_at) VALUES (?, ?, ?, ?)',
    [name, displayOrder, newSyncId(), now()],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return d.lastInsertRowId;
}

Future<void> updateLevel(int id, String name, int displayOrder) async {
  final d = await getDb();
  d.execute(
    'UPDATE level SET name = ?, display_order = ?, updated_at = ? WHERE id = ?',
    [name, displayOrder, now(), id],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteLevel(int id) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM level WHERE id = ?', [id]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['level', syncId, ts],
    );
  }
  d.execute('DELETE FROM level WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: MODALITIES
// ═══════════════════════════════════════════════════════════════

class ModalityRecord {
  final int id;
  final String? syncId;
  final String name;
  final String? createdAt;
  final String? updatedAt;
  ModalityRecord({
    required this.id,
    this.syncId,
    required this.name,
    this.createdAt,
    this.updatedAt,
  });
}

Future<List<ModalityRecord>> getModalities() async {
  final d = await getDb();
  return d.select('SELECT * FROM modality ORDER BY name ASC').map((r) {
    return ModalityRecord(
      id: r['id'] as int,
      syncId: r['sync_id'] as String?,
      name: r['name'] as String,
      createdAt: r['created_at'] as String?,
      updatedAt: r['updated_at'] as String?,
    );
  }).toList();
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: TEACHERS
// ═══════════════════════════════════════════════════════════════

Future<List<TeacherWithCount>> getTeachers() async {
  final d = await getDb();
  return d
      .select(
        'SELECT u.*, COALESCE(s.cnt, 0) as student_count '
        'FROM users u '
        'LEFT JOIN (SELECT teacher_id, COUNT(*) as cnt FROM student '
        "  WHERE deleted_at IS NULL AND status = 'active' GROUP BY teacher_id) s "
        'ON s.teacher_id = u.id '
        'WHERE u.is_teacher = 1 AND u.deleted_at IS NULL '
        'ORDER BY COALESCE(NULLIF(u.username, \'\'), u.name) ASC',
      )
      .map((r) {
        final username = (r['username'] as String?)?.trim();
        final displayName = (username != null && username.isNotEmpty)
            ? username
            : r['name'] as String;
        return TeacherWithCount(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          name: displayName,
          email: r['email'] as String?,
          phone: r['phone'] as String?,
          address: r['address'] as String?,
          createdAt: r['created_at'] as String?,
          updatedAt: r['updated_at'] as String?,
          deletedAt: r['deleted_at'] as String?,
          role: r['role'] as String?,
          permissions: r['permissions'] as String?,
          username: r['username'] as String?,
          studentCount: (r['student_count'] as num).toInt(),
        );
      })
      .toList();
}

Future<int> createTeacher({
  required String name,
  String? email,
  String? phone,
  String? address,
}) async {
  final d = await getDb();
  final trimmed = name.trim();
  final username = uniqueUsername(d, trimmed);
  d.execute(
    'INSERT INTO users (name, username, role, password_hash, permissions, '
    'is_teacher, email, phone, address, sync_id, updated_at) '
    'VALUES (?, ?, \'Staff\', ?, \'["students"]\', 1, ?, ?, ?, ?, ?)',
    [
      trimmed,
      username,
      sha256Hex(generateRandomPassword()),
      email,
      phone,
      address,
      newSyncId(),
      now(),
    ],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return d.lastInsertRowId;
}

class CreatedTeacher {
  final int teacherId;
  final String username;
  final String password;
  final bool passwordGenerated;
  const CreatedTeacher({
    required this.teacherId,
    required this.username,
    required this.password,
    required this.passwordGenerated,
  });
}

String uniqueUsername(Database d, String name, {int? excludeId}) {
  bool taken(String candidate) {
    // Los usuarios eliminados (soft delete) liberan su nombre: si no se
    // ignoran, crear un profesor con el mismo nombre cae en un slug genérico.
    final rows = d.select(
      'SELECT id FROM users WHERE username = ? AND deleted_at IS NULL LIMIT 1',
      [candidate],
    );
    if (rows.isEmpty) return false;
    return excludeId == null || rows.first['id'] != excludeId;
  }

  // El usuario es literal: si se escribe "Melida Alduvin", ese es su usuario.
  // Solo se añade un número detrás del mismo nombre cuando ese nombre ya está
  // ocupado por otra cuenta viva; nunca se genera un slug tipo "melida.alduvin".
  final raw = name.trim();
  if (!taken(raw)) return raw;
  var i = 2;
  while (taken('$raw $i')) {
    i++;
  }
  return '$raw $i';
}

/// Crea el profesor y su usuario Staff en una sola transacción. El profesor ya
/// no lleva nivel ni modalidad: ambos pertenecen al estudiante.
/// Devuelve la contraseña solo cuando se generó automáticamente.
Future<CreatedTeacher> createTeacherWithUser({
  required String name,
  String? email,
  String? phone,
  String? address,
  String? initialPassword,
  String? username,
  String role = 'Staff',
}) async {
  final d = await getDb();
  final ts = now();
  final trimmedName = name.trim();
  // Si no se indica un usuario se usa el nombre tal cual se escribió, para que
  // lo que muestra el modal de credenciales coincida con lo que se registró.
  final desiredUsername =
      (username == null || username.trim().isEmpty) ? trimmedName : username.trim();
  final resolvedUsername = uniqueUsername(d, desiredUsername);
  final generated = initialPassword == null || initialPassword.isEmpty;
  final plainPassword = generated ? generateRandomPassword() : initialPassword;

  d.execute('BEGIN');
  try {
    final userSyncId = newSyncId();
    d.execute(
      'INSERT INTO users (name, username, role, password_hash, permissions, '
      'is_teacher, email, phone, address, sync_id, updated_at) '
      'VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)',
      [
        trimmedName,
        resolvedUsername,
        role == 'Administrador' ? 'Administrador' : 'Staff',
        sha256Hex(plainPassword),
        // Un profesor nuevo arranca con lo mínimo: las páginas base del Staff
        // (asistencia, notas, estudiantes, members, información) más lo que
        // el administrador conceda después. Nunca pagos, usuarios o ajustes.
        '["students"]',
        email,
        phone,
        address,
        userSyncId,
        ts,
      ],
    );
    final teacherId = d.lastInsertRowId;

    d.execute('COMMIT');
    afterMutation();
    for (final cb in dataChangeCallbacks) {
      cb();
    }
    return CreatedTeacher(
      teacherId: teacherId,
      username: resolvedUsername,
      password: plainPassword,
      passwordGenerated: generated,
    );
  } catch (_) {
    try {
      d.execute('ROLLBACK');
    } catch (_) {}
    rethrow;
  }
}

/// Genera una contraseña nueva para el usuario del profesor.
/// Devuelve null si el profesor no tiene usuario activo.
Future<CreatedTeacher?> resetTeacherPassword(int teacherId) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT id, name, username FROM users WHERE id = ? AND deleted_at IS NULL LIMIT 1',
    [teacherId],
  );
  if (rows.isEmpty) return null;
  final row = rows.first;
  final password = generateRandomPassword();
  d.execute('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?', [
    sha256Hex(password),
    now(),
    row['id'] as int,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return CreatedTeacher(
    teacherId: teacherId,
    username: row['username'] as String? ?? row['name'] as String,
    password: password,
    passwordGenerated: true,
  );
}

Future<String?> updateTeacher(
  int id, {
  required String name,
  String? username,
  String? email,
  String? phone,
  String? address,
}) async {
  final d = await getDb();
  final oldRows = d.select(
    'SELECT name, username FROM users WHERE id = ? AND deleted_at IS NULL LIMIT 1',
    [id],
  );
  if (oldRows.isEmpty) return null;
  final oldName = oldRows.first['name'] as String?;
  final oldUsername = (oldRows.first['username'] as String?) ?? '';
  final desiredUsername = (username ?? '').trim();
  final resolvedName = desiredUsername.isNotEmpty
      ? uniqueUsername(d, desiredUsername, excludeId: id)
      : (oldName != null && oldName != name)
          ? uniqueUsername(d, name, excludeId: id)
          : oldUsername.isNotEmpty
              ? oldUsername
              : name;
  d.execute(
    'UPDATE users SET name = ?, username = ?, email = ?, phone = ?, '
    'address = ?, is_teacher = 1, updated_at = ? '
    'WHERE id = ?',
    [name, resolvedName, email, phone, address, now(), id],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return resolvedName;
}

/// En el modelo unificado, «quitar el rol de profesor» es solo bajar el flag.
/// La persona y su cuenta de acceso se conservan.
Future<void> deleteTeacher(int id) async {
  final d = await getDb();
  d.execute(
    'UPDATE users SET is_teacher = 0, updated_at = ? WHERE id = ?',
    [now(), id],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<int> countStudentsForTeacher(int teacherId) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT COUNT(*) AS c FROM student WHERE teacher_id = ? AND deleted_at IS NULL',
    [teacherId],
  );
  return (rows.first['c'] as num).toInt();
}

Future<void> updateTeachersPermissions(int id, String permissions) async {
  final d = await getDb();
  d.execute('UPDATE users SET permissions = ?, updated_at = ? WHERE id = ?', [
    permissions,
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: STUDENTS
// ═══════════════════════════════════════════════════════════════

class StudentRecord {
  final int id;
  final String? syncId;
  final String name;
  final String? email;
  final String? phone;
  final String? birthDate;
  final String? enrollmentDate;
  final int? teacherId;
  final String? teacherSyncId;
  final String? level;
  final String? modality;
  final String? gender;
  final String? status;
  final String? notes;
  final int? cursoId;
  final String? levelStartedAt;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  StudentRecord({
    required this.id,
    this.syncId,
    required this.name,
    this.email,
    this.phone,
    this.birthDate,
    this.enrollmentDate,
    this.teacherId,
    this.teacherSyncId,
    this.level,
    this.modality,
    this.gender,
    this.status,
    this.notes,
    this.cursoId,
    this.levelStartedAt,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });
}

Future<List<StudentRecord>> searchStudents(String query) async {
  final d = await getDb();
  final q = '%$query%';
  return d
      .select(
        'SELECT * FROM student WHERE name LIKE ? OR email LIKE ? ORDER BY name ASC',
        [q, q],
      )
      .map(_mapStudent)
      .toList();
}

Future<List<StudentRecord>> getAllStudents() async {
  final d = await getDb();
  return d
      .select('SELECT * FROM student ORDER BY name ASC')
      .map((r) {
        final rec = _mapStudent(r);
        final normalized = capitalizeName(rec.name);
        if (normalized != rec.name) {
          return StudentRecord(
            id: rec.id,
            syncId: rec.syncId,
            name: normalized,
            email: rec.email,
            phone: rec.phone,
            birthDate: rec.birthDate,
            enrollmentDate: rec.enrollmentDate,
            teacherId: rec.teacherId,
            teacherSyncId: rec.teacherSyncId,
            level: rec.level,
            modality: rec.modality,
            gender: rec.gender,
            status: rec.status,
            notes: rec.notes,
            cursoId: rec.cursoId,
            levelStartedAt: rec.levelStartedAt,
            createdAt: rec.createdAt,
            updatedAt: rec.updatedAt,
            deletedAt: rec.deletedAt,
          );
        }
        return rec;
      })
      .toList();
}

StudentRecord _mapStudent(Row r) => StudentRecord(
  id: r['id'] as int,
  syncId: r['sync_id'] as String?,
  name: r['name'] as String,
  email: r['email'] as String?,
  phone: r['phone'] as String?,
  birthDate: r['birth_date'] as String?,
  enrollmentDate: r['enrollment_date'] as String?,
  teacherId: r['teacher_id'] as int?,
  teacherSyncId: r['teacher_sync_id'] as String?,
  level: r['level'] as String?,
  modality: r['modality'] as String?,
  gender: r['gender'] as String?,
  status: r['status'] as String?,
  notes: r['notes'] as String?,
  cursoId: r['curso_id'] as int?,
  levelStartedAt: r['level_started_at'] as String?,
  createdAt: r['created_at'] as String?,
  updatedAt: r['updated_at'] as String?,
  deletedAt: r['deleted_at'] as String?,
);

Future<int> createStudent({
  required String name,
  String? email,
  String? phone,
  String? birthDate,
  int? teacherId,
  String? level,
  String? modality,
  String? gender,
  String? status,
  int? cursoId,
  String? enrollmentDate,
}) async {
  final d = await getDb();
  final teacherSyncId = teacherId != null
      ? (d.select('SELECT sync_id FROM users WHERE id = ?', [
              teacherId,
            ]).firstOrNull?['sync_id']
            as String?)
      : null;
  final cursuSyncId = cursoId != null
      ? (d.select('SELECT sync_id FROM curso WHERE id = ?', [cursoId])
          .firstOrNull?['sync_id'] as String?)
      : null;
  // La modalidad la define el curso; el estudiante la hereda.
  final resolvedModality = _modalityFromCurso(d, cursoId) ?? modality;
  final ts = now();
  d.execute(
    'INSERT INTO student (name, email, phone, birth_date, enrollment_date, teacher_id, '
    'teacher_sync_id, level, modality, gender, status, curso_id, curso_sync_id, '
    'level_started_at, sync_id, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      name,
      email,
      phone,
      birthDate,
      enrollmentDate ?? ts.substring(0, 10),
      teacherId,
      teacherSyncId,
      level,
      resolvedModality,
      gender ?? 'Masculino',
      status ?? 'active',
      cursoId,
      cursuSyncId,
      (enrollmentDate ?? ts).substring(0, 10),
      newSyncId(),
      ts,
      ts,
    ],
  );
  final newStudentId = d.lastInsertRowId;
  if (cursoId != null) {
    _recordCursoChange(d, newStudentId, cursoId, now());
  }
  if (teacherId != null) {
    _recordTeacherChange(d, newStudentId, teacherId, ts);
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return newStudentId;
}

Future<void> updateStudent(
  int id, {
  required String name,
  String? email,
  String? phone,
  String? birthDate,
  int? teacherId,
  String? level,
  String? modality,
  String? gender,
  String? status,
  int? cursoId,
  String? enrollmentDate,
}) async {
  final d = await getDb();
  final teacherSyncId = teacherId != null
      ? (d.select('SELECT sync_id FROM users WHERE id = ?', [
              teacherId,
            ]).firstOrNull?['sync_id']
            as String?)
      : null;
  final cursoSyncId = cursoId != null
      ? (d.select('SELECT sync_id FROM curso WHERE id = ?', [cursoId])
          .firstOrNull?['sync_id'] as String?)
      : null;
  final prev = d.select(
    'SELECT curso_id, level, teacher_id FROM student WHERE id = ?',
    [id],
  ).firstOrNull;
  final prevCursoId = prev?['curso_id'] as int?;
  final prevLevel = prev?['level'] as String?;
  final prevTeacherId = prev?['teacher_id'] as int?;
  // La modalidad la define el curso; el estudiante la hereda.
  final resolvedModality = _modalityFromCurso(d, cursoId) ?? modality;
  final ts = now();
  final levelChanged = (level ?? '') != (prevLevel ?? '');
  d.execute(
    'UPDATE student SET name = ?, email = ?, phone = ?, birth_date = ?, '
    'enrollment_date = COALESCE(?, enrollment_date), '
    'teacher_id = ?, teacher_sync_id = ?, level = ?, modality = ?, '
    'gender = ?, status = ?, curso_id = ?, curso_sync_id = ?, '
    'level_started_at = COALESCE(?, level_started_at), updated_at = ? WHERE id = ?',
    [
      name,
      email,
      phone,
      birthDate,
      enrollmentDate,
      teacherId,
      teacherSyncId,
      level,
      resolvedModality,
      gender,
      status,
      cursoId,
      cursoSyncId,
      levelChanged ? ts.substring(0, 10) : null,
      ts,
      id,
    ],
  );
  if (prevCursoId != cursoId) {
    _recordCursoChange(d, id, cursoId, ts);
  }
  if (prevTeacherId != teacherId) {
    _recordTeacherChange(d, id, teacherId, ts);
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

/// Fija el nivel actual de un grupo de estudiantes (lo usan "Fijar nivel" y
/// "Promover" de la pantalla Niveles y Cursos) y reinicia el contador de
/// "toca promover" con la fecha de hoy.
Future<int> setStudentsLevel(List<int> ids, String level) async {
  if (ids.isEmpty) return 0;
  final d = await getDb();
  final ts = now();
  final day = ts.substring(0, 10);
  for (final id in ids) {
    d.execute(
      'UPDATE student SET level = ?, level_started_at = ?, updated_at = ? WHERE id = ?',
      [level, day, ts, id],
    );
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return ids.length;
}

/// Mueve un grupo de estudiantes a otro profesor y deja rastro en el historial.
Future<int> setStudentsTeacher(List<int> ids, int teacherId) async {
  if (ids.isEmpty) return 0;
  final d = await getDb();
  final teacher = d
      .select('SELECT sync_id FROM users WHERE id = ?', [teacherId])
      .firstOrNull;
  if (teacher == null) return 0;
  final teacherSyncId = teacher['sync_id'] as String?;
  final ts = now();
  for (final id in ids) {
    final prev = d
        .select('SELECT teacher_id FROM student WHERE id = ?', [id])
        .firstOrNull?['teacher_id'] as int?;
    d.execute(
      'UPDATE student SET teacher_id = ?, teacher_sync_id = ?, updated_at = ? '
      'WHERE id = ?',
      [teacherId, teacherSyncId, ts, id],
    );
    if (prev != teacherId) {
      _recordTeacherChange(d, id, teacherId, ts);
    }
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return ids.length;
}

Future<void> updateStudentStatus(int id, String status) async {
  final d = await getDb();
  d.execute('UPDATE student SET status = ?, updated_at = ? WHERE id = ?', [
    status,
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteStudent(int id) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM student WHERE id = ?', [id]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['student', syncId, ts],
    );
  }
  for (final table in const [
    'grade',
    'attendance',
    'payment',
    'payment_exemption',
    'student_curso_history',
    'student_teacher_history',
  ]) {
    final children = d.select('SELECT sync_id FROM $table WHERE student_id = ?', [id]);
    for (final child in children) {
      final childSyncId = child['sync_id'] as String?;
      if (childSyncId != null && childSyncId.isNotEmpty) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          [table, childSyncId, ts],
        );
      }
    }
    d.execute('DELETE FROM $table WHERE student_id = ?', [id]);
  }
  d.execute('DELETE FROM student WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> updateStudentsLevelByTeacher(int teacherId, String level) async {
  final d = await getDb();
  d.execute(
    'UPDATE student SET level = ?, updated_at = ? WHERE teacher_id = ?',
    [level, now(), teacherId],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

class StudentsLight {
  final int id;
  final String name;
  final String? phone;
  final String? enrollmentDate;
  final int? teacherId;
  final int? cursoId;
  final String status;
  StudentsLight({
    required this.id,
    required this.name,
    this.phone,
    this.enrollmentDate,
    this.teacherId,
    this.cursoId,
    required this.status,
  });
}

Future<List<StudentsLight>> getStudentsLight() async {
  final d = await getDb();
  return d
      .select(
        'SELECT id, name, phone, enrollment_date, teacher_id, curso_id, status '
        'FROM student ORDER BY name ASC',
      )
      .map(
        (r) => StudentsLight(
          id: r['id'] as int,
          name: r['name'] as String,
          phone: r['phone'] as String?,
          enrollmentDate: r['enrollment_date'] as String?,
          teacherId: r['teacher_id'] as int?,
          cursoId: r['curso_id'] as int?,
          status: r['status'] as String? ?? 'active',
        ),
      )
      .toList();
}

Future<int> countStudentsByTeacher(int teacherId) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT COUNT(*) as cnt FROM student WHERE teacher_id = ? AND deleted_at IS NULL',
    [teacherId],
  );
  return (rows.first['cnt'] as num).toInt();
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: PAYMENTS
// ═══════════════════════════════════════════════════════════════

Future<List<PaymentWithStudent>> getPayments() async {
  final d = await getDb();
  return d
      .select(
        'SELECT p.*, s.name as student_name, s.phone as student_phone '
        'FROM payment p JOIN student s ON s.id = p.student_id '
        'ORDER BY p.year DESC, p.payment_date DESC',
      )
      .map(
        (r) => PaymentWithStudent(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          studentId: r['student_id'] as int,
          studentSyncId: r['student_sync_id'] as String?,
          amount: (r['amount'] as num).toDouble(),
          paymentDate: r['payment_date'] as String,
          paymentMethod: r['payment_method'] as String?,
          concept: r['concept'] as String?,
          status: r['status'] as String?,
          month: r['month'] as String?,
          year: r['year'] as int?,
          discount: (r['discount'] as num?)?.toDouble() ?? 0,
          fine: (r['fine'] as num?)?.toDouble() ?? 0,
          createdAt: r['created_at'] as String?,
          updatedAt: r['updated_at'] as String?,
          deletedAt: r['deleted_at'] as String?,
          whatsappPending: (r['whatsapp_pending'] as num?)?.toInt() ?? 0,
          studentName: r['student_name'] as String,
          studentPhone: r['student_phone'] as String?,
        ),
      )
      .toList();
}

String _normalizePaymentMethod(String method) {
  switch (method.trim().toLowerCase()) {
    case 'cash':
    case 'efectivo':
      return 'cash';
    case 'card':
    case 'tarjeta':
      return 'card';
    case 'transfer':
    case 'transferencia':
      return 'transfer';
    default:
      return 'other';
  }
}

Future<int> createPayment({
  required int studentId,
  required double amount,
  required String date,
  required String method,
  String? concept,
  String? status,
  String? month,
  int? year,
  double discount = 0,
  double fine = 0,
  bool whatsappPending = false,
}) async {
  final d = await getDb();
  final studentSyncId =
      d.select('SELECT sync_id FROM student WHERE id = ?', [
            studentId,
          ]).firstOrNull?['sync_id']
          as String?;
  d.execute(
    'INSERT INTO payment (student_id, student_sync_id, amount, payment_date, '
    'payment_method, concept, status, month, year, discount, fine, sync_id, updated_at, whatsapp_pending) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      studentId,
      studentSyncId,
      amount,
      date,
      _normalizePaymentMethod(method),
      concept,
      status ?? 'completed',
      month,
      year,
      discount,
      fine,
      newSyncId(),
      now(),
      whatsappPending ? 1 : 0,
    ],
  );
  final paymentId = d.lastInsertRowId;
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return paymentId;
}

Future<void> updatePayment(
  int id, {
  required int studentId,
  required double amount,
  required String date,
  required String method,
  String? concept,
  required String status,
  String? month,
  int? year,
  double discount = 0,
  double fine = 0,
}) async {
  final d = await getDb();
  final studentSyncId =
      d.select('SELECT sync_id FROM student WHERE id = ?', [
            studentId,
          ]).firstOrNull?['sync_id']
          as String?;
  d.execute(
    'UPDATE payment SET student_id = ?, student_sync_id = ?, amount = ?, '
    'payment_date = ?, payment_method = ?, concept = ?, status = ?, '
    'month = ?, year = ?, discount = ?, fine = ?, updated_at = ? WHERE id = ?',
    [
      studentId,
      studentSyncId,
      amount,
      date,
      _normalizePaymentMethod(method),
      concept,
      status,
      month,
      year,
      discount,
      fine,
      now(),
      id,
    ],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deletePayment(int id) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM payment WHERE id = ?', [id]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['payment', syncId, ts],
    );
  }
  d.execute('DELETE FROM payment WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<int> countPaymentsByStudent(int studentId) async {
  final d = await getDb();
  final result = d.select(
    'SELECT COUNT(*) as cnt FROM payment WHERE student_id = ?',
    [studentId],
  );
  return (result.firstOrNull?['cnt'] as num?)?.toInt() ?? 0;
}

Future<List<PaymentWithStudent>> getPendingWhatsappPayments() async {
  final d = await getDb();
  return d
      .select(
        'SELECT p.*, s.name as student_name, s.phone as student_phone '
        'FROM payment p JOIN student s ON s.id = p.student_id '
        'WHERE p.whatsapp_pending = 1 ORDER BY p.created_at ASC',
      )
      .map(
        (r) => PaymentWithStudent(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          studentId: r['student_id'] as int,
          studentSyncId: r['student_sync_id'] as String?,
          amount: (r['amount'] as num).toDouble(),
          paymentDate: r['payment_date'] as String,
          paymentMethod: r['payment_method'] as String?,
          concept: r['concept'] as String?,
          status: r['status'] as String?,
          month: r['month'] as String?,
          year: r['year'] as int?,
          discount: (r['discount'] as num?)?.toDouble() ?? 0,
          fine: (r['fine'] as num?)?.toDouble() ?? 0,
          createdAt: r['created_at'] as String?,
          updatedAt: r['updated_at'] as String?,
          deletedAt: r['deleted_at'] as String?,
          whatsappPending: (r['whatsapp_pending'] as num?)?.toInt() ?? 0,
          studentName: r['student_name'] as String,
          studentPhone: r['student_phone'] as String?,
        ),
      )
      .toList();
}

Future<List<List<PaymentWithStudent>>> getPendingWhatsappPaymentsGrouped() async {
  final all = await getPendingWhatsappPayments();
  final groups = <String, List<PaymentWithStudent>>{};
  for (final p in all) {
    final key = '${p.studentId}|${p.paymentDate}';
    groups.putIfAbsent(key, () => []).add(p);
  }
  return groups.values.toList();
}

Future<void> markWhatsappSent(int paymentId) async {
  final d = await getDb();
  d.execute(
    'UPDATE payment SET whatsapp_pending = 0, updated_at = ? WHERE id = ?',
    [now(), paymentId],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> markWhatsappSentBatch(List<int> ids) async {
  if (ids.isEmpty) return;
  final d = await getDb();
  final ts = now();
  final stmt = d.prepare('UPDATE payment SET whatsapp_pending = 0, updated_at = ? WHERE id = ?');
  for (final id in ids) {
    stmt.execute([ts, id]);
  }
  stmt.close();
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> markWhatsappPending(int paymentId) async {
  final d = await getDb();
  d.execute(
    'UPDATE payment SET whatsapp_pending = 1, updated_at = ? WHERE id = ?',
    [now(), paymentId],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<List<String>> getPaidMonths(int studentId, int year) async {
  final d = await getDb();
  final rows = d.select(
    "SELECT month FROM payment WHERE student_id = ? AND year = ? AND status != 'cancelled'",
    [studentId, year],
  );
  return rows.map((r) => r['month'] as String).toList();
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: MONTHLY EXPENSES
// ═══════════════════════════════════════════════════════════════

class MonthlyExpenseRecord {
  final int id;
  final int month;
  final int year;
  final String concept;
  final double amount;
  final String? createdAt;
  MonthlyExpenseRecord({
    required this.id,
    required this.month,
    required this.year,
    required this.concept,
    required this.amount,
    this.createdAt,
  });
}

Future<List<MonthlyExpenseRecord>> getMonthlyExpenses(
  int month,
  int year,
) async {
  final d = await getDb();
  return d
      .select(
        'SELECT * FROM monthly_expense WHERE month = ? AND year = ? ORDER BY created_at ASC',
        [month, year],
      )
      .map(
        (r) => MonthlyExpenseRecord(
          id: r['id'] as int,
          month: r['month'] as int,
          year: r['year'] as int,
          concept: r['concept'] as String,
          amount: (r['amount'] as num).toDouble(),
          createdAt: r['created_at'] as String?,
        ),
      )
      .toList();
}

Future<void> addMonthlyExpense(
  int month,
  int year,
  String concept,
  double amount,
) async {
  final d = await getDb();
  final ts = now();
  d.execute(
    'INSERT INTO monthly_expense '
    '(sync_id, month, year, concept, amount, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    [newSyncId(), month, year, concept, amount, ts, ts],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> updateMonthlyExpense(int id, String concept, double amount) async {
  final d = await getDb();
  d.execute(
    'UPDATE monthly_expense SET concept = ?, amount = ?, updated_at = ? WHERE id = ?',
    [concept, amount, now(), id],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteMonthlyExpense(int id) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM monthly_expense WHERE id = ?', [
    id,
  ]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['monthly_expense', syncId, ts],
    );
  }
  d.execute('DELETE FROM monthly_expense WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: PAYMENT EXEMPTIONS
// ═══════════════════════════════════════════════════════════════

Future<List<String>> getExemptions(int studentId, int year) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT month FROM payment_exemption WHERE student_id = ? AND year = ?',
    [studentId, year],
  );
  return rows.map((r) => r['month'] as String).toList();
}

Future<Map<int, List<String>>> getAllExemptions(int year) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT student_id, month FROM payment_exemption WHERE year = ?',
    [year],
  );
  final map = <int, List<String>>{};
  for (final r in rows) {
    map.putIfAbsent(r['student_id'] as int, () => []).add(r['month'] as String);
  }
  return map;
}

Future<void> addExemption(int studentId, String month, int year) async {
  final d = await getDb();
  final studentSyncId =
      d.select('SELECT sync_id FROM student WHERE id = ?', [
            studentId,
          ]).firstOrNull?['sync_id']
          as String?;
  final existing = d.select(
    'SELECT sync_id FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
    [studentId, month, year],
  );
  if (existing.isNotEmpty) {
    final syncId = (existing.first['sync_id'] as String?)?.trim();
    final finalSyncId = (syncId != null && syncId.isNotEmpty)
        ? syncId
        : newSyncId();
    d.execute(
      'UPDATE payment_exemption SET sync_id = ?, student_sync_id = ?, updated_at = ? '
      'WHERE student_id = ? AND month = ? AND year = ?',
      [finalSyncId, studentSyncId, now(), studentId, month, year],
    );
  } else {
    d.execute(
      'INSERT INTO payment_exemption (sync_id, student_id, student_sync_id, month, year, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [newSyncId(), studentId, studentSyncId, month, year, now()],
    );
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> removeExemption(int studentId, String month, int year) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT sync_id FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
    [studentId, month, year],
  );
  if (rows.isNotEmpty) {
    final syncId = rows.first['sync_id'] as String?;
    if (syncId != null && syncId.isNotEmpty) {
      final ts = now();
      d.execute(
        'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
        ['payment_exemption', syncId, ts],
      );
    }
    d.execute(
      'DELETE FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
      [studentId, month, year],
    );
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}


Future<void> bulkAddExemptions(
  List<int> studentIds,
  List<String> months,
  int year,
) async {
  if (studentIds.isEmpty || months.isEmpty) return;
  final d = await getDb();
  final syncMap = <int, String?>{};
  for (final sid in studentIds) {
    final row = d.select('SELECT sync_id FROM student WHERE id = ?', [
      sid,
    ]).firstOrNull;
    syncMap[sid] = row?['sync_id'] as String?;
  }
  for (final sid in studentIds) {
    for (final month in months) {
      d.execute(
        'INSERT OR IGNORE INTO payment_exemption (sync_id, student_id, student_sync_id, month, year, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [newSyncId(), sid, syncMap[sid], month, year, now()],
      );
    }
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> bulkRemoveExemptions(
  List<int> studentIds,
  List<String> months,
  int year,
) async {
  if (studentIds.isEmpty || months.isEmpty) return;
  final d = await getDb();
  var changed = false;
  for (final sid in studentIds) {
    for (final month in months) {
      final rows = d.select(
        'SELECT sync_id FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
        [sid, month, year],
      );
      if (rows.isEmpty) continue;
      final syncId = (rows.first['sync_id'] as String?)?.trim();
      if (syncId != null && syncId.isNotEmpty) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          ['payment_exemption', syncId, now()],
        );
      }
      d.execute(
        'DELETE FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
        [sid, month, year],
      );
      changed = true;
    }
  }
  if (!changed) return;
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<bool> toggleExemption(int studentId, String month, int year) async {
  final d = await getDb();
  final existing = d.select(
    'SELECT id FROM payment_exemption WHERE student_id = ? AND month = ? AND year = ?',
    [studentId, month, year],
  );
  if (existing.isNotEmpty) {
    await removeExemption(studentId, month, year);
    for (final cb in dataChangeCallbacks) {
    cb();
  }
    return false;
  } else {
    await addExemption(studentId, month, year);
    for (final cb in dataChangeCallbacks) {
    cb();
  }
    return true;
  }
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: ATTENDANCE
// ═══════════════════════════════════════════════════════════════

Future<List<AttendanceRecord>> getAttendanceByDate(String date) async {
  final d = await getDb();
  return d
      .select('SELECT * FROM attendance WHERE date = ?', [date])
      .map(_mapAttendance)
      .toList();
}

Future<List<AttendanceRecord>> getAttendanceByDateRange(
  String from,
  String to,
) async {
  final d = await getDb();
  return d
      .select(
        'SELECT * FROM attendance WHERE date >= ? AND date <= ? ORDER BY date ASC, student_id ASC',
        [from, to],
      )
      .map(_mapAttendance)
      .toList();
}

AttendanceRecord _mapAttendance(Row r) => AttendanceRecord(
  id: r['id'] as int,
  syncId: r['sync_id'] as String?,
  studentId: r['student_id'] as int,
  studentSyncId: r['student_sync_id'] as String?,
  date: r['date'] as String,
  status: r['status'] as String,
  notes: r['notes'] as String?,
  createdAt: r['created_at'] as String?,
  updatedAt: r['updated_at'] as String?,
  deletedAt: r['deleted_at'] as String?,
);

Future<void> upsertAttendance(
  int studentId,
  String date,
  String status, {
  String? notes,
}) async {
  final d = await getDb();
  final existing = d.select(
    'SELECT id FROM attendance WHERE student_id = ? AND date = ?',
    [studentId, date],
  );
  final studentSyncId =
      d.select('SELECT sync_id FROM student WHERE id = ?', [
            studentId,
          ]).firstOrNull?['sync_id']
          as String?;
  if (existing.isNotEmpty) {
    d.execute(
      'UPDATE attendance SET status = ?, notes = ?, student_sync_id = ?, updated_at = ? '
      'WHERE student_id = ? AND date = ?',
      [status, notes, studentSyncId, now(), studentId, date],
    );
  } else {
    d.execute(
      'INSERT INTO attendance (student_id, student_sync_id, date, status, notes, sync_id, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [studentId, studentSyncId, date, status, notes, newSyncId(), now()],
    );
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteAttendance(int studentId, String date) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select(
    'SELECT id, sync_id FROM attendance WHERE student_id = ? AND date = ?',
    [studentId, date],
  );
  if (rows.isEmpty) return;
  final syncId = rows.first['sync_id'] as String?;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['attendance', syncId, ts],
    );
  }
  d.execute('DELETE FROM attendance WHERE student_id = ? AND date = ?', [
    studentId,
    date,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

/// Desde cuántas ausencias se considera que un estudiante necesita
/// seguimiento (se muestra como «En riesgo»).
const int kAbsenceRiskThreshold = 3;

/// Resumen de asistencia por estudiante para un rango de fechas.
class StudentAbsenceStat {
  final int studentId;
  final String name;
  final String? level;
  final int? cursoId;
  final String? cursoName;
  final int absent;
  final int excused;
  final int late;
  final int present;
  final String? lastAbsentDate;

  const StudentAbsenceStat({
    required this.studentId,
    required this.name,
    this.level,
    this.cursoId,
    this.cursoName,
    required this.absent,
    required this.excused,
    required this.late,
    required this.present,
    this.lastAbsentDate,
  });

  int get total => present + absent + excused + late;

  /// Porcentaje de asistencia (presente o tarde) sobre el total registrado.
  double get attendanceRate => total == 0 ? 0 : (present + late) / total;

  bool get isAtRisk => absent >= kAbsenceRiskThreshold;
}

/// Cuenta ausencias, justificadas, tardanzas y presentes por estudiante activo
/// entre [from] y [to] (fechas `YYYY-MM-DD`). Ordenado por más ausencias.
Future<List<StudentAbsenceStat>> getStudentAbsenceStats({
  required String from,
  required String to,
  int? teacherId,
}) async {
  final d = await getDb();
  final whereTeacher = teacherId == null ? '' : 'AND s.teacher_id = ? ';
  final rows = d.select(
    'SELECT s.id, s.name, s.level, s.curso_id, c.name AS curso_name, '
    "SUM(CASE WHEN a.status = 'absent' THEN 1 ELSE 0 END) AS absent_count, "
    "SUM(CASE WHEN a.status = 'excused' THEN 1 ELSE 0 END) AS excused_count, "
    "SUM(CASE WHEN a.status = 'late' THEN 1 ELSE 0 END) AS late_count, "
    "SUM(CASE WHEN a.status = 'present' THEN 1 ELSE 0 END) AS present_count, "
    "MAX(CASE WHEN a.status = 'absent' THEN a.date END) AS last_absent "
    'FROM student s '
    'LEFT JOIN attendance a ON a.student_id = s.id '
    'AND a.deleted_at IS NULL AND a.date >= ? AND a.date <= ? '
    'LEFT JOIN curso c ON c.id = s.curso_id '
    'WHERE s.deleted_at IS NULL AND s.status = \'active\' '
    '$whereTeacher'
    'GROUP BY s.id, s.name, s.level, s.curso_id, c.name '
    'ORDER BY absent_count DESC, s.name ASC',
    [from, to, ?teacherId],
  );
  return rows
      .map(
        (r) => StudentAbsenceStat(
          studentId: (r['id'] as num).toInt(),
          name: (r['name'] as String?) ?? '',
          level: r['level'] as String?,
          cursoId: (r['curso_id'] as num?)?.toInt(),
          cursoName: r['curso_name'] as String?,
          absent: (r['absent_count'] as num?)?.toInt() ?? 0,
          excused: (r['excused_count'] as num?)?.toInt() ?? 0,
          late: (r['late_count'] as num?)?.toInt() ?? 0,
          present: (r['present_count'] as num?)?.toInt() ?? 0,
          lastAbsentDate: r['last_absent'] as String?,
        ),
      )
      .toList();
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: GRADES
// ═══════════════════════════════════════════════════════════════

class GradeRecord {
  final int id;
  final String? syncId;
  final int studentId;
  final String? studentSyncId;
  final String level;
  final double score;
  final double maxScore;
  final String? gradingPeriod;
  final String? comment;
  final String? createdAt;
  final String? updatedAt;
  GradeRecord({
    required this.id,
    this.syncId,
    required this.studentId,
    this.studentSyncId,
    required this.level,
    required this.score,
    this.maxScore = 100,
    this.gradingPeriod,
    this.comment,
    this.createdAt,
    this.updatedAt,
  });
}

Future<List<GradeRecord>> getGradesByStudents(List<int> studentIds) async {
  if (studentIds.isEmpty) return [];
  final d = await getDb();
  final placeholders = studentIds.map((_) => '?').join(',');
  final params = studentIds.map((e) => e as Object).toList();
  return d
      .select(
        'SELECT * FROM grade WHERE student_id IN ($placeholders) ORDER BY student_id, level',
        params,
      )
      .map(
        (r) => GradeRecord(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          studentId: r['student_id'] as int,
          studentSyncId: r['student_sync_id'] as String?,
          level: r['level'] as String,
          score: (r['score'] as num).toDouble(),
          maxScore: (r['max_score'] as num?)?.toDouble() ?? 100,
          gradingPeriod: r['grading_period'] as String?,
          comment: r['comment'] as String?,
          createdAt: r['created_at'] as String?,
          updatedAt: r['updated_at'] as String?,
        ),
      )
      .toList();
}

Future<void> upsertGrade(int studentId, String level, double? score) async {
  final d = await getDb();
  final ts = now();
  final existing = d.select(
    'SELECT id, sync_id FROM grade WHERE student_id = ? AND level = ?',
    [studentId, level],
  );
  if (score == null) {
    if (existing.isNotEmpty) {
      final syncId = existing.first['sync_id'] as String?;
      if (syncId != null && syncId.isNotEmpty) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          ['grade', syncId, ts],
        );
      }
      d.execute('DELETE FROM grade WHERE student_id = ? AND level = ?', [
        studentId,
        level,
      ]);
    }
  } else if (existing.isNotEmpty) {
    final syncId = (existing.first['sync_id'] as String?)?.trim();
    final finalSyncId = (syncId != null && syncId.isNotEmpty)
        ? syncId
        : newSyncId();
    d.execute(
      'UPDATE grade SET score = ?, max_score = 100, sync_id = ?, updated_at = ? WHERE id = ?',
      [score, finalSyncId, ts, existing.first['id'] as int],
    );
  } else {
    final studentSync =
        d.select('SELECT sync_id FROM student WHERE id = ?', [
              studentId,
            ]).firstOrNull?['sync_id']
            as String?;
    d.execute(
      'INSERT INTO grade (student_id, student_sync_id, level, score, max_score, sync_id, updated_at) '
      'VALUES (?, ?, ?, ?, 100, ?, ?)',
      [studentId, studentSync, level, score, newSyncId(), ts],
    );
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: USERS
// ═══════════════════════════════════════════════════════════════

class UserRecord {
  final int id;
  final String? syncId;
  final String name;
  final String? username;
  final String role;
  final String? passwordHash;
  final String? permissions;
  final String? createdAt;
  final String? updatedAt;
  final String? deletedAt;
  UserRecord({
    required this.id,
    this.syncId,
    required this.name,
    this.username,
    required this.role,
    this.passwordHash,
    this.permissions,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });
}

/// Fila de la página unificada «Miembros». `id` es siempre el de `users` y,
/// para un profesor, coincide con `student.teacher_id`.
class MemberRow {
  final int id;
  final String? syncId;
  final String name;
  final String? username;
  final String role;
  final String? permissions;
  final bool isTeacher;
  final String? email;
  final String? phone;
  final String? address;
  final int studentCount;

  const MemberRow({
    required this.id,
    this.syncId,
    required this.name,
    this.username,
    required this.role,
    this.permissions,
    required this.isTeacher,
    this.email,
    this.phone,
    this.address,
    this.studentCount = 0,
  });
}

Future<List<MemberRow>> listMembers() async {
  final d = await getDb();
  return d
      .select(
        'SELECT u.id, u.sync_id, u.name, u.username, u.role, u.permissions, '
        'u.is_teacher, u.email, u.phone, u.address, '
        'COALESCE(s.cnt, 0) AS student_count '
        'FROM users u '
        'LEFT JOIN (SELECT teacher_id, COUNT(*) AS cnt FROM student '
        "  WHERE deleted_at IS NULL AND status = 'active' GROUP BY teacher_id) s "
        'ON s.teacher_id = u.id '
        'WHERE u.deleted_at IS NULL ORDER BY u.name ASC',
      )
      .map(
        (r) => MemberRow(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          name: r['name'] as String,
          username: r['username'] as String?,
          role: r['role'] as String,
          permissions: r['permissions'] as String?,
          isTeacher: (r['is_teacher'] as num?) == 1,
          email: r['email'] as String?,
          phone: r['phone'] as String?,
          address: r['address'] as String?,
          studentCount: (r['student_count'] as num?)?.toInt() ?? 0,
        ),
      )
      .toList();
}

Future<List<UserRecord>> getUsers() async {
  final d = await getDb();
  return d
      .select('SELECT * FROM users WHERE deleted_at IS NULL ORDER BY name ASC')
      .map(
        (r) => UserRecord(
          id: r['id'] as int,
          syncId: r['sync_id'] as String?,
          name: r['name'] as String,
          username: r['username'] as String?,
          role: r['role'] as String,
          passwordHash: r['password_hash'] as String?,
          permissions: r['permissions'] as String?,
          createdAt: r['created_at'] as String?,
          updatedAt: r['updated_at'] as String?,
          deletedAt: r['deleted_at'] as String?,
        ),
      )
      .toList();
}

Future<List<AppUserRow>> listAppUsers() async {
  final d = await getDb();
  return d
      .select(
        'SELECT u.id, u.name, u.username, u.role, u.permissions, '
        'CASE WHEN u.is_teacher = 1 THEN u.name ELSE NULL END AS teacher_name '
        'FROM users u '
        'WHERE u.deleted_at IS NULL ORDER BY u.name ASC',
      )
      .map(
        (r) => AppUserRow(
          id: r['id'] as int,
          name: r['name'] as String,
          username: r['username'] as String?,
          role: r['role'] as String,
          permissions: r['permissions'] as String?,
          teacherName: r['teacher_name'] as String?,
        ),
      )
      .toList();
}

Future<void> createAppUser({
  required String name,
  required String role,
  required String passwordHash,
  String permissions = '["attendance"]',
  String? username,
}) async {
  final d = await getDb();
  final trimmed = name.trim();
  // El usuario es literal; si no se indica, se usa el nombre tal cual.
  final desired = (username == null || username.trim().isEmpty)
      ? trimmed
      : username.trim();
  final resolvedUsername = uniqueUsername(d, desired);
  d.execute(
    'INSERT INTO users (name, username, role, password_hash, permissions, is_teacher, sync_id, updated_at) '
    'VALUES (?, ?, ?, ?, ?, 0, ?, ?)',
    [trimmed, resolvedUsername, role, passwordHash, permissions, newSyncId(), now()],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteAppUser(int id) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM users WHERE id = ?', [id]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['users', syncId, ts],
    );
  }
  d.execute('DELETE FROM users WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> updateAppUserPermissions(int id, String permissions) async {
  final d = await getDb();
  d.execute('UPDATE users SET permissions = ?, updated_at = ? WHERE id = ?', [
    permissions,
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> updateAppUserPassword(int id, String passwordHash) async {
  final d = await getDb();
  d.execute('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?', [
    passwordHash,
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

/// Comprueba la contraseña actual antes de permitir cambiarla.
Future<bool> verifyAppUserPassword(int id, String plainPassword) async {
  if (plainPassword.isEmpty) return false;
  final d = await getDb();
  final rows = d.select(
    'SELECT password_hash FROM users WHERE id = ? AND deleted_at IS NULL LIMIT 1',
    [id],
  );
  if (rows.isEmpty) return false;
  final stored = rows.first['password_hash'] as String? ?? '';
  return stored.isNotEmpty && stored == sha256Hex(plainPassword);
}

// ─────────────────────── PREGUNTAS DE SEGURIDAD ───────────────────────
//
// Se guardan en el setting `security_answers` como
// {"<userId>": {"q": "<pregunta>", "h": "<sha256 de la respuesta>"}}.
// La respuesta se normaliza antes de hashear para que "San José", "san jose"
// y "SAN  JOSE" cuenten como la misma.

const kSecurityQuestions = <String>[
  '¿Cuál es el nombre de tu primera mascota?',
  '¿En qué ciudad naciste?',
  '¿Cuál es el nombre de tu madre?',
  '¿Cómo se llamaba tu primera escuela?',
  '¿Cuál es tu comida favorita?',
  '¿Cuál es tu color favorito?',
  '¿Cuál es el nombre de tu mejor amigo de la infancia?',
];

/// Minúsculas, sin tildes, sin signos y con espacios colapsados.
String normalizeSecurityAnswer(String raw) {
  var s = raw.trim().toLowerCase();
  const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n'};
  accents.forEach((k, v) => s = s.replaceAll(k, v));
  s = s.replaceAll(RegExp(r'''[.,;:!?¡¿"'()\[\]/\\_\-]'''), ' ');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

Future<Map<String, dynamic>> _securityAnswersRaw() async {
  final raw = await getSetting('security_answers');
  if (raw == null || raw.isEmpty) return {};
  try {
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (_) {
    return {};
  }
}

/// Pregunta configurada para un usuario, o null si no tiene.
Future<String?> getSecurityQuestion(int userId) async {
  final all = await _securityAnswersRaw();
  final entry = all['$userId'];
  if (entry is Map && (entry['q'] as String?)?.isNotEmpty == true) {
    return entry['q'] as String;
  }
  return null;
}

Future<void> setSecurityAnswer(int userId, String question, String answer) async {
  final all = await _securityAnswersRaw();
  all['$userId'] = {
    'q': question.trim(),
    'h': sha256Hex(normalizeSecurityAnswer(answer)),
  };
  await setSetting('security_answers', jsonEncode(all));
}

Future<void> clearSecurityAnswer(int userId) async {
  final all = await _securityAnswersRaw();
  all.remove('$userId');
  await setSetting('security_answers', jsonEncode(all));
}

Future<bool> verifySecurityAnswer(int userId, String answer) async {
  final all = await _securityAnswersRaw();
  final entry = all['$userId'];
  if (entry is! Map) return false;
  final stored = entry['h'] as String?;
  if (stored == null || stored.isEmpty) return false;
  return stored == sha256Hex(normalizeSecurityAnswer(answer));
}

Future<void> updateAppUserRole(int id, String role) async {
  final d = await getDb();
  d.execute('UPDATE users SET role = ?, updated_at = ? WHERE id = ?', [
    role,
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> updateAppUser(
  int id, {
  String? name,
  String? username,
  String? passwordHash,
  String? role,
  String? permissions,
}) async {
  final d = await getDb();
  final sets = <String>[];
  final vals = <Object?>[];
  if (name != null) {
    sets.add('name = ?');
    vals.add(name);
  }
  if (username != null) {
    sets.add('username = ?');
    vals.add(username);
  }
  if (passwordHash != null) {
    sets.add('password_hash = ?');
    vals.add(passwordHash);
  }
  if (role != null) {
    sets.add('role = ?');
    vals.add(role);
  }
  if (permissions != null) {
    sets.add('permissions = ?');
    vals.add(permissions);
  }
  sets.add('updated_at = ?');
  final ts = now();
  vals.add(ts);
  vals.add(id);
  d.execute('UPDATE users SET ${sets.join(', ')} WHERE id = ?', vals);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteAppUserByUsername(String username) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select(
    'SELECT sync_id FROM users WHERE username = ?',
    [username],
  );
  for (final row in rows) {
    final syncId = row['sync_id'] as String?;
    if (syncId != null && syncId.isNotEmpty) {
      d.execute(
        'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
        ['users', syncId, ts],
      );
    }
  }
  d.execute('DELETE FROM users WHERE username = ?', [username]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> deleteAppUserByTeacherId(int teacherId) async {
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM users WHERE id = ?', [teacherId]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['users', syncId, ts],
    );
  }
  d.execute('DELETE FROM users WHERE id = ?', [teacherId]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<List<String>> getStaffPermissions() async {
  final v = await getSetting('staff_permissions');
  // El acceso real lo decide `AuthUser.hasPageAccess` (lista cerrada); este
  // valor solo describe las páginas del Staff, nunca Pagos ni Configuración.
  if (v == null) return const ['students', 'attendance', 'grades', 'levels'];
  try {
    return List<String>.from(jsonDecode(v) as List);
  } catch (_) {
    return const ['students', 'attendance', 'grades', 'levels'];
  }
}

Future<void> setStaffPermissions(List<String> perms) async {
  await setSetting('staff_permissions', jsonEncode(perms));
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<String?> getTeacherPermissions(int teacherId) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT permissions FROM users WHERE id = ? LIMIT 1',
    [teacherId],
  );
  return rows.isNotEmpty ? rows.first['permissions'] as String? : null;
}

// ═══════════════════════════════════════════════════════════════
//  CRUD: CURSOS
// ═══════════════════════════════════════════════════════════════

class CursoRecord {
  final int id;
  final String? syncId;
  final String name;
  final String? modality;
  final int? startYear;
  final int? endYear;
  final String? status;
  final String? createdAt;
  final String? updatedAt;
  CursoRecord({
    required this.id,
    this.syncId,
    required this.name,
    this.modality,
    this.startYear,
    this.endYear,
    this.status,
    this.createdAt,
    this.updatedAt,
  });
}

/// Curso activo para una modalidad. Un curso es una generación (año inicio/fin)
/// que incluye todos los niveles; la modalidad es lo que lo identifica.
Future<CursoRecord?> getActiveCursoForModality(String? modality) async {
  if (modality == null || modality.trim().isEmpty) return null;
  final d = await getDb();
  final rows = d.select(
    "SELECT * FROM curso WHERE status = 'active' AND modality IS ? "
    'ORDER BY start_year DESC, created_at DESC LIMIT 1',
    [modality],
  );
  return rows.isEmpty ? null : _mapCurso(rows.first);
}

Future<List<CursoRecord>> getAllCursos() async {
  final d = await getDb();
  return d
      .select('SELECT * FROM curso ORDER BY created_at DESC')
      .map(_mapCurso)
      .toList();
}

CursoRecord _mapCurso(Row r) => CursoRecord(
  id: r['id'] as int,
  syncId: r['sync_id'] as String?,
  name: r['name'] as String,
  modality: r['modality'] as String?,
  startYear: r['start_year'] as int?,
  endYear: r['end_year'] as int?,
  status: r['status'] as String?,
  createdAt: r['created_at'] as String?,
  updatedAt: r['updated_at'] as String?,
);

/// Un curso es único por modalidad y rango de años. Al editar se excluye el
/// propio curso para no contarlo como duplicado.
Future<bool> cursoDuplicado({
  required String? modality,
  required int? startYear,
  required int? endYear,
  int? excludeId,
}) async {
  final d = await getDb();
  final rows = d.select(
    'SELECT id FROM curso WHERE modality IS ? AND start_year IS ? '
    'AND end_year IS ? AND id != ? LIMIT 1',
    [modality, startYear, endYear, excludeId ?? -1],
  );
  return rows.isNotEmpty;
}

/// Curso = generación académica (año inicio/fin + modalidad). No pertenece a un
/// profesor y abarca todos los niveles del catálogo; cada estudiante lleva su nivel.
Future<int> createCurso({
  required String name,
  String? modality,
  int? startYear,
  int? endYear,
}) async {
  final d = await getDb();
  d.execute(
    'INSERT INTO curso (name, modality, start_year, end_year, '
    "status, sync_id, updated_at) VALUES (?, ?, ?, ?, 'active', ?, ?)",
    [name, modality, startYear, endYear, newSyncId(), now()],
  );
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
  return d.lastInsertRowId;
}

Future<void> updateCurso(
  int id, {
  String? name,
  String? modality,
  int? startYear,
  int? endYear,
}) async {
  final d = await getDb();
  final sets = <String>[];
  final vals = <Object?>[];
  if (name != null) {
    sets.add('name = ?');
    vals.add(name);
  }
  if (modality != null) {
    sets.add('modality = ?');
    vals.add(modality);
  }
  if (startYear != null) {
    sets.add('start_year = ?');
    vals.add(startYear);
  }
  if (endYear != null) {
    sets.add('end_year = ?');
    vals.add(endYear);
  }
  sets.add('updated_at = ?');
  vals.add(now());
  vals.add(id);
  d.execute('UPDATE curso SET ${sets.join(', ')} WHERE id = ?', vals);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> setStudentCurso(int studentId, int? cursoId) async {
  final d = await getDb();
  final prev = d
      .select('SELECT curso_id FROM student WHERE id = ?', [studentId])
      .firstOrNull?['curso_id'] as int?;
  final cursoSyncId = cursoId != null
      ? (d.select('SELECT sync_id FROM curso WHERE id = ?', [cursoId])
          .firstOrNull?['sync_id'] as String?)
      : null;
  // La modalidad la define el curso; el estudiante la hereda.
  final modality = _modalityFromCurso(d, cursoId);
  final ts = now();
  d.execute(
    'UPDATE student SET curso_id = ?, curso_sync_id = ?, '
    'modality = COALESCE(?, modality), updated_at = ? WHERE id = ?',
    [cursoId, cursoSyncId, modality, ts, studentId],
  );
  if (prev != cursoId) {
    _recordCursoChange(d, studentId, cursoId, ts);
  }
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

String? _modalityFromCurso(Database d, int? cursoId) {
  if (cursoId == null) return null;
  final m = d
      .select('SELECT modality FROM curso WHERE id = ?', [cursoId])
      .firstOrNull?['modality'] as String?;
  return (m == null || m.isEmpty) ? null : m;
}

void _recordCursoChange(Database d, int studentId, int? newCursoId, String ts) {
  final open = d.select(
    'SELECT id, curso_id FROM student_curso_history '
    'WHERE student_id = ? AND ended_at IS NULL',
    [studentId],
  );
  if (open.isNotEmpty && open.first['curso_id'] == newCursoId) return;
  for (final row in open) {
    d.execute(
      'UPDATE student_curso_history SET ended_at = ?, updated_at = ? WHERE id = ?',
      [ts, ts, row['id']],
    );
  }
  if (newCursoId == null) return;
  final curso = d
      .select('SELECT name, sync_id FROM curso WHERE id = ?', [newCursoId])
      .firstOrNull;
  if (curso == null) return;
  final studentSyncId = d
      .select('SELECT sync_id FROM student WHERE id = ?', [studentId])
      .firstOrNull?['sync_id'] as String?;
  d.execute(
    'INSERT INTO student_curso_history (student_id, student_sync_id, curso_id, '
    'curso_sync_id, curso_name, started_at, sync_id, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      studentId,
      studentSyncId,
      newCursoId,
      curso['sync_id'],
      curso['name'],
      ts,
      newSyncId(),
      ts,
      ts,
    ],
  );
}

class StudentCursoHistoryRecord {
  final int id;
  final String? syncId;
  final int studentId;
  final int? cursoId;
  final String? cursoName;
  final String? startedAt;
  final String? endedAt;

  StudentCursoHistoryRecord({
    required this.id,
    this.syncId,
    required this.studentId,
    this.cursoId,
    this.cursoName,
    this.startedAt,
    this.endedAt,
  });

  bool get isCurrent => endedAt == null;
}

Future<List<StudentCursoHistoryRecord>> getStudentCursoHistory(int studentId) async {
  final d = await getDb();
  return d
      .select(
        'SELECT * FROM student_curso_history WHERE student_id = ? '
        'ORDER BY started_at DESC, id DESC',
        [studentId],
      )
      .map((r) => StudentCursoHistoryRecord(
            id: r['id'] as int,
            syncId: r['sync_id'] as String?,
            studentId: r['student_id'] as int,
            cursoId: r['curso_id'] as int?,
            cursoName: r['curso_name'] as String?,
            startedAt: r['started_at'] as String?,
            endedAt: r['ended_at'] as String?,
          ))
      .toList();
}

class StudentTeacherHistoryRecord {
  final int id;
  final String? syncId;
  final int studentId;
  final int? teacherId;
  final String? teacherName;
  final String? startedAt;
  final String? endedAt;

  StudentTeacherHistoryRecord({
    required this.id,
    this.syncId,
    required this.studentId,
    this.teacherId,
    this.teacherName,
    this.startedAt,
    this.endedAt,
  });

  bool get isCurrent => endedAt == null;
}

Future<List<StudentTeacherHistoryRecord>> getStudentTeacherHistory(int studentId) async {
  final d = await getDb();
  return d
      .select(
        'SELECT * FROM student_teacher_history WHERE student_id = ? '
        'ORDER BY started_at DESC, id DESC',
        [studentId],
      )
      .map((r) => StudentTeacherHistoryRecord(
            id: r['id'] as int,
            syncId: r['sync_id'] as String?,
            studentId: r['student_id'] as int,
            teacherId: r['teacher_id'] as int?,
            teacherName: r['teacher_name'] as String?,
            startedAt: r['started_at'] as String?,
            endedAt: r['ended_at'] as String?,
          ))
      .toList();
}

void _recordTeacherChange(Database d, int studentId, int? newTeacherId, String ts) {
  final open = d.select(
    'SELECT id, teacher_id FROM student_teacher_history '
    'WHERE student_id = ? AND ended_at IS NULL',
    [studentId],
  );
  if (open.isNotEmpty && open.first['teacher_id'] == newTeacherId) return;
  for (final row in open) {
    d.execute(
      'UPDATE student_teacher_history SET ended_at = ?, updated_at = ? WHERE id = ?',
      [ts, ts, row['id']],
    );
  }
  if (newTeacherId == null) return;
  final teacher = d
      .select('SELECT name, sync_id FROM users WHERE id = ?', [newTeacherId])
      .firstOrNull;
  if (teacher == null) return;
  final studentSyncId = d
      .select('SELECT sync_id FROM student WHERE id = ?', [studentId])
      .firstOrNull?['sync_id'] as String?;
  d.execute(
    'INSERT INTO student_teacher_history (student_id, student_sync_id, teacher_id, '
    'teacher_sync_id, teacher_name, started_at, sync_id, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      studentId,
      studentSyncId,
      newTeacherId,
      teacher['sync_id'],
      teacher['name'],
      ts,
      newSyncId(),
      ts,
      ts,
    ],
  );
}

Future<void> closeCurso(int id) async {
  final d = await getDb();
  d.execute("UPDATE curso SET status = 'closed', updated_at = ? WHERE id = ?", [
    now(),
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

Future<void> setCursoActive(int id) async {
  final d = await getDb();
  final ts = now();
  final row = d.select('SELECT modality FROM curso WHERE id = ?', [id]).firstOrNull;
  if (row != null) {
    // Un solo curso activo por modalidad: activar uno cierra los demás.
    d.execute(
      "UPDATE curso SET status = 'closed', updated_at = ? "
      "WHERE status = 'active' AND id != ? AND modality IS ?",
      [ts, id, row['modality']],
    );
  }
  d.execute("UPDATE curso SET status = 'active', updated_at = ? WHERE id = ?", [
    ts,
    id,
  ]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

/// Estudiantes activos matriculados en un curso. Un curso con activos no se
/// puede eliminar: primero hay que moverlos o retirarlos.
Future<int> countActiveStudentsInCurso(int cursoId) async {
  final d = await getDb();
  final result = d.select(
    "SELECT COUNT(*) as cnt FROM student WHERE curso_id = ? AND status = 'active'",
    [cursoId],
  );
  return (result.firstOrNull?['cnt'] as num?)?.toInt() ?? 0;
}

Future<void> deleteCurso(int id) async {
  final activos = await countActiveStudentsInCurso(id);
  if (activos > 0) {
    throw StateError(
      'El curso tiene $activos estudiante(s) activo(s); '
      'muévelos a otro curso o retíralos antes de eliminarlo.',
    );
  }
  final d = await getDb();
  final ts = now();
  final rows = d.select('SELECT sync_id FROM curso WHERE id = ?', [id]);
  final syncId = rows.isNotEmpty ? rows.first['sync_id'] as String? : null;
  if (syncId != null && syncId.isNotEmpty) {
    d.execute(
      'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
      ['curso', syncId, ts],
    );
  }
  d.execute(
    'UPDATE student SET curso_id = NULL, updated_at = ? WHERE curso_id = ?',
    [ts, id],
  );
  d.execute(
    'UPDATE student_curso_history SET ended_at = ?, updated_at = ? WHERE curso_id = ? AND ended_at IS NULL',
    [ts, ts, id],
  );
  d.execute('DELETE FROM curso WHERE id = ?', [id]);
  afterMutation();
  for (final cb in dataChangeCallbacks) {
    cb();
  }
}

