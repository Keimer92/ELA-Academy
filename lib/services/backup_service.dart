import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../database/database.dart';

class BackupTable {
  final String name;
  final String target;
  final int rows;
  final String note;

  const BackupTable({
    required this.name,
    required this.target,
    required this.rows,
    required this.note,
  });

  bool get supported => target.isNotEmpty;
}

class BackupInspection {
  final String path;
  final List<BackupTable> tables;

  const BackupInspection({required this.path, required this.tables});

  List<BackupTable> get supportedTables => tables.where((t) => t.supported).toList();
}

class ImportSummary {
  int created = 0;
  int skipped = 0;
  int errors = 0;
  final List<String> messages = [];

  String get summary =>
      '$created importado(s), $skipped omitido(s), $errors error(es)';
}

class BackupService {
  static const nativeTables = [
    'student', 'level', 'modality', 'curso',
    'payment', 'grade', 'attendance', 'payment_exemption', 'users',
  ];

  static const _importOrder = [
    'level', 'modality', 'users', 'curso', 'student',
    'payment', 'payment_exemption', 'grade', 'attendance',
  ];

  static int _orderOf(String table) {
    if (table == 'estudiante') return _importOrder.length + 1;
    final i = _importOrder.indexOf(table);
    return i < 0 ? _importOrder.length : i;
  }

  static Future<Directory> backupsDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'ELA Academy', 'Backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static Future<File> exportBackup() async {
    final dir = await backupsDirectory();
    final now = DateTime.now();
    final name = 'ela_backup_${now.year}${_two(now.month)}${_two(now.day)}'
        '_${_two(now.hour)}${_two(now.minute)}${_two(now.second)}.db';
    final target = p.join(dir.path, name);
    final db = await getDb();
    db.execute("VACUUM INTO '${target.replaceAll("'", "''")}'");
    return File(target);
  }

