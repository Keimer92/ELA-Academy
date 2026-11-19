import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../../services/whatsapp_provider.dart';
import '../components/confirm_dialog.dart';
import '../components/receipt_template.dart';

extension _FirstOrNull<T> on List<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}

const _months = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

class PaymentsPage extends ConsumerStatefulWidget {
  const PaymentsPage({super.key});

  @override
  ConsumerState<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends ConsumerState<PaymentsPage> {
  String _viewMode = 'grid';
  int _year = DateTime.now().year;
  int? _filterTeacher;
  int? _filterCurso;
  String _query = '';
  int? _selectedStudentId;
  bool _loading = true;

  List<StudentRecord> _activeStudents = [];
  List<TeacherWithCount> _teachers = [];
  List<CursoRecord> _cursos = [];
  List<PaymentWithStudent> _allPayments = [];
  Map<int, List<String>> _exemptions = {};
  Map<String, String> _monthStatusMap = {};

  double _monthlyPrice = 460;
  double _finePerWeek = 50;

  int _delayMonthIdx = DateTime.now().month - 1;
  bool _showDelayedOnly = false;

  // Pending view
  int _pendingFilter = 1;

  // Earnings
  Map<int, List<MonthlyExpenseRecord>> _expensesMap = {};
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  int? _editingPaymentId;

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  void _onSearchChanged(String v) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && _query != v) {
        setState(() {
          _query = v;
          _selectedStudentId = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  // ═══════════════════════════════════════════════════════
  //  DATA LOADING
  // ═══════════════════════════════════════════════════════

  Future<void> _load() async {
    debugPrint('[BULK_LOAD] _load() CALLED');
    setState(() {
      debugPrint('[BULK_LOAD] setState(_loading=true)');
      _loading = true;
    });
    try {
      final results = await Future.wait([
        getAllStudents(),
        getTeachers(),
        getPayments(),
        getAllExemptions(_year),
        getAllCursos(),
        getSetting('monthly_price'),
        getSetting('fine_per_week'),
        loadAllExpenses(),
      ]);
      if (mounted) {
        setState(() {
          _activeStudents = (results[0] as List<StudentRecord>)
              .where((s) => s.status == 'active')
              .toList();
          _teachers = results[1] as List<TeacherWithCount>;
          _allPayments = results[2] as List<PaymentWithStudent>;
          _exemptions = results[3] as Map<int, List<String>>;
          _cursos = results[4] as List<CursoRecord>;
          final priceStr = results[5] as String?;
          if (priceStr != null) _monthlyPrice = double.tryParse(priceStr) ?? 460;
          final fineStr = results[6] as String?;
          if (fineStr != null) _finePerWeek = double.tryParse(fineStr) ?? 50;
          _expensesMap = results[7] as Map<int, List<MonthlyExpenseRecord>>;
          if (_selectedStudentId != null &&
              !_activeStudents.any((s) => s.id == _selectedStudentId)) {
            _selectedStudentId = null;
          }
          _rebuildMonthStatus();
          _loading = false;
          debugPrint('[BULK_LOAD] _load() DONE - setState with data');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          debugPrint('[BULK_LOAD] _load() CATCH');
          _loading = false;
        });
      }
    }
  }

  Future<Map<int, List<MonthlyExpenseRecord>>> loadAllExpenses() async {
    final results = await Future.wait(
      List.generate(12, (i) => getMonthlyExpenses(i + 1, _year)),
    );
    final map = <int, List<MonthlyExpenseRecord>>{};
    for (int i = 0; i < 12; i++) {
      map[i] = results[i];
    }
    return map;
  }

  Future<void> _loadExpensesForMonth(int month) async {
    final exps = await getMonthlyExpenses(month, _year);
    if (mounted) {
      setState(() {
        _expensesMap[month - 1] = exps;
      });
    }
  }

  // ═══════════════════════════════════════════════════════
  //  FILTERS
  // ═══════════════════════════════════════════════════════

  List<StudentRecord> get _filteredStudents {
    var items = _activeStudents;
    if (_filterTeacher != null) {
      items = items.where((s) => s.teacherId == _filterTeacher).toList();
    }
    if (_filterCurso != null) {
      items = items.where((s) => s.cursoId == _filterCurso).toList();
    }
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      items = items.where((s) => s.name.toLowerCase().contains(q)).toList();
    }
    if (_showDelayedOnly) {
      final now = DateTime.now();
      final late = (DateTime.now().day / 7).ceil() > 2;
      items = items.where((s) {
        for (int i = 0; i <= _delayMonthIdx; i++) {
          final st = _monthStatus(s.id, i);
          if (st == 'unpaid') {
            if (i == now.month - 1 && !late) continue;
            return true;
          }
        }
        return false;
      }).toList();
    }
    items.sort((a, b) => a.name.compareTo(b.name));
    return items;
  }

  List<CursoRecord> get _availableCursos {
    if (_filterTeacher != null) {
      return _cursos.where((c) => c.teacherId == _filterTeacher).toList();
    }
    return _cursos;
  }

  List<TeacherWithCount> get _teachersWithStudents {
    return _teachers.where((t) => _activeStudents.any((s) => s.teacherId == t.id)).toList();
  }

  // ═══════════════════════════════════════════════════════
  //  PAYMENT STATUS
  // ═══════════════════════════════════════════════════════

  void _rebuildMonthStatus() {
    final cache = <String, String>{};
    for (final s in _activeStudents) {
      for (int i = 0; i < 12; i++) {
        cache['${s.id}|$i'] = _computeMonthStatus(s.id, i);
      }
    }
    _monthStatusMap = cache;
  }

  String _computeMonthStatus(int studentId, int monthIdx) {
    final month = _months[monthIdx];
    final exempt = _exemptions[studentId] ?? [];
    if (exempt.contains(month)) return 'exempt';
    for (final pay in _allPayments) {
      if (pay.studentId == studentId && pay.month == month && pay.year == _year && pay.status != 'cancelled') {
        return pay.status == 'completed' ? 'paid' : 'pending';
      }
    }
    final now = DateTime.now();
    if (monthIdx > now.month && _year >= now.year) return 'future';
    return 'unpaid';
  }

  String _monthStatus(int studentId, int monthIdx) {
    return _monthStatusMap['$studentId|$monthIdx'] ?? 'unpaid';
  }

  bool _isExempt(int studentId, int monthIdx) {
    final month = _months[monthIdx];
    return (_exemptions[studentId] ?? []).contains(month);
  }

  PaymentWithStudent? _getPayment(int studentId, int monthIdx) {
    final month = _months[monthIdx];
    for (final pay in _allPayments) {
      if (pay.studentId == studentId && pay.month == month && pay.year == _year && pay.status != 'cancelled') {
        return pay;
      }
    }
    return null;
  }

  // ═══════════════════════════════════════════════════════
  //  FINES
  // ═══════════════════════════════════════════════════════

  double _getFineByDay(int day) {
    final week = (day / 7).ceil();
    return week <= 2 ? 0 : (week - 2) * _finePerWeek;
  }

  double _getCurrentFine() {
    return _getFineByDay(DateTime.now().day);
  }

  double _getFineForMonth(int monthIdx, int year) {
    final now = DateTime.now();
    if (year > now.year || (year == now.year && monthIdx > now.month - 1)) return 0;
    if (year == now.year && monthIdx == now.month - 1) return _getCurrentFine();
    final lastDay = DateTime(year, monthIdx + 2, 0).day;
    return _getFineByDay(lastDay + 14);
  }

  double _getMonthFine(int studentId, int monthIdx, int year) {
    final st = _monthStatus(studentId, monthIdx);
    if (st != 'unpaid') return 0;
    return _getFineForMonth(monthIdx, year);
  }

  // ═══════════════════════════════════════════════════════
  //  TOTALS
  // ═══════════════════════════════════════════════════════

  double _getStudentTotal(int studentId) {
    double total = 0;
    for (final pay in _allPayments) {
      if (pay.studentId == studentId && pay.year == _year && pay.status != 'cancelled') {
        total += pay.amount - pay.discount;
      }
    }
    return total;
  }

  double _getStudentFines(int studentId) {
    double total = 0;
    for (final pay in _allPayments) {
      if (pay.studentId == studentId && pay.year == _year && pay.status != 'cancelled') {
        total += pay.fine;
      }
    }
    return total;
  }

  double _sumStudentTotals(List<StudentRecord> students) {
    double total = 0;
    for (final s in students) {
      total += _getStudentTotal(s.id);
    }
    return total;
  }

  double _sumStudentFines(List<StudentRecord> students) {
    double total = 0;
    for (final s in students) {
      total += _getStudentFines(s.id);
    }
    return total;
  }

  int _getUnpaidCount(int studentId) {
    final now = DateTime.now();
    final late = (now.day / 7).ceil() > 2;
    int count = 0;
    for (int i = 0; i <= now.month - 1; i++) {
      if (_monthStatus(studentId, i) == 'unpaid') {
        if (i == now.month - 1 && !late) continue;
        count++;
      }
    }
    return count;
  }

  double _getPendingDebt(int studentId) {
    final count = _getUnpaidCount(studentId);
    double fines = 0;
    for (int i = 0; i <= DateTime.now().month - 1; i++) {
      if (_monthStatus(studentId, i) == 'unpaid') {
        fines += _getFineForMonth(i, _year);
      }
    }
    return (count * _monthlyPrice) + fines;
  }

  // ═══════════════════════════════════════════════════════
  //  EARNINGS COMPUTED
  // ═══════════════════════════════════════════════════════

  List<_EarningsRow> get _earningsData {
    final data = List.generate(12, (_) => _EarningsRow());
    for (final p in _allPayments) {
      if (p.status == 'cancelled' || p.month == null) continue;
      final idx = _months.indexOf(p.month!);
      if (idx < 0) continue;
      if (_filterTeacher != null) {
        final s = _activeStudents.firstWhereOrNull((s) => s.id == p.studentId);
        if (s == null || s.teacherId != _filterTeacher) continue;
      }
      if (_query.isNotEmpty) {
        final s = _activeStudents.firstWhereOrNull((s) => s.id == p.studentId);
        if (s == null || !s.name.toLowerCase().contains(_query.toLowerCase())) continue;
      }
      data[idx].collected += p.amount - p.discount;
      data[idx].fines += p.fine;
      data[idx].paymentCount++;
      data[idx].studentCount++;
    }
    return _months.asMap().entries.map((e) {
      final d = data[e.key];
      final expenses = _getExpensesTotal(e.key);
      final gross = d.collected + d.fines;
      return _EarningsRow(
        month: e.value,
        collected: d.collected,
        fines: d.fines,
        expenses: expenses,
        total: gross,
        net: gross - expenses,
        paymentCount: d.paymentCount,
        studentCount: d.studentCount,
      );
    }).toList();
  }

  double _getExpensesTotal(int monthIdx) {
    final exps = _expensesMap[monthIdx] ?? [];
    return exps.fold(0.0, (s, e) => s + e.amount);
  }

  // ═══════════════════════════════════════════════════════
  //  PAYMENT MODAL
  // ═══════════════════════════════════════════════════════

  Future<void> _openPaymentModal(StudentRecord student, {int? defaultMonthIdx}) async {
    _editingPaymentId = null;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaymentFormDialog(
        isEditing: false,
        studentName: student.name,
        year: _year,
        monthlyPrice: _monthlyPrice,
        months: _months,
        availableMonths: _getUnpaidMonths(student.id),
        defaultMonth: defaultMonthIdx != null ? _months[defaultMonthIdx] : null,
        getFineForMonth: _getFineForMonth,
        onSubmit: (amount, discount, date, method, selectedMonths) async {
          for (final m in selectedMonths) {
            final idx = _months.indexOf(m);
            final fine = _getFineForMonth(idx, _year);
            await createPayment(
              studentId: student.id,
              amount: amount,
              date: date,
              method: method,
              concept: 'Mensualidad - $m $_year',
              month: m,
              year: _year,
              discount: discount,
              fine: fine,
              whatsappPending: true,
            );
          }
          if (mounted) _showSnack('Pago registrado');
          await _load();
        },
      ),
    );
  }

  Future<void> _openEditModal(PaymentWithStudent p) async {
    _editingPaymentId = p.id;
    final student = _activeStudents.firstWhereOrNull((s) => s.id == p.studentId);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaymentFormDialog(
        isEditing: true,
        studentName: student?.name ?? '',
        year: _year,
        monthlyPrice: p.amount,
        editAmount: p.amount,
        editDiscount: p.discount,
        editDate: p.paymentDate.isNotEmpty ? p.paymentDate : _dateString(DateTime.now()),
        editMonth: p.month ?? '',
        months: _months,
        getFineForMonth: _getFineForMonth,
        onSubmit: (amount, discount, date, method, selectedMonths) async {
          final idx = _months.indexOf(p.month ?? '');
          final fine = _getFineForMonth(idx >= 0 ? idx : 0, _year);
          await updatePayment(_editingPaymentId!,
            studentId: p.studentId,
            amount: amount,
            date: date,
            method: method,
            status: 'completed',
            concept: 'Mensualidad - ${p.month ?? ''} $_year',
            month: p.month ?? '',
            year: _year,
            discount: discount,
            fine: fine,
          );
          if (mounted) _showSnack('Pago actualizado');
          await _load();
        },
      ),
    );
  }

