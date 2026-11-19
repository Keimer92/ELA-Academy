import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';

/// Ensures the database is initialized.
/// UI code imports [database.dart] functions directly.
final databaseProvider = FutureProvider<void>((ref) async {
  await getDb();
  ref.onDispose(() => resetDb());
});
