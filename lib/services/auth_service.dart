import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../database/database.dart';

const _storageKey = 'school_tracker_auth';

// ────────────────────────── MODELS ──────────────────────────

class AuthUser {
  final int id;
  final String username;
  final String role;
  final int? teacherId;
  final List<String> permissions;

  AuthUser({
    required this.id,
    required this.username,
    required this.role,
    this.teacherId,
    this.permissions = const [],
  });

  bool get isAdmin => role == 'Administrador';

  bool hasPageAccess(String pageKey) {
    if (isAdmin) return true;
    // Páginas base de todo usuario Staff. Profesores entra aquí porque el Staff
    // solo puede verse a sí mismo y editar su información y avatar.
    if (pageKey == 'attendance' ||
        pageKey == 'grades' ||
        pageKey == 'students' ||
        pageKey == 'teachers' ||
        pageKey == 'info') {
      return true;
    }
    return permissions.contains(pageKey);
  }
}

// ────────────────────────── STORED AUTH ──────────────────────────

class StoredAuth {
  final int userId;
  final String username;
  final String role;

  StoredAuth({
    required this.userId,
    required this.username,
    required this.role,
  });

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'username': username,
        'role': role,
      };

  static StoredAuth? fromJson(Map<String, dynamic> json) {
    try {
      return StoredAuth(
        userId: json['userId'] as int,
        username: json['username'] as String,
        role: json['role'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

StoredAuth? _cachedStored;

Future<StoredAuth?> getStoredAuth() async {
  if (_cachedStored != null) return _cachedStored;
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_storageKey);
  if (raw != null) {
    try {
      final parsed = StoredAuth.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (parsed != null) {
        _cachedStored = parsed;
        return parsed;
      }
    } catch (_) {}
  }
  return null;
}

Future<void> storeAuth(int userId, String username, String role) async {
  final prefs = await SharedPreferences.getInstance();
  final data = StoredAuth(userId: userId, username: username, role: role);
  await prefs.setString(_storageKey, jsonEncode(data.toJson()));
  _cachedStored = data;
}

Future<void> clearStoredAuth() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_storageKey);
  _cachedStored = null;
}

// ────────────────────────── AUTH FUNCTIONS ──────────────────────────

/// Initializes auth: ensures schema, auto-creates teacher accounts,
/// cleans orphan users, backfills teacher_id.
Future<void> initAuth() async {
  final d = await getDb();

  // Ensure users table columns exist (migrations)
  final cols = d.select("PRAGMA table_info(users)").map((r) => r['name'] as String).toList();
  if (!cols.contains('username')) {
    try { d.execute('ALTER TABLE users ADD COLUMN username TEXT'); } catch (_) {}
  }
  if (!cols.contains('password_hash')) {
    try { d.execute('ALTER TABLE users ADD COLUMN password_hash TEXT'); } catch (_) {}
  }
  if (!cols.contains('permissions')) {
    try { d.execute("ALTER TABLE users ADD COLUMN permissions TEXT DEFAULT '[\"attendance\"]'"); } catch (_) {}
  }
  if (!cols.contains('updated_at')) {
    try { d.execute('ALTER TABLE users ADD COLUMN updated_at TEXT'); } catch (_) {}
  }
  if (!cols.contains('sync_id')) {
    try { d.execute('ALTER TABLE users ADD COLUMN sync_id TEXT'); } catch (_) {}
  }
  if (!cols.contains('teacher_id')) {
    try { d.execute('ALTER TABLE users ADD COLUMN teacher_id INTEGER'); } catch (_) {}
  }

  // Drop legacy access_key column
  try { d.execute('ALTER TABLE users DROP COLUMN access_key'); } catch (_) {}

  // Remove legacy admin-default (tombstone so the server doesn't resurrect it)
  try {
    d.execute(
      "INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) "
      "SELECT 'users', sync_id, ? FROM users WHERE sync_id = 'admin-default'",
      [now()],
    );
    d.execute("DELETE FROM users WHERE sync_id = 'admin-default'");
  } catch (_) {}

  // Ensure default Admin user always exists (fixed UUID, contraseña ela2026).
  // Antes se sembraba con sha256Hex(''); ese hash se sincronizaba y, al volver
  // en un pull, sobrescribía la contraseña real en los demás equipos.
  try {
    d.execute(
      'INSERT OR IGNORE INTO users (name, username, role, password_hash, permissions, sync_id, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      ['Admin', 'Admin', 'Administrador', sha256Hex('ela2026'), '[]', kDefaultAdminSyncId, now()],
    );
  } catch (_) {}

  // Ensure username = name where null
  try { d.execute('UPDATE users SET username = name WHERE username IS NULL'); } catch (_) {}

  // Remove orphan 'teacher' user
  try { d.execute("DELETE FROM users WHERE username = 'teacher'"); } catch (_) {}

  // Auto-create user accounts for teachers without one
  try {
    final rows = d.select(
      'SELECT t.id, t.name, t.sync_id FROM teacher t '
      'LEFT JOIN users u ON (u.username = t.name OR u.teacher_id = t.id) '
      'AND u.deleted_at IS NULL '
      'WHERE t.deleted_at IS NULL AND u.id IS NULL',
    );
    for (final r in rows) {
      final name = r['name'] as String;
      d.execute(
        'INSERT INTO users (name, username, role, password_hash, permissions, '
        'teacher_id, teacher_sync_id, sync_id, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          name,
          uniqueUsername(d, name),
          'Staff',
          sha256Hex(generateRandomPassword()),
          '[]',
          r['id'] as int,
          r['sync_id'] as String?,
          newSyncId(),
          now(),
        ],
      );
    }
  } catch (_) {}

  // Backfill teacher_id for Staff users
  try {
    d.execute(
      "UPDATE users SET teacher_id = (SELECT id FROM teacher WHERE teacher.name = users.username) "
      "WHERE role = 'Staff' AND teacher_id IS NULL",
    );
  } catch (_) {}

  // Clean admin permissions
  try {
    d.execute(
      "UPDATE users SET permissions = '[]' WHERE role = 'Administrador' AND (permissions IS NULL OR permissions != '[]')",
    );
  } catch (_) {}

  // Restore accidentally soft-deleted users with valid teacher_id
  try {
    d.execute(
      "UPDATE users SET deleted_at = NULL, updated_at = ? WHERE deleted_at IS NOT NULL "
      "AND teacher_id IS NOT NULL AND teacher_id IN (SELECT id FROM teacher)",
      [now()],
    );
  } catch (_) {}

  // Clean orphan/duplicate users
  final teacherNames = d.select('SELECT name FROM teacher')
      .map((r) => r['name'] as String).toSet();
  final staffUsers = d.select(
    'SELECT id, username, sync_id, password_hash FROM users WHERE role = \'Staff\'',
  );
  final byUsername = <String, List<Map<String, dynamic>>>{};
  for (final u in staffUsers) {
    final username = u['username'] as String? ?? '';
    byUsername.putIfAbsent(username, () => []).add(u);
  }
  for (final entry in byUsername.entries) {
    final users = entry.value;
    if (users.length > 1) {
      for (var i = 1; i < users.length; i++) {
        final syncId = users[i]['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          d.execute(
            'INSERT INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
            ['users', syncId, now()],
          );
        }
        d.execute('DELETE FROM users WHERE id = ?', [users[i]['id'] as int]);
      }
    } else if (users.length == 1) {
      final u = users.first;
      if (!teacherNames.contains(entry.key) && (u['password_hash'] as String? ?? '') == '') {
        final syncId = u['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          d.execute(
            'INSERT INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
            ['users', syncId, now()],
          );
        }
        d.execute('DELETE FROM users WHERE id = ?', [u['id'] as int]);
      }
    }
  }

  // Clean admin duplicates
  final adminUsers = d.select(
    "SELECT id, username, sync_id FROM users WHERE role = 'Administrador'",
  );
  final adminByName = <String, List<Map<String, dynamic>>>{};
  for (final u in adminUsers) {
    final username = u['username'] as String? ?? '';
    adminByName.putIfAbsent(username, () => []).add(u);
  }
  for (final entry in adminByName.entries) {
    final users = entry.value;
    if (users.length > 1) {
      final ts = now();
      for (var i = 1; i < users.length; i++) {
        final syncId = users[i]['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          d.execute(
            'INSERT INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
            ['users', syncId, ts],
          );
        }
        d.execute('DELETE FROM users WHERE id = ?', [users[i]['id'] as int]);
      }
    }
  }

  // Enforce one user per teacher: remove duplicates, then add the unique index
  try {
    final dupRows = d.select(
      'SELECT id, sync_id FROM users WHERE teacher_id IS NOT NULL '
      'AND id NOT IN (SELECT MIN(id) FROM users WHERE teacher_id IS NOT NULL GROUP BY teacher_id)',
    );
    for (final r in dupRows) {
      final syncId = r['sync_id'] as String?;
      if (syncId != null && syncId.isNotEmpty) {
        d.execute(
          'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
          ['users', syncId, now()],
        );
      }
      d.execute('DELETE FROM users WHERE id = ?', [r['id'] as int]);
    }
    d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_users_teacher_id '
      'ON users(teacher_id) WHERE teacher_id IS NOT NULL',
    );
  } catch (_) {}
}