  List<String> _getUnpaidMonths(int studentId) {
    final exempt = _exemptions[studentId] ?? [];
    return _months.where((m) {
      final idx = _months.indexOf(m);
      if (!exempt.contains(m)) {
        final pay = _getPayment(studentId, idx);
        if (pay == null) return true;
      }
      return false;
    }).toList();
  }

  String _dateString(DateTime d) {
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }


  // ═══════════════════════════════════════════════════════
  //  EXEMPTIONS
  // ═══════════════════════════════════════════════════════

  Future<void> _handleExemption(int studentId, int monthIdx) async {
    final month = _months[monthIdx];
    final pay = _getPayment(studentId, monthIdx);
    if (pay != null) {
      await deletePayment(pay.id);
    }
    await toggleExemption(studentId, month, _year);
    if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _openBulkExemption() async {
    debugPrint('[BULK_EXEMPTION] _openBulkExemption CALLED');
    final selectedMonths = await showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BulkExemptionDialog(
        months: _months,
        students: _filteredStudents,
        getPayment: _getPayment,
        getExemption: (sId, m) {
          final ex = _exemptions[sId] ?? [];
          return ex.contains(m);
        },
      ),
    );
    debugPrint('[BULK_EXEMPTION] dialog returned: selectedMonths=$selectedMonths');
    if (selectedMonths != null && selectedMonths.isNotEmpty) {
      await _executeBulkExemption(selectedMonths);
    }
    debugPrint('[BULK_EXEMPTION] _openBulkExemption ENDED');
  }

