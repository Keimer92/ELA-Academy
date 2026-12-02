import '../database/database.dart';

const _allTables = [
  'sync_deletions',
  'payment',
  'attendance',
  'student',
  'teacher_legacy_merge_v1',
  'users',
  'settings',
  'modality',
  'level',
  'grade',
  'monthly_expense',
  'payment_exemption',
  'curso',
];

Future<void> factoryReset() async {
  final d = await getDb();
  d.execute('PRAGMA foreign_keys = OFF');
  for (final table in _allTables) {
    try {
      d.execute('DROP TABLE IF EXISTS "$table"');
    } catch (_) {}
  }
  d.execute('PRAGMA foreign_keys = ON');
  await recreateSchema(d);
}