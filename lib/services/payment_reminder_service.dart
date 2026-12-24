import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import 'billing_config.dart';

const List<String> kReminderMonthNames = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

/// Clave en `settings` con los días previos al inicio de mes en que se muestra
/// el aviso de recordatorios (por defecto 10).
const String kReminderDaysBeforeKey = 'reminder_days_before';
const String kReminderLastCheckKey = 'reminder_last_check';

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _reminderSentKey(int studentId) => 'reminder_sent_$studentId';

/// Un mes (pendiente o próximo) incluido en un recordatorio de pago.
class ReminderMonth {
  final String name;
  final int monthIndex;
  final int year;
  final double amount;
  final double fine;
  final bool advance;

  const ReminderMonth({
    required this.name,
    required this.monthIndex,
    required this.year,
    required this.amount,
    required this.fine,
    required this.advance,
  });

  double get total => amount + fine;
  String get label => '$name $year';
}

/// Estudiante al que se le puede enviar un recordatorio de pago.
class PaymentReminderTarget {
  final int studentId;
  final String studentName;
  final String? phone;
  final String? teacherName;
  final List<ReminderMonth> overdue;
  final List<ReminderMonth> advance;

  const PaymentReminderTarget({
    required this.studentId,
    required this.studentName,
    this.phone,
    this.teacherName,
    required this.overdue,
    required this.advance,
  });

  bool get hasOverdue => overdue.isNotEmpty;
  bool get hasAdvance => advance.isNotEmpty;
  bool get hasPhone => phone != null && phone!.trim().isNotEmpty;

  double get overdueTotal =>
      overdue.fold<double>(0, (sum, m) => sum + m.total);
  double get advanceTotal =>
      advance.fold<double>(0, (sum, m) => sum + m.total);
  double get total => overdueTotal + advanceTotal;

  List<ReminderMonth> get months => [...overdue, ...advance];
}

/// Resultado del cálculo de a quién hay que recordarle el pago.
class PaymentReminderPlan {
  final DateTime now;
  final DateTime nextMonth;
  final int daysUntilNextMonth;
  final int daysBefore;
  final List<PaymentReminderTarget> targets;
  final Map<int, String> lastSentDates;

  const PaymentReminderPlan({
    required this.now,
    required this.nextMonth,
    required this.daysUntilNextMonth,
    required this.daysBefore,
    required this.targets,
    required this.lastSentDates,
  });

  String get todayKey => _dateKey(now);
  String get nextMonthName => kReminderMonthNames[nextMonth.month - 1];

  /// Dentro de la ventana previa al cambio de mes.
  bool get isWindow => daysUntilNextMonth <= daysBefore;

  /// El aviso se muestra cuando se acerca el próximo mes y hay estudiantes con
  /// mensualidades pendientes o con el mes próximo por cobrar.
  bool get showAlert => isWindow && targets.isNotEmpty;

  List<PaymentReminderTarget> get overdueTargets =>
      targets.where((t) => t.hasOverdue).toList();
  List<PaymentReminderTarget> get advanceOnlyTargets =>
      targets.where((t) => !t.hasOverdue && t.hasAdvance).toList();

  bool wasRemindedToday(int studentId) =>
      lastSentDates[studentId] == todayKey;

  PaymentReminderTarget? targetFor(int studentId) {
    for (final t in targets) {
      if (t.studentId == studentId) return t;
    }
    return null;
  }
}

double _fineByDay(int day, double finePerWeek) {
  final week = (day / 7).ceil();
  return week <= 2 ? 0 : (week - 2) * finePerWeek;
}

double _fineForMonth(
  int monthIdx,
  int year,
  DateTime now,
  double finePerWeek,
) {
  if (year > now.year || (year == now.year && monthIdx > now.month - 1)) {
    return 0;
  }
  if (year == now.year && monthIdx == now.month - 1) {
    return _fineByDay(now.day, finePerWeek);
  }
  final lastDay = DateTime(year, monthIdx + 2, 0).day;
  return _fineByDay(lastDay + 14, finePerWeek);
}

int _firstBillableIdx(DateTime? enroll, int year) {
  if (enroll == null) return 0;
  if (enroll.year < year) return 0;
  if (enroll.year == year) return enroll.month - 1;
  return 12;
}