  Future<void> _executeBulkExemption(List<String> selectedMonths) async {
    debugPrint('[BULK_EXEMPTION] _executeBulkExemption START');
    if (selectedMonths.isEmpty) return;
    final students = _filteredStudents;
    if (students.isEmpty) return;

    final conflicts = <_ConflictItem>[];
    for (final s in students) {
      final confMonths = <String>[];
      for (final m in selectedMonths) {
        final pay = _getPayment(s.id, _months.indexOf(m));
        if (pay != null) confMonths.add(m);
      }
      if (confMonths.isNotEmpty) {
        conflicts.add(_ConflictItem(id: s.id, name: s.name, months: confMonths));
      }
    }
    debugPrint('[BULK_EXEMPTION] conflicts found: ${conflicts.length}');

    if (conflicts.isNotEmpty) {
      debugPrint('[BULK_EXEMPTION] showing conflict dialog');
      final override = await _showConflictDialog(conflicts);
      debugPrint('[BULK_EXEMPTION] conflict dialog returned: override=$override');
      if (override != true) return;
      for (final c in conflicts) {
        for (final m in c.months) {
          final pay = _getPayment(c.id, _months.indexOf(m));
          debugPrint('[BULK_EXEMPTION] deleting payment: student=${c.id} month=$m pay=${pay?.id} payMonth=${pay?.month} payStatus=${pay?.status}');
          if (pay != null) {
            await deletePayment(pay.id);
            debugPrint('[BULK_EXEMPTION] deleted OK');
          }
        }
      }
    }

    debugPrint('[BULK_EXEMPTION] calling bulkAddExemptions...');
    await bulkAddExemptions(
      students.map((s) => s.id).toList(),
      selectedMonths,
      _year,
    );
    debugPrint('[BULK_EXEMPTION] bulkAddExemptions done, delaying 150ms before _load');
    if (mounted) {
      await Future.delayed(const Duration(milliseconds: 150));
      debugPrint('[BULK_EXEMPTION] delay done, mounted=$mounted, calling _load');
      if (mounted) _load();
    }
    debugPrint('[BULK_EXEMPTION] _executeBulkExemption ENDED');
  }