  static Future<List<File>> listBackups() async {
    final dir = await backupsDirectory();
    final files = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.toLowerCase().endsWith('.db')) {
        files.add(entity);
      }
    }
    files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files;
  }

  static Database _openSource(String path) {
    try {
      return sqlite3.open(path, mode: OpenMode.readOnly);
    } catch (_) {
      return sqlite3.open(path);
    }
  }

  static Future<BackupInspection> inspect(String path) async {
    final db = _openSource(path);
    try {
      final names = db
          .select("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
          .map((r) => r['name'] as String)
          .toList();
      final tables = <BackupTable>[];
      for (final name in names) {
        final rows = db.select('SELECT COUNT(*) AS n FROM "$name"').first['n'] as int;
        if (name == 'estudiante') {
          tables.add(BackupTable(
            name: name,
            target: 'student',
            rows: rows,
            note: 'Estudiantes legacy → student (sin profesor asignado)',
          ));
        } else if (nativeTables.contains(name)) {
          tables.add(BackupTable(
            name: name,
            target: name,
            rows: rows,
            note: 'Se importa tal cual',
          ));
        } else {
          tables.add(BackupTable(name: name, target: '', rows: rows, note: 'Sin equivalente'));
        }
      }
      tables.sort((a, b) {
        if (a.supported != b.supported) return a.supported ? -1 : 1;
        return b.rows.compareTo(a.rows);
      });
      return BackupInspection(path: path, tables: tables);
    } finally {
      db.close();
    }
  }

  static Future<ImportSummary> importTables(String path, Set<String> sourceTables) async {
    final summary = ImportSummary();
    final src = _openSource(path);
    final dst = await getDb();
    final ordered = sourceTables.toList()..sort((a, b) => _orderOf(a).compareTo(_orderOf(b)));
    try {
      for (final table in ordered) {
        try {
          if (table == 'estudiante') {
            await _importLegacyStudents(src, dst, summary);
          } else if (nativeTables.contains(table)) {
            await _importNative(src, dst, table, summary);
          }
        } catch (e) {
          summary.errors++;
          summary.messages.add('$table: $e');
        }
      }
    } finally {
      src.close();
    }
    for (final cb in dataChangeCallbacks) {
      cb();
    }
    return summary;
  }

  static String _normalize(String? value) => (value ?? '').trim().toLowerCase();

  static String _mapGender(String? raw) {
    final v = _normalize(raw);
    if (v.startsWith('f') || v.contains('mujer')) return 'Femenino';
    if (v.startsWith('m') || v.contains('hombre')) return 'Masculino';
    return 'Otro';
  }

  static String _matchLevel(String? gradoName, List<String> localLevels) {
    final raw = (gradoName ?? '').trim();
    if (raw.isEmpty) return '';
    final numMatch = RegExp(r'\d+').firstMatch(raw);
    if (numMatch != null) {
      final n = numMatch.group(0);
      for (final level in localLevels) {
        if (RegExp('(^|\\D)$n(\\D|\$)').hasMatch(level)) return level;
      }
    }
    return raw;
  }

  static Future<void> _importLegacyStudents(Database src, Database dst, ImportSummary summary) async {
    final localLevels = dst.select('SELECT name FROM level').map((r) => r['name'] as String).toList();
    final existing = dst
        .select('SELECT name FROM student')
        .map((r) => _normalize(r['name'] as String?))
        .toSet();

    final retired = <int>{};
    try {
      for (final row in src.select('SELECT estudiante_id FROM estudiante_retirado')) {
        final id = row['estudiante_id'];
        if (id is int) retired.add(id);
      }
    } catch (_) {}

    ResultSet rows;
    try {
      rows = src.select(
        'SELECT e.id, e.nombre, e.codigo, e.sexo, g.nombre AS grado '
        'FROM estudiante e LEFT JOIN grado g ON g.id = e.grado_id',
      );
    } catch (_) {
      rows = src.select('SELECT id, nombre, codigo, sexo, NULL AS grado FROM estudiante');
    }

    for (final row in rows) {
      final name = capitalizeName((row['nombre'] as String? ?? '').trim());
      if (name.isEmpty) {
        summary.errors++;
        summary.messages.add('estudiante: fila sin nombre');
        continue;
      }
      final key = _normalize(name);
      if (existing.contains(key)) {
        summary.skipped++;
        continue;
      }
      existing.add(key);

      final level = _matchLevel(row['grado'] as String?, localLevels);
      final gender = _mapGender(row['sexo'] as String?);
      final status = retired.contains(row['id']) ? 'inactive' : 'active';
      final codigo = (row['codigo'] as String? ?? '').trim();

      dst.execute(
        'INSERT INTO student (name, gender, level, status, notes, sync_id, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          name,
          gender,
          level.isEmpty ? null : level,
          status,
          codigo.isEmpty ? null : 'Código: $codigo',
          newSyncId(),
          now(),
          now(),
        ],
      );
      summary.created++;
    }
  }

  static Set<String> _columns(Database db, String table) {
    return db.select('PRAGMA table_info("$table")').map((r) => r['name'] as String).toSet();
  }

  static int? _lookupId(Database dst, String table, String syncId) {
    if (syncId.isEmpty) return null;
    final rows = dst.select('SELECT id FROM $table WHERE sync_id = ?', [syncId]);
    if (rows.isEmpty) return null;
    return rows.first['id'] as int?;
  }

  static Future<void> _importNative(Database src, Database dst, String table, ImportSummary summary) async {
    final srcCols = _columns(src, table);
    final dstCols = _columns(dst, table);
    if (srcCols.isEmpty) return;

    final cols = srcCols.where(dstCols.contains).where((c) => c != 'id').toList();
    if (cols.isEmpty) return;

    final hasSyncId = cols.contains('sync_id');
    final nameCol = cols.contains('name') ? 'name' : (cols.contains('username') ? 'username' : null);

    final existingSyncIds = <String>{};
    if (hasSyncId) {
      for (final row in dst.select('SELECT sync_id FROM $table')) {
        final v = row['sync_id'];
        if (v is String && v.isNotEmpty) existingSyncIds.add(v);
      }
    }
    final existingNames = <String>{};
    if (nameCol != null) {
      for (final row in dst.select('SELECT $nameCol AS n FROM $table')) {
        existingNames.add(_normalize(row['n'] as String?));
      }
    }

    for (final row in src.select('SELECT * FROM "$table"')) {
      final values = <String, Object?>{};
      for (final c in cols) {
        values[c] = row[c];
      }

      if (hasSyncId) {
        final sid = (values['sync_id'] as String?) ?? '';
        if (sid.isNotEmpty && existingSyncIds.contains(sid)) {
          summary.skipped++;
          continue;
        }
        if (sid.isEmpty) values['sync_id'] = newSyncId();
      }

      if (nameCol != null) {
        final key = _normalize(values[nameCol] as String?);
        if (key.isEmpty) {
          summary.errors++;
          summary.messages.add('$table: fila sin $nameCol');
          continue;
        }
        if (existingNames.contains(key)) {
          summary.skipped++;
          continue;
        }
        existingNames.add(key);
      }

      if (values.containsKey('teacher_sync_id')) {
        // Los profesores viven en `users`: el FK se resuelve contra esa tabla.
        values['teacher_id'] = _lookupId(dst, 'users', (values['teacher_sync_id'] as String?) ?? '');
      }
      if (values.containsKey('curso_sync_id')) {
        values['curso_id'] = _lookupId(dst, 'curso', (values['curso_sync_id'] as String?) ?? '');
      }
      if (values.containsKey('student_sync_id')) {
        final sid = _lookupId(dst, 'student', (values['student_sync_id'] as String?) ?? '');
        if (sid == null && dstCols.contains('student_id')) {
          summary.errors++;
          summary.messages.add('$table: estudiante no encontrado, fila omitida');
          continue;
        }
        values['student_id'] = sid;
      }

      if (values.containsKey('updated_at')) values['updated_at'] = now();

      final keys = values.keys.toList();
      final marks = List.filled(keys.length, '?').join(', ');
      try {
        dst.execute(
          'INSERT INTO $table (${keys.join(', ')}) VALUES ($marks)',
          keys.map((k) => values[k]).toList(),
        );
        if (hasSyncId) {
          final sid = values['sync_id'];
          if (sid is String) existingSyncIds.add(sid);
        }
        summary.created++;
      } catch (e) {
        summary.errors++;
        summary.messages.add('$table: $e');
      }
    }
  }
}