/// Calcula, con la misma lógica que la pestaña Pendientes, qué estudiantes
/// tienen meses atrasados y/o el mes próximo por cobrar.
Future<PaymentReminderPlan> buildPaymentReminderPlan({DateTime? nowInput}) async {
  final now = nowInput ?? DateTime.now();
  final d = await getDb();
  final year = now.year;
  final nextMonth = DateTime(now.year, now.month + 1, 1);
  final nextYear = nextMonth.year;
  final nextIdx = nextMonth.month - 1;

  final today = DateTime(now.year, now.month, now.day);
  final daysUntilNext = nextMonth.difference(today).inDays;

  final settings = <String, String>{};
  for (final r in d.select('SELECT key, value FROM settings')) {
    final k = r['key'] as String?;
    final v = r['value'] as String?;
    if (k != null && v != null) settings[k] = v;
  }

  final excluded = BillingConfig.parseExcludedMonths(
    settings[BillingConfig.excludedMonthsKey],
  );
  final overrides = BillingConfig.parsePriceOverrides(
    settings[BillingConfig.priceOverridesKey],
  );
  final basePrice =
      double.tryParse((settings['monthly_price'] ?? '').trim()) ?? 460;
  final finePerWeek =
      double.tryParse((settings['fine_per_week'] ?? '').trim()) ?? 50;
  final daysBefore =
      int.tryParse((settings[kReminderDaysBeforeKey] ?? '').trim()) ?? 10;

  double priceFor(int idx) => overrides[idx] ?? basePrice;

  final paid = <int, Set<String>>{};
  for (final r in d.select(
    "SELECT student_id, month, year FROM payment "
    "WHERE year IN (?, ?) AND status != 'cancelled' AND deleted_at IS NULL",
    [year, nextYear],
  )) {
    final sid = (r['student_id'] as num).toInt();
    final m = r['month'] as String?;
    final y = (r['year'] as num?)?.toInt();
    if (m == null || y == null) continue;
    paid.putIfAbsent(sid, () => <String>{}).add('$y|$m');
  }

  final exempt = <int, Set<String>>{};
  for (final r in d.select(
    'SELECT student_id, month, year FROM payment_exemption WHERE year IN (?, ?)',
    [year, nextYear],
  )) {
    final sid = (r['student_id'] as num).toInt();
    final m = r['month'] as String?;
    final y = (r['year'] as num?)?.toInt();
    if (m == null || y == null) continue;
    exempt.putIfAbsent(sid, () => <String>{}).add('$y|$m');
  }

  final students = d.select(
    'SELECT s.id, s.name, s.phone, s.enrollment_date, u.name AS teacher_name '
    'FROM student s LEFT JOIN users u ON u.id = s.teacher_id '
    "WHERE s.deleted_at IS NULL AND s.status = 'active' "
    'ORDER BY s.name ASC',
  );

  final late = (now.day / 7).ceil() > 2;
  final targets = <PaymentReminderTarget>[];

  for (final row in students) {
    final id = (row['id'] as num).toInt();
    final name = (row['name'] as String?) ?? '';
    final phone = row['phone'] as String?;
    final teacherName = row['teacher_name'] as String?;
    final enroll = DateTime.tryParse((row['enrollment_date'] as String?) ?? '');

    final studentPaid = paid[id] ?? const <String>{};
    final studentExempt = exempt[id] ?? const <String>{};

    // Meses atrasados del año en curso (misma regla que Pagos/Pendientes).
    final overdue = <ReminderMonth>[];
    final first = _firstBillableIdx(enroll, year);
    for (var i = first; i < now.month && i < 12; i++) {
      if (excluded.contains(i)) continue;
      final monthName = kReminderMonthNames[i];
      if (studentExempt.contains('$year|$monthName')) continue;
      if (studentPaid.contains('$year|$monthName')) continue;
      if (i == now.month - 1 && !late) continue;
      overdue.add(ReminderMonth(
        name: monthName,
        monthIndex: i,
        year: year,
        amount: priceFor(i),
        fine: _fineForMonth(i, year, now, finePerWeek),
        advance: false,
      ));
    }

    // Próximo mes (puede ser enero del año siguiente).
    final advance = <ReminderMonth>[];
    if (!excluded.contains(nextIdx)) {
      final nextName = kReminderMonthNames[nextIdx];
      final firstNext = _firstBillableIdx(enroll, nextYear);
      final billableNext = nextIdx >= firstNext && nextIdx < 12;
      final alreadyPaid =
          studentPaid.contains('$nextYear|$nextName') ||
          studentExempt.contains('$nextYear|$nextName');
      if (billableNext && !alreadyPaid) {
        advance.add(ReminderMonth(
          name: nextName,
          monthIndex: nextIdx,
          year: nextYear,
          amount: priceFor(nextIdx),
          fine: 0,
          advance: true,
        ));
      }
    }

    if (overdue.isEmpty && advance.isEmpty) continue;
    targets.add(PaymentReminderTarget(
      studentId: id,
      studentName: name,
      phone: phone,
      teacherName: teacherName,
      overdue: overdue,
      advance: advance,
    ));
  }

  final lastSent = <int, String>{};
  for (final entry in settings.entries) {
    if (!entry.key.startsWith('reminder_sent_')) continue;
    final sid = int.tryParse(entry.key.substring('reminder_sent_'.length));
    if (sid != null) lastSent[sid] = entry.value;
  }

  return PaymentReminderPlan(
    now: now,
    nextMonth: nextMonth,
    daysUntilNextMonth: daysUntilNext,
    daysBefore: daysBefore,
    targets: targets,
    lastSentDates: lastSent,
  );
}

