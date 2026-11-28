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

String formatDate(dynamic value) {
  final d = _parse(value);
  if (d == null) return value is String ? value : '';
  final day = d.day.toString().padLeft(2, '0');
  return '$day/${kShortMonths[d.month - 1]}/${d.year}';
}

String formatTime(dynamic value) {
  final d = _parse(value);
  if (d == null) return '';
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  final period = d.hour < 12 ? 'A.M' : 'P.M';
  return '$hour:$minute $period';
}

String formatDateTime(dynamic value, {String separator = ' · '}) {
  final d = _parse(value);
  if (d == null) return value is String ? value : '';
  return '${formatDate(d)}$separator${formatTime(d)}';
}
