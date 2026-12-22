const List<String> kShortMonths = [
  'Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun',
  'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic',
];

DateTime? _parse(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s);
  }
  return null;
}

/// Fecha visible en toda la app: `2/Dic/2026` (día sin cero a la izquierda).
String formatDate(dynamic value) {
  final d = _parse(value);
  if (d == null) return value is String ? value : '';
  return '${d.day}/${kShortMonths[d.month - 1]}/${d.year}';
}

/// Hora visible en toda la app: `3:05 p.m.` / `9:40 a.m.`.
String formatTime(dynamic value) {
  final d = _parse(value);
  if (d == null) return '';
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  final period = d.hour < 12 ? 'a.m.' : 'p.m.';
  return '$hour:$minute $period';
}

String formatDateTime(dynamic value, {String separator = ' · '}) {
  final d = _parse(value);
  if (d == null) return value is String ? value : '';
  return '${formatDate(d)}$separator${formatTime(d)}';
}


/// Fecha y hora exactas: `2/Dic/2026 · 3:05:42 p.m.`.
String formatExactDateTime(dynamic value, {String separator = ' · '}) {
  final d = _parse(value);
  if (d == null) return value is String ? value : '';
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  final second = d.second.toString().padLeft(2, '0');
  final period = d.hour < 12 ? 'a.m.' : 'p.m.';
  return '${formatDate(d)}$separator$hour:$minute:$second $period';
}