  Future<bool?> _showConflictDialog(List<_ConflictItem> conflicts) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pagos existentes detectados'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.warning_amber_rounded, size: 40, color: Colors.orange),
              const SizedBox(height: 12),
              Text(
                '${conflicts.length} estudiante${conflicts.length != 1 ? 's' : ''} tiene '
                '${conflicts.fold(0, (s, c) => s + c.months.length)} pago'
                '${conflicts.fold(0, (s, c) => s + c.months.length) != 1 ? 's' : ''} '
                'registrado${conflicts.fold(0, (s, c) => s + c.months.length) != 1 ? 's' : ''} '
                'en los meses seleccionados.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              ...conflicts.map((c) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                    Text(c.months.join(', '), style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  ],
                ),
              )),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Exonerar de todas formas')),
        ],
      ),
    );
  }

  Future<void> _resendReceipt(PaymentWithStudent p) async {
    final phone = p.studentPhone;
    if (phone == null || phone.trim().isEmpty) return;
    final schoolName = await getSetting('school_name');
    final name = schoolName ?? 'ELA Academy';
    final msg = '📌 *$name*\n\n'
        '✅ *Pago registrado*\n\n'
        'Estudiante: ${p.studentName}\n'
        'Monto: C\$${p.amount.toStringAsFixed(2)}\n'
        'Descuento: C\$${p.discount.toStringAsFixed(2)}\n'
        'Recargo: C\$${p.fine.toStringAsFixed(2)}\n'
        'Total: C\$${(p.amount - p.discount + p.fine).toStringAsFixed(2)}\n'
        'Mes: ${p.month ?? ''}\n'
        'Fecha: ${p.paymentDate}\n\n'
        'Gracias.';
    try {
      final service = ref.read(whatsAppServiceProvider);
      await service.sendMessage(phone, msg);
      if (mounted) _showSnack('Comprobante reenviado a ${p.studentName}');
    } catch (e) {
      if (mounted) _showSnack('Error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════
  //  WHATSAPP PENDING
  // ═══════════════════════════════════════════════════════

  Future<void> _showReceiptDialog(PaymentWithStudent p) async {
    final schoolName = await getSetting('school_name');
    final logoStr = await getSetting('logo');
    final receivedByVal = await getSetting('received_by');
    final name = schoolName ?? 'ELA Academy';
    final receivedBy = receivedByVal ?? 'Alder Sandoval';
    bool sending = false;

    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            contentPadding: EdgeInsets.zero,
            content: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ReceiptTemplate(
                      payment: p,
                      logoBase64: logoStr,
                      schoolName: name,
                      receivedBy: receivedBy,
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        border: Border(
                            top: BorderSide(
                                color: Theme.of(context).dividerColor)),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton(
                            onPressed: () async {
                              setDialogState(() => sending = true);
                              final ok = await ReceiptTemplate.printReceipt(
                                payment: p,
                                logoBase64: logoStr,
                                schoolName: name,
                                receivedBy: receivedBy,
                              );
                              setDialogState(() => sending = false);
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                              }
                              if (mounted) {
                                if (ok) {
                                  _showSnack('Recibo enviado a la impresora');
                                } else {
                                  _showSnack('Error: No se pudo imprimir');
                                }
                              }
                            },
                            child: Text(
                                sending
                                    ? 'Enviando...'
                                    : '\uD83D\uDDD8\uFE0F Imprimir',
                                style: const TextStyle(fontSize: 12)),
                          ),
                          FilledButton(
                            onPressed: sending
                                ? null
                                : () async {
                                    setDialogState(() => sending = true);
                                    await _resendReceipt(p);
                                    setDialogState(() => sending = false);
                                  },
                            style: FilledButton.styleFrom(
                                backgroundColor: Colors.green.shade700),
                            child: Text(
                                sending
                                    ? 'Enviando...'
                                    : '\uD83D\uDCF1 Reenviar WhatsApp',
                                style: const TextStyle(fontSize: 12)),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cerrar',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _deletePaymentFlow(PaymentWithStudent p) async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Eliminar pago',
      message:
          '\u00BFEliminar el pago de ${p.studentName} por ${p.month ?? ''} ${p.year ?? ''}?\n\nMonto: C\$${(p.amount - p.discount + p.fine).toStringAsFixed(2)}',
      confirmText: 'Eliminar',
    );
    if (ok == true) {
      await deletePayment(p.id);
      if (mounted) {
        _showSnack('Pago eliminado');
        _load();
      }
    }
  }

  Future<void> _showMonthActionDialog(StudentRecord student, int monthIdx) async {
    final month = _months[monthIdx];
    final status = _monthStatus(student.id, monthIdx);
    final exempt = _isExempt(student.id, monthIdx);
    final payment = _getPayment(student.id, monthIdx);
    final fine = _getMonthFine(student.id, monthIdx, _year);
    final total = payment != null ? payment.amount - payment.discount + payment.fine : fine;

    String statusLabel;
    IconData statusIcon;
    Color statusColor;
    if (status == 'paid') {
      statusLabel = 'Pagado'; statusIcon = Icons.check_circle; statusColor = Colors.green;
    } else if (status == 'pending') {
      statusLabel = 'Pendiente'; statusIcon = Icons.schedule; statusColor = Colors.orange;
    } else if (exempt) {
      statusLabel = 'Exento'; statusIcon = Icons.block; statusColor = Colors.blue;
    } else if (status == 'future') {
      statusLabel = 'Futuro'; statusIcon = Icons.lock_outline; statusColor = Colors.grey;
    } else {
      statusLabel = 'Impago'; statusIcon = Icons.radio_button_unchecked; statusColor = Colors.red;
    }

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(statusIcon, color: statusColor, size: 20),
            const SizedBox(width: 8),
            Text('$month — $statusLabel', style: const TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(student.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 8),
            if (payment != null) ...[
              Text('Monto: C\$${(payment.amount - payment.discount).toStringAsFixed(2)}', style: const TextStyle(fontSize: 13)),
              if (fine > 0) Text('Multa: C\$${fine.toStringAsFixed(2)}', style: TextStyle(fontSize: 13, color: Colors.orange.shade700)),
              Text('Total: C\$${total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              if (payment.paymentDate.isNotEmpty) Text('Fecha: ${payment.paymentDate}', style: const TextStyle(fontSize: 13)),
            ] else if (!exempt && status != 'future') ...[
              Text('Monto base: C\$${_monthlyPrice.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13)),
              if (fine > 0) Text('Multa estimada: C\$${fine.toStringAsFixed(2)}', style: TextStyle(fontSize: 13, color: Colors.orange.shade700)),
              Text('Total: C\$${total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ],
          ],
        ),
        actions: [
          if (status == 'paid' || status == 'pending') ...[
            FilledButton.icon(
              onPressed: () { Navigator.of(ctx).pop(); _showReceiptDialog(payment!); },
              icon: const Icon(Icons.receipt_long, size: 16),
              label: const Text('Ver recibo', style: TextStyle(fontSize: 12)),
            ),
            OutlinedButton.icon(
              onPressed: () { Navigator.of(ctx).pop(); _openEditModal(payment!); },
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Editar', style: TextStyle(fontSize: 12)),
            ),
            TextButton.icon(
              onPressed: () { Navigator.of(ctx).pop(); _deletePaymentFlow(payment!); },
              icon: Icon(Icons.delete, size: 16, color: Colors.red.shade600),
              label: Text('Eliminar', style: TextStyle(fontSize: 12, color: Colors.red.shade600)),
            ),
          ] else if (exempt) ...[
            FilledButton.icon(
              onPressed: () { Navigator.of(ctx).pop(); _handleExemption(student.id, monthIdx); },
              icon: const Icon(Icons.block, size: 16, color: Colors.orange),
              label: const Text('Quitar exoneración', style: TextStyle(fontSize: 12)),
              style: FilledButton.styleFrom(backgroundColor: Colors.orange.shade100, foregroundColor: Colors.orange.shade800),
            ),
          ] else if (status != 'future') ...[
            FilledButton.icon(
              onPressed: () { Navigator.of(ctx).pop(); _openPaymentModal(student, defaultMonthIdx: monthIdx); },
              icon: const Icon(Icons.payments, size: 16),
              label: const Text('Pagar', style: TextStyle(fontSize: 12)),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await toggleExemption(student.id, month, _year);
                if (mounted) _load();
              },
              icon: const Icon(Icons.block, size: 16),
              label: const Text('Exonerar', style: TextStyle(fontSize: 12)),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cerrar', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  String _expenseConcept = '';
  double _expenseAmount = 0;
  int? _editingExpenseId;

  Future<void> _openExpenseModal(int monthIdx) async {
    _expenseConcept = '';
    _expenseAmount = 0;
    _editingExpenseId = null;
    final conceptCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final expenses = _expensesMap[monthIdx] ?? [];
          final totalExpenses = expenses.fold(0.0, (s, e) => s + e.amount);
          return AlertDialog(
            title: Text('Gastos — ${_months[monthIdx]} $_year'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: conceptCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Concepto', isDense: true,
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          onChanged: (v) => setDialogState(() => _expenseConcept = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: amountCtrl,
                          decoration: const InputDecoration(
                            labelText: 'C\$', isDense: true,
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (v) => setDialogState(() => _expenseAmount = double.tryParse(v) ?? 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _expenseConcept.trim().isEmpty || _expenseAmount <= 0
                            ? null
                            : () async {
                                if (_editingExpenseId != null) {
                                  await updateMonthlyExpense(_editingExpenseId!, _expenseConcept.trim(), _expenseAmount);
                                } else {
                                  await addMonthlyExpense(monthIdx + 1, _year, _expenseConcept.trim(), _expenseAmount);
                                }
                                await _loadExpensesForMonth(monthIdx);
                                _expenseConcept = '';
                                _expenseAmount = 0;
                                _editingExpenseId = null;
                                conceptCtrl.clear();
                                amountCtrl.clear();
                                setDialogState(() {});
                              },
                        child: Text(_editingExpenseId != null ? 'Actualizar' : 'Agregar', style: const TextStyle(fontSize: 12)),
                      ),
                      if (_editingExpenseId != null) ...[
                        const SizedBox(width: 4),
                        TextButton(
                          onPressed: () {
                            conceptCtrl.clear();
                            amountCtrl.clear();
                            setDialogState(() {
                              _editingExpenseId = null;
                              _expenseConcept = '';
                              _expenseAmount = 0;
                            });
                          },
                          child: const Text('Cancelar', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: expenses.isEmpty
                        ? Center(
                            child: Text('Sin gastos registrados este mes',
                                style: TextStyle(color: Theme.of(ctx).colorScheme.onSurface.withAlpha(120), fontSize: 13)))
                        : ListView.builder(
                            itemCount: expenses.length,
                            itemBuilder: (_, i) {
                              final e = expenses[i];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Expanded(child: Text(e.concept, style: const TextStyle(fontSize: 13))),
                                    Text('C\$${e.amount.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      icon: const Icon(Icons.edit, size: 16),
                                      onPressed: () {
                                        conceptCtrl.text = e.concept;
                                        amountCtrl.text = e.amount.toStringAsFixed(2);
                                        setDialogState(() {
                                          _editingExpenseId = e.id;
                                          _expenseConcept = e.concept;
                                          _expenseAmount = e.amount;
                                        });
                                      },
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete, size: 16, color: Colors.red),
                                      onPressed: () async {
                                        final ok = await ConfirmDialog.show(context,
                                          title: 'Eliminar gasto',
                                          message: '¿Eliminar este gasto?',
                                          confirmText: 'Eliminar',
                                        );
                                        if (ok == true) {
                                          await deleteMonthlyExpense(e.id);
                                          await _loadExpensesForMonth(monthIdx);
                                          setDialogState(() {});
                                        }
                                      },
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total gastos:', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text('C\$${totalExpenses.toStringAsFixed(2)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Colors.orange.shade700)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar'),
              ),
            ],
          );
        },
      ),
    );
    conceptCtrl.dispose();
    amountCtrl.dispose();
  }

  // ═══════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    debugPrint('[BULK_BUILD] build() CALLED _loading=$_loading _viewMode=$_viewMode');
    final theme = Theme.of(context);
    final students = _filteredStudents;
    final paymentsTotal = _viewMode == 'grid' ? _sumStudentTotals(students) : 0.0;
    final finesTotal = _viewMode == 'grid' ? _sumStudentFines(students) : 0.0;
    final isMobile = MediaQuery.of(context).size.width < 700;

    return Scaffold(
      appBar: AppBar(
        title: isMobile
            ? Row(
                children: [
                  const Text('Pagos'),
                  const SizedBox(width: 8),
                  Expanded(child: _searchField(theme)),
                ],
              )
            : const Text('Pagos'),
      ),
      body: Column(
        children: [
          _buildToolbar(theme, students.length, paymentsTotal, finesTotal),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _buildContent(theme, students),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(ThemeData theme, int studentCount, double paymentsTotal, double finesTotal) {
    final isMobile = MediaQuery.of(context).size.width < 700;
    final hastaDropdown = _filterDropdown<int>(
      value: _delayMonthIdx,
      label: 'Hasta',
      expanded: isMobile,
      items: _months.asMap().entries
          .where((e) => e.key <= DateTime.now().month - 1)
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))))
          .toList(),
      onChanged: (v) => setState(() => _delayMonthIdx = v!),
    );
    final toggleBtn = IconButton(
      icon: Icon(
        _showDelayedOnly ? Icons.toggle_on : Icons.toggle_off_outlined,
        color: _showDelayedOnly ? theme.colorScheme.primary : null,
        size: 24,
      ),
      tooltip: 'Mostrar solo atrasados',
      onPressed: () => setState(() {
        _showDelayedOnly = !_showDelayedOnly;
        _selectedStudentId = null;
      }),
    );
    final countLabel = Text('👥 $studentCount',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface.withAlpha(180)));
    final exonerarBtn = isMobile
        ? IconButton(
            icon: const Icon(Icons.bolt, size: 20),
            tooltip: 'Exoneración masiva',
            onPressed: _openBulkExemption,
          )
        : OutlinedButton.icon(
            onPressed: _openBulkExemption,
            icon: const Icon(Icons.bolt, size: 16),
            label: const Text('Exonerar meses', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withAlpha(120),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _viewTab('grid', 'Pagos', true),
                        const SizedBox(width: 4),
                        _viewTab('earnings', 'Ganancias', true),
                        const SizedBox(width: 4),
                        _viewTab('pending', 'Pendientes', true),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _yearSelector(),
                    const SizedBox(width: 6),
                    Expanded(child: _filterTeacherDropdown(expanded: true)),
                    const SizedBox(width: 6),
                    Expanded(child: _filterCursoDropdown(expanded: true)),
                  ],
                ),
                if (_viewMode == 'grid') ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: hastaDropdown),
                      toggleBtn,
                      countLabel,
                      exonerarBtn,
                    ],
                  ),
                ],
              ],
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 6, children: [
                _viewTab('grid', 'Pagos', false),
                _viewTab('earnings', 'Ganancias', false),
                _viewTab('pending', 'Pendientes', false),
                SizedBox(width: 180, child: _searchField(theme)),
                _yearSelector(),
                _filterTeacherDropdown(),
                _filterCursoDropdown(),
                if (_viewMode == 'grid') ...[
                  hastaDropdown,
                  toggleBtn,
                  countLabel,
                  const SizedBox(width: 6),
                  _badge(theme, '💳 C\$${paymentsTotal.toStringAsFixed(2)}', 'Total pagos', Colors.green),
                  const SizedBox(width: 4),
                  _badge(theme, '⚠️ C\$${finesTotal.toStringAsFixed(2)}', 'Total multas', Colors.orange),
                  const SizedBox(width: 4),
                  _badge(theme, '📊 C\$${(paymentsTotal + finesTotal).toStringAsFixed(2)}', 'Total general', Colors.blue),
                  const SizedBox(width: 8),
                  exonerarBtn,
                ],
              ]),
            ),
    );
  }

  Widget _badge(ThemeData theme, String text, String tooltip, MaterialColor color) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.shade200),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color.shade700)),
      ),
    );
  }

  Widget _viewTab(String mode, String label, bool isMobile) {
    final active = _viewMode == mode;
    final t = Theme.of(context);
    return InkWell(
      onTap: () => setState(() => _viewMode = mode),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 18, vertical: isMobile ? 6 : 10),
        decoration: BoxDecoration(
          color: active ? t.colorScheme.primaryContainer : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            style: TextStyle(
              fontSize: isMobile ? 12 : null,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? t.colorScheme.primary : null,
            )),
      ),
    );
  }

  Widget _yearSelector() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left, size: 18),
            onPressed: () => setState(() => _year--),
            visualDensity: VisualDensity.compact,
          ),
          Text('$_year', style: const TextStyle(fontWeight: FontWeight.w600)),
          IconButton(
            icon: const Icon(Icons.chevron_right, size: 18),
            onPressed: () => setState(() => _year++),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _searchField(ThemeData theme) {
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Buscar...',
        prefixIcon: const Icon(Icons.search, size: 18),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 16),
                onPressed: () { _searchCtrl.clear(); setState(() => _query = ''); },
              )
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        isDense: true,
      ),
      onChanged: _onSearchChanged,
    );
  }

  Widget _filterDropdown<T>({
    required T? value,
    required String label,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    bool disabled = false,
    bool expanded = false,
  }) {
    final width = expanded ? 165.0 : 140.0;
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          isDense: true,
        ),
        items: [DropdownMenuItem<T>(value: null, child: const Text('Todos', style: TextStyle(fontSize: 13))), ...items],
        onChanged: disabled ? null : onChanged,
      ),
    );
  }

  Widget _filterTeacherDropdown({bool expanded = false}) {
    return _filterDropdown<int>(
      value: _filterTeacher,
      label: 'Profesor',
      expanded: expanded,
      items: _teachersWithStudents.map((t) => DropdownMenuItem(
        value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      )).toList(),
      onChanged: (v) => setState(() {
        _filterTeacher = v;
        _filterCurso = null;
        _selectedStudentId = null;
      }),
    );
  }

  Widget _filterCursoDropdown({bool expanded = false}) {
    return _filterDropdown<int>(
      value: _filterCurso,
      label: 'Curso',
      expanded: expanded,
      items: _availableCursos.map((c) => DropdownMenuItem(
        value: c.id, child: Text(c.name, style: const TextStyle(fontSize: 13)),
      )).toList(),
      onChanged: (v) => setState(() {
        _filterCurso = v;
        _selectedStudentId = null;
      }),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  CONTENT
  // ═══════════════════════════════════════════════════════

  Widget _buildContent(ThemeData theme, List<StudentRecord> students) {
    switch (_viewMode) {
      case 'earnings':
        return _buildEarnings(theme);
      case 'pending':
        return _buildPending(theme);
      default:
        return _buildSplitLayout(theme, students);
    }
  }

  // ═══════════════════════════════════════════════════════
  //  SPLIT LAYOUT
  // ═══════════════════════════════════════════════════════

  Widget _buildStudentListPanel(ThemeData theme, List<StudentRecord> students, {EdgeInsetsGeometry? margin}) {
    return Card(
      margin: margin ?? const EdgeInsets.fromLTRB(24, 0, 8, 24),
      clipBehavior: Clip.antiAlias,
      child: students.isEmpty
          ? const Center(child: Text('Sin estudiantes', style: TextStyle(fontSize: 13)))
          : ListView.builder(
              itemCount: students.length,
              itemBuilder: (_, i) {
                final s = students[i];
                final selected = s.id == _selectedStudentId;
                final unpaid = _getUnpaidCount(s.id);
                final total = _getStudentTotal(s.id);
                return InkWell(
                  onTap: () => setState(() => _selectedStudentId = s.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: selected ? theme.colorScheme.primaryContainer : null,
                      border: Border(bottom: BorderSide(color: theme.dividerColor.withAlpha(60))),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                            color: selected ? theme.colorScheme.primary : theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Center(
                            child: Text(s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: selected ? theme.colorScheme.onPrimary : theme.colorScheme.primary,
                                )),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                              Text(
                                _teachers.firstWhereOrNull((t) => t.id == s.teacherId)?.name ?? '',
                                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(120)),
                              ),
                            ],
                          ),
                        ),
                        if (unpaid > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('$unpaid', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.red.shade700)),
                          ),
                        const SizedBox(width: 6),
                        Text('C\$${total.toStringAsFixed(0)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.green.shade700)),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildSplitLayout(ThemeData theme, List<StudentRecord> students) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final isMobile = constraints.maxWidth < 700;
        if (isMobile) {
          if (_selectedStudentId == null) {
            return _buildStudentListPanel(theme, students, margin: EdgeInsets.zero);
          }
          return _buildStudentDetail(theme, _selectedStudentId!, isMobile: true);
        }
        return Row(
          children: [
            SizedBox(
              width: 320,
              child: _buildStudentListPanel(theme, students),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
                child: _selectedStudentId == null
                    ? Card(
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('👈', style: TextStyle(fontSize: 40, color: theme.colorScheme.onSurface.withAlpha(80))),
                              const SizedBox(height: 12),
                              Text('Selecciona un estudiante', style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(120))),
                            ],
                          ),
                        ),
                      )
                    : _buildStudentDetail(theme, _selectedStudentId!),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStudentDetail(ThemeData theme, int studentId, {bool isMobile = false}) {
    final student = _activeStudents.firstWhereOrNull((s) => s.id == studentId);
    if (student == null) return const SizedBox();
    final teacherName = _teachers.firstWhereOrNull((t) => t.id == student.teacherId)?.name ?? '';
    final totalPaid = _getStudentTotal(studentId);
    final totalFines = _getStudentFines(studentId);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Student header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withAlpha(60),
              border: Border(bottom: BorderSide(color: theme.dividerColor.withAlpha(80))),
            ),
            child: Row(
              children: [
                if (isMobile)
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _selectedStudentId = null),
                    tooltip: 'Volver a lista',
                  ),
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Center(
                    child: Text(student.name.isNotEmpty ? student.name[0].toUpperCase() : '?',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: theme.colorScheme.onPrimary)),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(student.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      if (teacherName.isNotEmpty)
                        Text(teacherName, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150))),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('C\$${totalPaid.toStringAsFixed(2)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Colors.green.shade700)),
                    if (totalFines > 0)
                      Text('Multas: C\$${totalFines.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: Colors.orange.shade700)),
                  ],
                ),
              ],
            ),
          ),
          // Month grid
          Expanded(
            child: SingleChildScrollView(
              child: DataTable(
                showCheckboxColumn: false,
                columnSpacing: 4,
                headingRowHeight: 40,
                dataRowMinHeight: 40,
                dataRowMaxHeight: 40,
                columns: const [
                  DataColumn(label: SizedBox(width: 70, child: Text('Mes', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 10)))),
                  DataColumn(label: SizedBox(width: 48, child: Text('Estado', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 10)))),
                  DataColumn(label: SizedBox(width: 55, child: Text('Monto', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 10)))),
                  DataColumn(label: SizedBox(width: 55, child: Text('Multa', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 10)))),
                  DataColumn(label: SizedBox(width: 55, child: Text('Total', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 10)))),
                ],
                rows: List.generate(12, (i) {
                  final month = _months[i];
                  final status = _monthStatus(studentId, i);
                  final exempt = _isExempt(studentId, i);
                  final payment = _getPayment(studentId, i);
                  final fine = _getMonthFine(studentId, i, _year);
                  final total = payment != null ? payment.amount - payment.discount + payment.fine : fine;

                  Color statusColor;
                  IconData statusIcon;
                  String statusLabel;
                  if (status == 'paid') {
                    statusColor = Colors.green;
                    statusIcon = Icons.check_circle;
                    statusLabel = 'Pagado';
                  } else if (status == 'pending') {
                    statusColor = Colors.orange;
                    statusIcon = Icons.schedule;
                    statusLabel = 'Pendiente';
                  } else if (exempt) {
                    statusColor = Colors.blue;
                    statusIcon = Icons.block;
                    statusLabel = 'Exento';
                  } else if (status == 'future') {
                    statusColor = Colors.grey.shade300;
                    statusIcon = Icons.lock_outline;
                    statusLabel = 'Futuro';
                  } else {
                    statusColor = Colors.red.shade300;
                    statusIcon = Icons.radio_button_unchecked;
                    statusLabel = 'Impago';
                  }

                  return DataRow(
                    onSelectChanged: (_) => _showMonthActionDialog(student, i),
                    cells: [
                      DataCell(Text(month, style: const TextStyle(fontSize: 11))),
                      DataCell(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, size: 14, color: statusColor),
                          const SizedBox(width: 4),
                          Text(statusLabel, style: TextStyle(fontSize: 10, color: statusColor)),
                        ],
                      )),
                      DataCell(Text(
                        payment != null ? 'C\$${(payment.amount - payment.discount).toStringAsFixed(0)}' : '—',
                        style: const TextStyle(fontSize: 11),
                      )),
                      DataCell(Text(
                        fine > 0 ? 'C\$${fine.toStringAsFixed(0)}' : '—',
                        style: TextStyle(fontSize: 11, color: fine > 0 ? Colors.orange.shade700 : null),
                      )),
                      DataCell(Text(
                        total > 0 ? 'C\$${total.toStringAsFixed(0)}' : '—',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                            color: status == 'paid' ? Colors.green.shade700 : null),
                      )),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  EARNINGS VIEW
  // ═══════════════════════════════════════════════════════

  Widget _buildEarnings(ThemeData theme) {
    final data = _earningsData;
    final totals = _EarningsRow(
      collected: data.fold(0.0, (s, r) => s + r.collected),
      fines: data.fold(0.0, (s, r) => s + r.fines),
      expenses: data.fold(0.0, (s, r) => s + r.expenses),
      total: data.fold(0.0, (s, r) => s + r.total),
      net: data.fold(0.0, (s, r) => s + r.net),
      paymentCount: data.fold(0, (s, r) => s + r.paymentCount),
    );
    final maxCollected = data.fold(1.0, (s, r) => r.collected > s ? r.collected : s);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          // Summary cards
          LayoutBuilder(
            builder: (_, constraints) {
              final isMobile = constraints.maxWidth < 600;
              if (isMobile) {
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(width: (constraints.maxWidth - 12) / 2, child: _earningsCard(theme, 'Total Pagos', 'C\$${totals.collected.toStringAsFixed(2)}', Icons.payments, Colors.green)),
                    SizedBox(width: (constraints.maxWidth - 12) / 2, child: _earningsCard(theme, 'Total Multas', 'C\$${totals.fines.toStringAsFixed(2)}', Icons.warning_amber, Colors.orange)),
                    SizedBox(width: (constraints.maxWidth - 12) / 2, child: _earningsCard(theme, 'Total General', 'C\$${totals.total.toStringAsFixed(2)}', Icons.account_balance_wallet, Colors.indigo)),
                    SizedBox(width: (constraints.maxWidth - 12) / 2, child: _earningsCard(theme, 'Gastos', 'C\$${totals.expenses.toStringAsFixed(2)}', Icons.shopping_cart, Colors.red)),
                    SizedBox(width: (constraints.maxWidth - 12) / 2, child: _earningsCard(theme, 'Ganancia Neta', 'C\$${totals.net.toStringAsFixed(2)}', Icons.trending_up, totals.net >= 0 ? Colors.green : Colors.red)),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: _earningsCard(theme, 'Total Pagos', 'C\$${totals.collected.toStringAsFixed(2)}', Icons.payments, Colors.green)),
                  const SizedBox(width: 12),
                  Expanded(child: _earningsCard(theme, 'Total Multas', 'C\$${totals.fines.toStringAsFixed(2)}', Icons.warning_amber, Colors.orange)),
                  const SizedBox(width: 12),
                  Expanded(child: _earningsCard(theme, 'Total General', 'C\$${totals.total.toStringAsFixed(2)}', Icons.account_balance_wallet, Colors.indigo)),
                  const SizedBox(width: 12),
                  Expanded(child: _earningsCard(theme, 'Gastos', 'C\$${totals.expenses.toStringAsFixed(2)}', Icons.shopping_cart, Colors.red)),
                  const SizedBox(width: 12),
                  Expanded(child: _earningsCard(theme, 'Ganancia Neta', 'C\$${totals.net.toStringAsFixed(2)}', Icons.trending_up, totals.net >= 0 ? Colors.green : Colors.red)),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          // Monthly table
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text('Detalle mensual', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.colorScheme.onSurface)),
                ),
                SingleChildScrollView(
                  child: DataTable(
                    showCheckboxColumn: false,
                    columnSpacing: 8,
                    headingRowHeight: 40,
                    dataRowMinHeight: 44,
                    columns: const [
                      DataColumn(label: SizedBox(width: 90, child: Text('Mes', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 160, child: Text('Recaudado', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 70, child: Text('Multas', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 70, child: Text('Gastos', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 80, child: Text('Total', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 80, child: Text('Neto', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                      DataColumn(label: SizedBox(width: 50, child: Text('Pagos', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                    ],
                    rows: data.asMap().entries.map((entry) {
                      final i = entry.key;
                      final r = entry.value;
                      final hasExpenses = r.expenses > 0;
                      return DataRow(
                        onSelectChanged: (_) => _openExpenseModal(i),
                        cells: [
                          DataCell(Row(
                            children: [
                              Text(r.month, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              if (hasExpenses) ...[
                                const SizedBox(width: 4),
                                Text('💸', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(120))),
                              ],
                            ],
                          )),
                          DataCell(_barCell(theme, r.collected, maxCollected)),
                          DataCell(Text(r.fines > 0 ? 'C\$${r.fines.toStringAsFixed(0)}' : '—', style: const TextStyle(fontSize: 11))),
                          DataCell(Text(r.expenses > 0 ? 'C\$${r.expenses.toStringAsFixed(0)}' : '—', style: TextStyle(fontSize: 11, color: Colors.orange.shade700))),
                          DataCell(Text(r.total > 0 ? 'C\$${r.total.toStringAsFixed(0)}' : '—', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.green.shade700))),
                          DataCell(Text(r.total > 0 ? 'C\$${r.net.toStringAsFixed(0)}' : '—', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: r.net >= 0 ? Colors.green.shade700 : Colors.red.shade700))),
                          DataCell(Text('${r.paymentCount}', style: const TextStyle(fontSize: 11))),
                        ],
                      );
                    }).toList(),
                  ),
                ),
                // Footer
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
                    border: Border(top: BorderSide(color: theme.dividerColor)),
                  ),
                  child: Row(
                    children: [
                      Text('Rec: ', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text('C\$${totals.collected.toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      const Text('  |  ', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      Text('Multas: ', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text('C\$${totals.fines.toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      const Text('  |  ', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      Text('Gastos: ', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text('C\$${totals.expenses.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.orange.shade700)),
                      const Text('  |  ', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      Text('Neto: ', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text('C\$${totals.net.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: totals.net >= 0 ? Colors.green.shade700 : Colors.red.shade700)),
                      const Spacer(),
                      Text('${totals.paymentCount} pago${totals.paymentCount != 1 ? 's' : ''}',
                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(180))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barCell(ThemeData theme, double value, double maxValue) {
    final pct = maxValue > 0 ? (value / maxValue) * 100 : 0.0;
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        children: [
          FractionallySizedBox(
            widthFactor: (pct / 100).clamp(0.01, 1.0),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [theme.colorScheme.primary.withAlpha(180), theme.colorScheme.primary],
                ),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
          if (value > 0)
            Positioned(
              left: 8, top: 0, bottom: 0,
              child: Center(
                child: Text('C\$${value.toStringAsFixed(0)}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _earningsCard(ThemeData theme, String label, String value, IconData icon, MaterialColor color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: color.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color.shade600, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color.shade700)),
                  ),
                  Text(label, style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurface.withAlpha(140))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  PENDING VIEW
  // ═══════════════════════════════════════════════════════

  Widget _buildPending(ThemeData theme) {
    final pendingStudents = _activeStudents.where((s) {
      if (_filterTeacher != null && s.teacherId != _filterTeacher) return false;
      if (_filterCurso != null && s.cursoId != _filterCurso) return false;
      if (_query.isNotEmpty && !s.name.toLowerCase().contains(_query.toLowerCase())) return false;
      final count = _getUnpaidCount(s.id);
      if (_pendingFilter == 4) return count > 3;
      return count == _pendingFilter;
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Filter tabs
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _pendingTab('1 mes', 1),
                const SizedBox(width: 4),
                _pendingTab('2 meses', 2),
                const SizedBox(width: 4),
                _pendingTab('3 meses', 3),
                const SizedBox(width: 4),
                _pendingTab('+3 meses', 4),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('👥 ${pendingStudents.length} estudiante${pendingStudents.length != 1 ? 's' : ''}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface.withAlpha(180))),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Table
          Expanded(
            child: pendingStudents.isEmpty
                ? Card(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle, size: 48, color: Colors.green),
                          const SizedBox(height: 12),
                          Text('No hay estudiantes con este nivel de retraso',
                              style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(120))),
                        ],
                      ),
                    ),
                  )
                : Card(
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      child: DataTable(
                        showCheckboxColumn: false,
                        columnSpacing: 16,
                        headingRowHeight: 44,
                        dataRowMinHeight: 48,
                        columns: const [
                          DataColumn(label: SizedBox(width: 30, child: Text('#', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                          DataColumn(label: SizedBox(width: 180, child: Text('Estudiante', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                          DataColumn(label: SizedBox(width: 120, child: Text('Profesor', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                          DataColumn(label: SizedBox(width: 70, child: Text('Atraso', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                          DataColumn(label: SizedBox(width: 100, child: Text('Adeudado', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                          DataColumn(label: SizedBox(width: 80, child: Text('Acción', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11)))),
                        ],
                        rows: pendingStudents.asMap().entries.map((entry) {
                          final i = entry.key;
                          final s = entry.value;
                          final unpaid = _getUnpaidCount(s.id);
                          final debt = _getPendingDebt(s.id);
                          return DataRow(
                            cells: [
                              DataCell(Text('${i + 1}', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(120)))),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 32, height: 32,
                                    decoration: BoxDecoration(
                                      color: Colors.red.shade50,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Center(
                                      child: Text(s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Colors.red.shade700)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                ],
                              )),
                              DataCell(Text(
                                _teachers.firstWhereOrNull((t) => t.id == s.teacherId)?.name ?? '—',
                                style: const TextStyle(fontSize: 12),
                              )),
                              DataCell(Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text('$unpaid mes${unpaid != 1 ? 'es' : ''}',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.red.shade700)),
                              )),
                              DataCell(Text('C\$${debt.toStringAsFixed(2)}',
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Colors.red.shade700))),
                              DataCell(
                                FilledButton.tonal(
                                  onPressed: () => _openPaymentModal(s),
                                  child: const Text('Pagar', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _pendingTab(String label, int filter) {
    final active = _pendingFilter == filter;
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => setState(() => _pendingFilter = filter),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: active ? theme.colorScheme.primaryContainer : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? theme.colorScheme.primary : theme.colorScheme.onSurface.withAlpha(180),
            )),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  SUPPORTING CLASSES
// ═══════════════════════════════════════════════════════════

class _PaymentFormDialog extends StatefulWidget {
  final bool isEditing;
  final String studentName;
  final int year;
  final double monthlyPrice;
  final List<String> months;
  final List<String> availableMonths;
  final String? defaultMonth;
  final double Function(int monthIdx, int year) getFineForMonth;
  final Future<void> Function(double amount, double discount, String date, String method, List<String> selectedMonths) onSubmit;
  final double? editAmount;
  final double? editDiscount;
  final String? editDate;
  final String? editMonth;

  const _PaymentFormDialog({
    required this.isEditing,
    required this.studentName,
    required this.year,
    required this.monthlyPrice,
    required this.months,
    required this.getFineForMonth,
    required this.onSubmit,
    this.availableMonths = const [],
    this.defaultMonth,
    this.editAmount,
    this.editDiscount,
    this.editDate,
    this.editMonth,
  });

  @override
  State<_PaymentFormDialog> createState() => _PaymentFormDialogState();
}

class _PaymentFormDialogState extends State<_PaymentFormDialog> {
  double _amount = 0;
  double _discount = 0;
  String _date = '';
  List<String> _selectedMonths = [];
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _amount = widget.editAmount ?? widget.monthlyPrice;
    _discount = widget.editDiscount ?? 0;
    _date = widget.editDate ?? '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    if (!widget.isEditing && widget.defaultMonth != null && widget.availableMonths.contains(widget.defaultMonth)) {
      _selectedMonths = [widget.defaultMonth!];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.isEditing;
    final monthCount = _selectedMonths.length;
    final perMonthFine = monthCount > 0
        ? widget.getFineForMonth(widget.months.indexOf(_selectedMonths[0]), widget.year)
        : 0;
    final totalFine = isEditing
        ? widget.getFineForMonth(widget.months.indexOf(widget.editMonth ?? ''), widget.year)
        : _selectedMonths.fold(0.0, (sum, m) => sum + widget.getFineForMonth(widget.months.indexOf(m), widget.year));
    final totalAmount = isEditing
        ? _amount - _discount + totalFine
        : (_amount * monthCount) - _discount + totalFine;

    return AlertDialog(
      title: Text(isEditing ? 'Editar Pago' : 'Nuevo Pago'),
      content: Form(
        key: GlobalKey<FormState>(),
        child: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Estudiante: ${widget.studentName}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 4),
                Text('Año: ${widget.year}', style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface.withAlpha(150))),
                const SizedBox(height: 16),
                if (!isEditing && widget.availableMonths.isNotEmpty) ...[
                  Text('Meses a pagar (${widget.availableMonths.length} disponible${widget.availableMonths.length != 1 ? 's' : ''})',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: widget.availableMonths.map((m) {
                      final checked = _selectedMonths.contains(m);
                      return InkWell(
                        onTap: () => setState(() {
                          if (checked) { _selectedMonths.remove(m); } else { _selectedMonths.add(m); }
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: checked ? theme.colorScheme.primaryContainer : null,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: checked ? theme.colorScheme.primary : theme.dividerColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(checked ? Icons.check_box : Icons.check_box_outline_blank, size: 16,
                                  color: checked ? theme.colorScheme.primary : null),
                              const SizedBox(width: 4),
                              Text(m, style: TextStyle(fontSize: 12, fontWeight: checked ? FontWeight.w600 : FontWeight.w400)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: _amount.toStringAsFixed(2),
                        decoration: const InputDecoration(
                          labelText: 'Monto Base (C\$)',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (v) => setState(() => _amount = double.tryParse(v) ?? 0),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        initialValue: _discount.toStringAsFixed(2),
                        decoration: const InputDecoration(
                          labelText: 'Descuento (C\$)',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (v) => setState(() => _discount = double.tryParse(v) ?? 0),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!isEditing && monthCount > 0) ...[
                  Row(
                    children: [
                      Text('Multa (C\$/mes): ', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text(perMonthFine > 0 ? 'C\$${perMonthFine.toStringAsFixed(2)}' : '—',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: perMonthFine > 0 ? Colors.orange.shade700 : null)),
                      const SizedBox(width: 24),
                      Text('Total multa: ', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(180))),
                      Text(totalFine > 0 ? 'C\$${totalFine.toStringAsFixed(2)}' : '—',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: totalFine > 0 ? Colors.orange.shade700 : null)),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withAlpha(60),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total a pagar:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      Text('C\$${totalAmount.toStringAsFixed(2)}',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: theme.colorScheme.primary)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: _date,
                        decoration: const InputDecoration(
                          labelText: 'Fecha',
                          isDense: true,
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.calendar_today, size: 16),
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        readOnly: true,
                        onTap: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                            firstDate: DateTime(widget.year - 1),
                            lastDate: DateTime(widget.year + 1),
                          );
                          if (d != null) setState(() => _date = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _submitting
              ? null
              : () async {
                  setState(() => _submitting = true);
                  await widget.onSubmit(_amount, _discount, _date, 'Efectivo', _selectedMonths);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: Text(
            _submitting
                ? 'Guardando...'
                : isEditing
                    ? 'Guardar Cambios'
                    : monthCount > 1
                        ? 'Registrar ($monthCount meses)'
                        : 'Registrar Pago',
          ),
        ),
      ],
    );
  }
}

class _BulkExemptionDialog extends StatefulWidget {
  final List<String> months;
  final List<StudentRecord> students;
  final PaymentWithStudent? Function(int studentId, int monthIdx) getPayment;
  final bool Function(int studentId, String month) getExemption;

  const _BulkExemptionDialog({
    required this.months,
    required this.students,
    required this.getPayment,
    required this.getExemption,
  });

  @override
  State<_BulkExemptionDialog> createState() => _BulkExemptionDialogState();
}

class _BulkExemptionDialogState extends State<_BulkExemptionDialog> {
  List<String> _selectedMonths = [];

  bool get _allSelected => _selectedMonths.length == widget.months.length;

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selectedMonths = [];
      } else {
        _selectedMonths = List.from(widget.months);
      }
    });
  }

  void _toggleMonth(String m) {
    setState(() {
      if (_selectedMonths.contains(m)) {
        _selectedMonths.remove(m);
      } else {
        _selectedMonths.add(m);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.students.length * _selectedMonths.length;

    return AlertDialog(
      title: const Text('Exoneración Masiva'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${widget.students.length} estudiante${widget.students.length != 1 ? 's' : ''}',
                style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface.withAlpha(150))),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Meses a exonerar:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const Spacer(),
                InkWell(
                  onTap: _toggleAll,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _allSelected ? Icons.check_box : Icons.check_box_outline_blank,
                        size: 16,
                        color: _allSelected ? theme.colorScheme.primary : null,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _allSelected ? 'Deseleccionar todos' : 'Seleccionar todos',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.primary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              children: List.generate(4, (row) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: List.generate(3, (col) {
                    final idx = row * 3 + col;
                    if (idx >= widget.months.length) return const Spacer();
                    final m = widget.months[idx];
                    final checked = _selectedMonths.contains(m);
                    return Expanded(
                      child: InkWell(
                        onTap: () => _toggleMonth(m),
                        child: Container(
                          margin: EdgeInsets.only(right: col < 2 ? 6 : 0),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          decoration: BoxDecoration(
                            color: checked ? theme.colorScheme.primaryContainer : null,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: checked ? theme.colorScheme.primary : theme.dividerColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                checked ? Icons.check_box : Icons.check_box_outline_blank,
                                size: 16,
                                color: checked ? theme.colorScheme.primary : null,
                              ),
                              const SizedBox(width: 4),
                              Flexible(child: Text(m, style: TextStyle(
                                fontSize: 12,
                                fontWeight: checked ? FontWeight.w600 : FontWeight.w400,
                              ), overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              )),
            ),
            if (_selectedMonths.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withAlpha(40),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${_selectedMonths.length} mes${_selectedMonths.length != 1 ? 'es' : ''} a '
                  '${widget.students.length} estudiante${widget.students.length != 1 ? 's' : ''} '
                  '($count registro${count != 1 ? 's' : ''} en total)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _selectedMonths.isEmpty ? null : () {
            Navigator.of(context).pop(_selectedMonths);
          },
          child: const Text('Aplicar exoneración'),
        ),
      ],
    );
  }
}

class _EarningsRow {
  String month;
  double collected;
  double fines;
  double expenses;
  double total;
  double net;
  int paymentCount;
  int studentCount;

  _EarningsRow({
    this.month = '',
    this.collected = 0,
    this.fines = 0,
    this.expenses = 0,
    this.total = 0,
    this.net = 0,
    this.paymentCount = 0,
    this.studentCount = 0,
  });
}

class _ConflictItem {
  final int id;
  final String name;
  final List<String> months;

  _ConflictItem({required this.id, required this.name, required this.months});
}
