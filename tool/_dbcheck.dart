import 'package:sqlite3/sqlite3.dart';

void main(List<String> args) {
  final db = sqlite3.open(args.first);
  final rows = db.select(
      'SELECT id, sync_id, name, username, role, password_hash, teacher_id, deleted_at, updated_at FROM users ORDER BY id');
  for (final r in rows) {
    final h = (r['password_hash'] as String?) ?? '';
    print('id=${r['id']} | sync=${r['sync_id']} | user=${r['username']} | name=${r['name']} | role=${r['role']} | teacher=${r['teacher_id']} | del=${r['deleted_at']} | upd=${r['updated_at']}');
    print('   hash=${h.isEmpty ? "(vacío)" : h}');
  }
  final c = db.select('SELECT * FROM d1_config');
  for (final r in c) {
    print('d1_config: id=${r['id']} pull=${r['pull_cursor']} push=${r['push_cursor']} upd=${r['updated_at']}');
  }
  db.dispose();
}