Future<List<String>> _resolveStaffPermissions(String? raw) async {
  if (raw != null && raw.isNotEmpty) {
    try {
      final list = List<String>.from(jsonDecode(raw) as List);
      if (list.isNotEmpty) return list;
    } catch (_) {}
  }
  return getStaffPermissions();
}

Future<AuthUser> login(String username, String password, {bool remember = true}) async {
  // Una contraseña vacía nunca inicia sesión: antes, una cuenta cuyo hash era
  // el de la cadena vacía (el Admin quedó así al crearse sin contraseña)
  // entraba con solo pulsar el botón.
  if (password.isEmpty) throw Exception('Escribe tu contraseña');
  final d = await getDb();
  final rows = d.select(
    'SELECT id, name, username, role, password_hash, permissions, teacher_id FROM users '
    'WHERE (username = ? OR name = ?) AND deleted_at IS NULL LIMIT 1',
    [username, username],
  );
  if (rows.isEmpty) throw Exception('Usuario no encontrado');
  final u = rows.first;
  final inputHash = sha256Hex(password);
  final storedHash = u['password_hash'] as String? ?? '';
  if (storedHash.isEmpty) {
    throw Exception('La cuenta no tiene contraseña configurada');
  }
  if (storedHash != inputHash) {
    throw Exception('Contraseña incorrecta');
  }
  List<String> permissions = [];
  try {
    permissions = List<String>.from(jsonDecode(u['permissions'] as String? ?? '[]') as List);
  } catch (_) {}
  if (u['role'] as String == 'Staff') {
    permissions = await _resolveStaffPermissions(u['permissions'] as String?);
  }
  if (remember) {
    await storeAuth(u['id'] as int, u['name'] as String, u['role'] as String);
  }
  return AuthUser(
    id: u['id'] as int,
    username: u['name'] as String,
    role: u['role'] as String,
    teacherId: u['teacher_id'] as int?,
    permissions: permissions,
  );
}

Future<AuthUser?> checkAuth() async {
  final stored = await getStoredAuth();
  if (stored == null) return null;
  try {
    final d = await getDb();
    final rows = d.select(
      'SELECT id, name, role, permissions, teacher_id FROM users WHERE id = ? AND deleted_at IS NULL LIMIT 1',
      [stored.userId],
    );
    if (rows.isEmpty) {
      await clearStoredAuth();
      return null;
    }
    final u = rows.first;
    List<String> permissions = [];
    try {
      permissions = List<String>.from(jsonDecode(u['permissions'] as String? ?? '[]') as List);
    } catch (_) {}
    if (u['role'] as String == 'Staff') {
      permissions = await _resolveStaffPermissions(u['permissions'] as String?);
    }
    return AuthUser(
      id: u['id'] as int,
      username: u['name'] as String,
      role: u['role'] as String,
      teacherId: u['teacher_id'] as int?,
      permissions: permissions,
    );
  } catch (_) {
    await clearStoredAuth();
    return null;
  }
}

Future<void> logout() async {
  await clearStoredAuth();
}