/// Mensaje de WhatsApp para recordar el pago de un estudiante.
String buildPaymentReminderMessage({
  required PaymentReminderTarget target,
  required String schoolName,
}) {
  final b = StringBuffer()
    ..writeln('📢 *$schoolName*')
    ..writeln()
    ..writeln('Hola, ${target.studentName}.');

  if (target.hasOverdue) {
    b
      ..writeln()
      ..writeln('Le recordamos que tiene mensualidades pendientes:');
    for (final m in target.overdue) {
      final fine = m.fine > 0
          ? ' + multa C\$${m.fine.toStringAsFixed(2)}'
          : '';
      b.writeln('• ${m.label}: C\$${m.amount.toStringAsFixed(2)}$fine');
    }
    b
      ..writeln()
      ..writeln('Total pendiente: C\$${target.overdueTotal.toStringAsFixed(2)}');
  }

  if (target.hasAdvance) {
    b.writeln();
    if (!target.hasOverdue) {
      b.writeln('Le recordamos que el pago del próximo mes ya está disponible:');
    } else {
      b.writeln('Próximo mes:');
    }
    for (final m in target.advance) {
      b.writeln('• ${m.label}: C\$${m.amount.toStringAsFixed(2)}');
    }
    if (!target.hasOverdue) {
      b
        ..writeln()
        ..writeln('Total: C\$${target.advanceTotal.toStringAsFixed(2)}');
    }
  }

  b
    ..writeln()
    ..write('Por favor regularice su pago. ¡Gracias!');
  return b.toString();
}

/// Marca que a este estudiante ya se le envió un recordatorio (silencio: no
/// dispara recarga de pantallas porque es metadata de control).
Future<void> markPaymentReminderSent(int studentId, {DateTime? at}) async {
  final d = await getDb();
  d.execute(
    'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
    [
      _reminderSentKey(studentId),
      _dateKey(at ?? DateTime.now()),
      now(),
    ],
  );
}

/// Chequeo automático una vez al día: calcula a quién hay que recordarle y
/// guarda el resultado en `settings` (`reminder_due_ids`, `reminder_due_count`,
/// `reminder_due_alert`, `reminder_last_check`).
Future<void> runDailyPaymentReminderCheck({DateTime? nowInput}) async {
  final current = nowInput ?? DateTime.now();
  final today = _dateKey(current);
  final last = await getSetting(kReminderLastCheckKey);
  if (last == today) return;

  final plan = await buildPaymentReminderPlan(nowInput: current);
  final d = await getDb();
  final ts = now();
  final values = <String, String>{
    kReminderLastCheckKey: today,
    'reminder_due_date': today,
    'reminder_due_count': '${plan.targets.length}',
    'reminder_due_ids': plan.targets.map((t) => t.studentId).join(','),
    'reminder_due_alert': plan.showAlert ? '1' : '0',
  };
  final stmt = d.prepare(
    'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
  );
  values.forEach((k, v) => stmt.execute([k, v, ts]));
  stmt.close();
}

/// Proveedor que ejecuta el chequeo diario al inicializar la base de datos.
final paymentReminderCheckProvider = FutureProvider<void>((ref) async {
  await runDailyPaymentReminderCheck();
});
