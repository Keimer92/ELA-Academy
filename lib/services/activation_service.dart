import '../database/database.dart';

const _activationLocalKey = 'app_activated';
const _masterKey = '0000';

// ────────────────────────── MODELS ──────────────────────────

class ActivationResult {
  final bool activated;
  final String? error;

  ActivationResult({required this.activated, this.error});
}

// ────────────────────────── LOCAL ──────────────────────────

Future<bool> isActivatedLocally() async {
  try {
    final d = await getDb();
    final rows = d.select(
      'SELECT value FROM settings WHERE key = ?', [_activationLocalKey],
    );
    return rows.isNotEmpty && rows.first['value'] as String == '1';
  } catch (_) {
    return false;
  }
}

Future<void> _setActivatedLocally(bool activated) async {
  try {
    final d = await getDb();
    d.execute(
      'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
      [_activationLocalKey, activated ? '1' : '0', now()],
    );
  } catch (_) {}
}

// ────────────────────────── API ──────────────────────────

Future<ActivationResult> checkActivation() async {
  if (await isActivatedLocally()) {
    return ActivationResult(activated: true);
  }
  await _setActivatedLocally(true);
  return ActivationResult(activated: true);
}

Future<bool> activateWithKey(String key) async {
  final valid = key.trim() == _masterKey;
  if (valid) {
    await _setActivatedLocally(true);
  }
  return valid;
}
