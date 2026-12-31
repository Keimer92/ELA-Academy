import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../database/database.dart';
import 'analytics.dart';

const _storageKey = 'school_tracker_auth';

// ────────────────────────── MODELS ──────────────────────────

class AuthUser {
  final int id;

  /// `users.sync_id`: identificador estable entre equipos.
  final String? syncId;

  /// Identidad visible de la cuenta: `users.username` (el campo «Usuario»).
  /// Si una cuenta vieja no tiene usuario, cae al nombre.
  final String username;
  final String role;
  final int? teacherId;
  final List<String> permissions;

  AuthUser({
    required this.id,
    this.syncId,
    required this.username,
    required this.role,
    this.teacherId,
    this.permissions = const [],
  });

  bool get isAdmin => role == 'Administrador';

  /// Cuenta con rol de profesor (independientemente de si también es admin).
  bool get isTeacher => teacherId != null;

  /// Páginas permitidas para Staff/profesores. Es una lista cerrada: Pagos y
  /// Configuración nunca se conceden a una cuenta Staff, aunque queden permisos
  /// antiguos guardados en la base.
  static const _staffPages = <String>{
    'students',
    'attendance',
    'grades',
    'members',
    'levels',
    'info',
  };

  bool hasPageAccess(String pageKey) {
    if (isAdmin) return true;
    if (pageKey == 'home' || pageKey == '/') return true;
    return _staffPages.contains(pageKey);
  }
}

/// Id del profesor asociado a la cuenta dentro del catálogo de profesores.
/// Se busca por `teacherId` y, si no aparece, por nombre de usuario (cuentas
/// antiguas).
int? resolveOwnTeacherId(AuthUser? user, List<TeacherWithCount> teachers) {
  if (user == null) return null;
  if (user.teacherId != null && teachers.any((t) => t.id == user.teacherId)) {
    return user.teacherId;
  }
  final byName = teachers.where((t) => t.name == user.username);
  return byName.isNotEmpty ? byName.first.id : null;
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

  // El administrador inicial ya no se siembra automáticamente: en un equipo
  // sin usuarios (local y nube vacíos) el login pide sus datos con un modal
  // (ver `createFirstAdmin`).

  // Ensure username = name where null
  try { d.execute('UPDATE users SET username = name WHERE username IS NULL'); } catch (_) {}

  // El admin por defecto nace como "Admin". Si el usuario ya cambió su nombre
  // de acceso pero no el nombre visible, se usa el de acceso para que la barra
  // y el login muestren el nombre real (p. ej. "Alder Sandoval"). También se
  // mueve el avatar que estuviera guardado con la clave vieja.
  try {
    final admin = d.select(
      'SELECT name, username FROM users WHERE sync_id = ? LIMIT 1',
      [kDefaultAdminSyncId],
    );
    if (admin.isNotEmpty) {
      final oldName = (admin.first['name'] as String?)?.trim() ?? '';
      final login = (admin.first['username'] as String?)?.trim() ?? '';
      if (oldName == 'Admin' && login.isNotEmpty && login != 'Admin') {
        final oldAvatar = d.select(
          'SELECT value FROM settings WHERE key = ?',
          ['avatar_${oldName.toLowerCase()}'],
        );
        if (oldAvatar.isNotEmpty) {
          final newKey = 'avatar_${login.toLowerCase()}';
          final exists = d.select('SELECT value FROM settings WHERE key = ?', [newKey]);
          final hasValue = exists.isNotEmpty &&
              ((exists.first['value'] as String?) ?? '').trim().isNotEmpty;
          if (!hasValue) {
            d.execute(
              'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
              [newKey, oldAvatar.first['value'], now()],
            );
          }
        }
        d.execute(
          'UPDATE users SET name = ?, updated_at = ? WHERE sync_id = ?',
          [login, now(), kDefaultAdminSyncId],
        );
      }
    }
  } catch (_) {}

  // Remove orphan 'teacher' user
  try { d.execute("DELETE FROM users WHERE username = 'teacher'"); } catch (_) {}

  // Asegurar la columna is_teacher en bases viejas.
  final cols2 = d.select("PRAGMA table_info(users)")
      .map((r) => r['name'] as String).toList();
  if (!cols2.contains('is_teacher')) {
    try { d.execute('ALTER TABLE users ADD COLUMN is_teacher INTEGER DEFAULT 0'); } catch (_) {}
  }

  // Clean admin permissions
  try {
    d.execute(
      "UPDATE users SET permissions = '[]' WHERE role = 'Administrador' AND (permissions IS NULL OR permissions != '[]')",
    );
  } catch (_) {}

  // Sanear el global de permisos Staff guardado antes de la lista cerrada:
  // los valores antiguos incluían 'students' y ya no deben aparecer.
  try {
    final rows = d.select("SELECT value FROM settings WHERE key = 'staff_permissions'");
    if (rows.isNotEmpty) {
      final old = List<String>.from(jsonDecode(rows.first['value'] as String) as List);
      final clean = old
          .where((p) => const {'students', 'attendance', 'grades', 'levels'}.contains(p))
          .toList();
      d.execute(
        'UPDATE settings SET value = ?, updated_at = ? WHERE key = ?',
        [jsonEncode(clean), now(), 'staff_permissions'],
      );
    }
  } catch (_) {}

  // Deduplicar cuentas por usuario. Se conserva la que tiene contraseña; entre
  // iguales, la más antigua. Esto evita que una cuenta creada por la migración
  // (sin contraseña) tape a la cuenta real del profesor.
  for (final role in ['Staff', 'Administrador']) {
    final users = d.select(
      'SELECT id, username, sync_id, password_hash, is_teacher FROM users '
      'WHERE role = ? ORDER BY id ASC',
      [role],
    );
    final byName = <String, List<Map<String, dynamic>>>{};
    for (final u in users) {
      final username = (u['username'] as String? ?? '').trim().toLowerCase();
      if (username.isEmpty) continue;
      byName.putIfAbsent(username, () => []).add(u);
    }
    for (final group in byName.values) {
      if (group.length < 2) continue;
      group.sort((a, b) {
        final pa = ((a['password_hash'] as String?) ?? '').isNotEmpty ? 0 : 1;
        final pb = ((b['password_hash'] as String?) ?? '').isNotEmpty ? 0 : 1;
        if (pa != pb) return pa.compareTo(pb);
        return (a['id'] as int).compareTo(b['id'] as int);
      });
      final keepId = group.first['id'] as int;
      for (var i = 1; i < group.length; i++) {
        final u = group[i];
        final dupId = u['id'] as int;
        // No dejar estudiantes/cursos apuntando a la cuenta que se elimina.
        d.execute('UPDATE student SET teacher_id = ? WHERE teacher_id = ?', [keepId, dupId]);
        d.execute('UPDATE curso SET teacher_id = ? WHERE teacher_id = ?', [keepId, dupId]);
        if ((u['is_teacher'] as num?) == 1) {
          d.execute('UPDATE users SET is_teacher = 1 WHERE id = ?', [keepId]);
        }
        final syncId = u['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          d.execute(
            'INSERT OR IGNORE INTO sync_deletions (table_name, sync_id, deleted_at) VALUES (?, ?, ?)',
            ['users', syncId, now()],
          );
        }
        d.execute('DELETE FROM users WHERE id = ?', [dupId]);
      }
    }
  }
}

/// Crea el administrador inicial con los datos que el usuario elige en el
/// primer arranque (avatar, nombre, usuario y contraseña).
///
/// Usa el `sync_id` fijo del administrador para que la cuenta conserve su
/// identidad entre dispositivos al sincronizarse. Inicia sesión al terminar.
Future<AuthUser> createFirstAdmin({
  required String name,
  required String username,
  required String password,
}) async {
  final d = await getDb();
  final display = name.trim();
  final loginName = username.trim().isEmpty ? display : username.trim();
  final hash = sha256Hex(password);

  final existing = d.select(
    'SELECT id FROM users WHERE sync_id = ? LIMIT 1',
    [kDefaultAdminSyncId],
  );
  if (existing.isEmpty) {
    d.execute(
      'INSERT INTO users (name, username, role, password_hash, permissions, '
      'sync_id, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [display, loginName, 'Administrador', hash, '[]', kDefaultAdminSyncId, now(), now()],
    );
  } else {
    d.execute(
      'UPDATE users SET name = ?, username = ?, role = ?, password_hash = ?, '
      'permissions = ?, updated_at = ?, deleted_at = NULL WHERE id = ?',
      [display, loginName, 'Administrador', hash, '[]', now(), existing.first['id']],
    );
  }
  afterMutation();
  return login(loginName, password);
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
    'SELECT id, sync_id, name, username, role, password_hash, permissions, is_teacher FROM users '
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
    final loginName = (u['username'] as String?)?.trim();
    await storeAuth(
      u['id'] as int,
      (loginName != null && loginName.isNotEmpty) ? loginName : u['name'] as String,
      u['role'] as String,
    );
  }
  final loginName = (u['username'] as String?)?.trim();
  final role = u['role'] as String;
  // Identificar antes del evento: al cambiar de usuario, la sesión anterior
  // sigue identificada hasta que `authStateProvider` se actualiza.
  await Analytics.setUser(
    id: u['id'] as int,
    syncId: u['sync_id'] as String?,
    username: (loginName != null && loginName.isNotEmpty)
        ? loginName
        : u['name'] as String,
    role: role,
  );
  await Analytics.capture('user_logged_in', {'role': role});
  return AuthUser(
    id: u['id'] as int,
    syncId: u['sync_id'] as String?,
    username: (loginName != null && loginName.isNotEmpty)
        ? loginName
        : u['name'] as String,
    role: role,
    // El profesor es la propia fila de `users`: su id hace de teacher_id para
    // que las pantallas sigan filtrando estudiantes por profesor.
    teacherId: (u['is_teacher'] as num?) == 1 ? u['id'] as int : null,
    permissions: permissions,
  );
}

Future<AuthUser?> checkAuth() async {
  final stored = await getStoredAuth();
  if (stored == null) return null;
  try {
    final d = await getDb();
    final rows = d.select(
      'SELECT id, sync_id, name, username, role, permissions, is_teacher FROM users WHERE id = ? AND deleted_at IS NULL LIMIT 1',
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
    final loginName = (u['username'] as String?)?.trim();
    return AuthUser(
      id: u['id'] as int,
      syncId: u['sync_id'] as String?,
      username: (loginName != null && loginName.isNotEmpty)
          ? loginName
          : u['name'] as String,
      role: u['role'] as String,
      teacherId: (u['is_teacher'] as num?) == 1 ? u['id'] as int : null,
      permissions: permissions,
    );
  } catch (_) {
    await clearStoredAuth();
    return null;
  }
}

Future<void> logout() async {
  await Analytics.capture('user_logged_out');
  await clearStoredAuth();
}
