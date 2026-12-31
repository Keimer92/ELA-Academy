import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../../database/database.dart';
import '../../services/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/billing_config.dart';
import '../../services/payment_reminder_service.dart';
import '../../services/whatsapp_provider.dart';
import '../../services/whatsapp_service.dart';
import '../components/brand_icons.dart';
import '../components/confirm_dialog.dart';
import '../components/receipt_template.dart';
import '../components/receipt_viewer.dart';
import '../components/search_overlay_button.dart';
import '../design/app_card.dart';
import '../design/app_control_layout.dart';
import '../design/app_dialog.dart';
import '../design/app_empty_state.dart';
import '../design/app_loader.dart';
import '../design/app_page_header.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../../utils/date_format.dart';
import '../design/app_icons.dart';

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
  const PaymentsPage({super.key, this.initialMode});

  /// Modo inicial solicitado por ruta (`/payments?mode=pending`).
  final String? initialMode;

  @override
  ConsumerState<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends ConsumerState<PaymentsPage> {
  String _viewMode = 'grid';
  int _year = DateTime.now().year;
  int _minYear = DateTime.now().year;
  int _maxYear = DateTime.now().year;
  bool _initialYearApplied = false;
  int _loadSeq = 0;
  int? _savedYear;
  int? _filterTeacher;
  bool _defaultTeacherApplied = false;
  GoRouter? _router;
  String _query = '';
  int? _selectedStudentId;
  bool _loading = true;

  List<StudentRecord> _activeStudents = [];
  List<TeacherWithCount> _teachers = [];
  List<CursoRecord> _cursos = [];
  List<PaymentWithStudent> _allPayments = [];
  Map<int, List<String>> _exemptions = {};
  Map<String, String> _monthStatusMap = {};
  Map<String, PaymentWithStudent> _paymentIndex = {};
  Map<int, double> _studentTotals = {};
  Map<int, double> _studentFines = {};
  /// Primer mes facturable de cada estudiante en el año seleccionado (0-based).
  /// Un estudiante inscrito en marzo no debe enero ni febrero.
  Map<int, int> _firstBillableIdx = {};

  double _monthlyPrice = 460;
  double _finePerWeek = 50;
  Map<int, double> _priceOverrides = {};
  Set<int> _excludedMonths = {};
  String _schoolName = 'ELA Academy';
  PaymentReminderPlan? _reminderPlan;

  double _priceForMonth(int monthIdx) =>
      _priceOverrides[monthIdx] ?? _monthlyPrice;

  bool _isMonthExcluded(int monthIdx) => _excludedMonths.contains(monthIdx);

  // Earnings
  Map<int, List<MonthlyExpenseRecord>> _expensesMap = {};
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  int? _editingPaymentId;

  static const double _phoneBreak = 600;
  static const double _compactBreak = 1000;

  /// Carrusel infinito de modos en móvil: 0 = Pagos, 1 = Pendientes,
  /// 2 = Ganancias.
  static const int _modeLoopStart = 3000;
  static const List<String> _modeOrder = ['grid', 'pending', 'earnings'];
  late final PageController _modeCtrl =
      PageController(initialPage: _modeLoopStart + _modeIndex);

  /// Al cambiar el ancho (rotar o simular otra densidad) el `PageView`
  /// recalcula la página desde los píxeles y puede saltar de modo.
  double? _lastWidth;

  int get _modeIndex => _modeOrder.indexOf(_viewMode).clamp(0, 2);

  void _selectMode(String mode) {
    if (_viewMode != mode) setState(() => _viewMode = mode);
    if (!_modeCtrl.hasClients) return;
    final target = _modeOrder.indexOf(mode);
    if (target < 0) return;
    final current = (_modeCtrl.page ?? _modeLoopStart.toDouble()).round();
    final base = current - (current % 3);
    final page = base + target;
    if (page != current) {
      _modeCtrl.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.of(context);
    if (router != _router) {
      _router?.routeInformationProvider.removeListener(_onRouteChanged);
      _router = router;
      _router!.routeInformationProvider.addListener(_onRouteChanged);
    }
    final width = MediaQuery.sizeOf(context).width;
    if (_lastWidth != null && _lastWidth != width) {
      final current = (_modeCtrl.hasClients
              ? (_modeCtrl.page ?? _modeLoopStart.toDouble())
              : _modeLoopStart.toDouble())
          .round();
      final target = current - (current % 3) + _modeIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _modeCtrl.hasClients) _modeCtrl.jumpToPage(target);
      });
    }
    _lastWidth = width;
  }

  String _money(double value, {bool decimals = false}) =>
      'C\$${value.toStringAsFixed(decimals ? 2 : 0)}';

  /// Formato para resultados que pueden ser negativos: `-C$123`.
  String _signedMoney(double value) =>
      value < 0 ? '-${_money(-value)}' : _money(value);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialMode;
    if (initial != null && _modeOrder.contains(initial)) {
      _viewMode = initial;
    }
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  void _onSearchChanged(String v) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && _query != v) {
        setState(() {
          _query = v;
          _ensureSelectedStudentId();
        });
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _modeCtrl.dispose();
    _router?.routeInformationProvider.removeListener(_onRouteChanged);
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onRouteChanged() {
    final uri = _router?.routeInformationProvider.value.uri;
    if (uri == null || !uri.path.startsWith('/payments') || !mounted) return;
    _resetDefaultTeacherFilter();
    final mode = uri.queryParameters['mode'];
    if (mode != null && _modeOrder.contains(mode) && mode != _viewMode) {
      _selectMode(mode);
    }
  }

  /// Un profesor con rol admin vuelve a su propio profesor al entrar en la
  /// página, pero mantiene la posibilidad de elegir otros o «Todos».
  void _resetDefaultTeacherFilter() {
    final user = ref.read(authStateProvider);
    if (user == null || !user.isAdmin || !user.isTeacher) return;
    final id = resolveOwnTeacherId(user, _teachers);
    if (id == null) return;
    if (_filterTeacher == id && _selectedStudentId != null) return;
    setState(() {
      _filterTeacher = id;
      _selectedStudentId = null;
      _ensureSelectedStudentId();
    });
  }

  void _onDataChange() {
    if (mounted) _load();
  }

  // ═══════════════════════════════════════════════════════
  //  DATA LOADING
  // ═══════════════════════════════════════════════════════

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() => _loading = true);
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
        getSetting(BillingConfig.priceOverridesKey),
        getSetting(BillingConfig.excludedMonthsKey),
        getSetting(BillingConfig.selectedYearKey),
        getSetting('school_name'),
        buildPaymentReminderPlan(),
      ]);
      // Si mientras se consultaba se lanzó otra carga (p. ej. tras eliminar un
      // pago), descartar esta respuesta vieja para no resucitar filas en la UI.
      if (!mounted || seq != _loadSeq) return;
      {
        final teachers = results[1] as List<TeacherWithCount>;
        final user = ref.read(authStateProvider);
        final ownTeacherId = user != null &&
                user.isAdmin &&
                user.isTeacher &&
                !_defaultTeacherApplied
            ? resolveOwnTeacherId(user, teachers)
            : null;
        var reloadForYear = false;
        setState(() {
          _activeStudents = (results[0] as List<StudentRecord>)
              .where((s) => s.status == 'active')
              .toList();
          _teachers = teachers;
          if (ownTeacherId != null) {
            _filterTeacher = ownTeacherId;
            _defaultTeacherApplied = true;
          }
          _allPayments = results[2] as List<PaymentWithStudent>;
          _exemptions = results[3] as Map<int, List<String>>;
          _cursos = results[4] as List<CursoRecord>;
          final priceStr = results[5] as String?;
          if (priceStr != null) _monthlyPrice = double.tryParse(priceStr) ?? 460;
          final fineStr = results[6] as String?;
          if (fineStr != null) _finePerWeek = double.tryParse(fineStr) ?? 50;
          _expensesMap = results[7] as Map<int, List<MonthlyExpenseRecord>>;
          _priceOverrides = BillingConfig.parsePriceOverrides(results[8] as String?);
          _excludedMonths = BillingConfig.parseExcludedMonths(results[9] as String?);
          _savedYear = int.tryParse((results[10] as String?)?.trim() ?? '');
          _schoolName = (results[11] as String?) ?? 'ELA Academy';
          _reminderPlan = results[12] as PaymentReminderPlan;
          if (_selectedStudentId != null &&
              !_activeStudents.any((s) => s.id == _selectedStudentId)) {
            _selectedStudentId = null;
          }
          _recomputeYearBounds();
          if (!_initialYearApplied) {
            _initialYearApplied = true;
            final target = _initialBillingYear();
            if (target != _year) {
              _year = target;
              reloadForYear = true;
            }
          }
          if (!reloadForYear) {
            _rebuildMonthStatus();
            _ensureSelectedStudentId();
            _loading = false;
          }
        });
        if (reloadForYear) await _load();
      }
    } catch (_) {
      if (mounted && seq == _loadSeq) {
        setState(() {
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

  /// Selecciona el primer estudiante de la lista visible si no hay uno válido.
  void _ensureSelectedStudentId() {
    final students = _filteredStudents;
    if (students.isEmpty) {
      _selectedStudentId = null;
      return;
    }
    final current = _selectedStudentId;
    if (current == null || !students.any((s) => s.id == current)) {
      _selectedStudentId = students.first.id;
    }
  }

  List<StudentRecord> get _filteredStudents {
    var items = _activeStudents;
    if (_filterTeacher != null) {
      items = items.where((s) => s.teacherId == _filterTeacher).toList();
    }
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      items = items.where((s) => s.name.toLowerCase().contains(q)).toList();
    }
    items.sort((a, b) => a.name.compareTo(b.name));
    return items;
  }

  List<TeacherWithCount> get _teachersWithStudents {
    final withStudents =
        _teachers.where((t) => _activeStudents.any((s) => s.teacherId == t.id)).toList();
    final user = ref.read(authStateProvider);
    final ownId = user?.teacherId;
    if (ownId != null && !withStudents.any((t) => t.id == ownId)) {
      final own = _teachers.where((t) => t.id == ownId).toList();
      if (own.isNotEmpty) return [...own, ...withStudents];
    }
    return withStudents;
  }

  // ═══════════════════════════════════════════════════════
  //  PAYMENT STATUS
  // ═══════════════════════════════════════════════════════

  /// El año más antiguo con datos reales y el más reciente con estudiantes
  /// inscritos o cursos activos. El selector nunca sube por encima del año
  /// actual salvo que existan datos de años futuros (estudiantes inscritos para
  /// el próximo ciclo), para poder cobrarles por adelantado.
  void _recomputeYearBounds() {
    final nowYear = DateTime.now().year;
    var minY = nowYear;
    var maxY = nowYear;
    for (final s in _activeStudents) {
      final d = DateTime.tryParse(s.enrollmentDate ?? '');
      if (d != null && d.year < minY) minY = d.year;
      if (d != null && d.year > maxY) maxY = d.year;
    }
    for (final p in _allPayments) {
      final y = p.year;
      if (y != null && y < minY) minY = y;
      if (y != null && y > maxY) maxY = y;
    }
    for (final c in _cursos) {
      final y = c.startYear;
      if (y != null && y < minY) minY = y;
      if (y != null && y > maxY) maxY = y;
      final end = c.endYear;
      if (end != null && end > maxY) maxY = end;
    }
    _minYear = minY;
    _maxYear = maxY;
    if (_year < _minYear) _year = _minYear;
    if (_year > _maxYear) _year = _maxYear;
  }

  /// Indica si al año le quedan meses cobrables desde el mes actual en
  /// adelante (descontando los meses excluidos de cobro, p. ej. diciembre
  /// cuando se configura como mes no lectivo).
  bool _hasBillableMonthsLeft(int year) {
    final now = DateTime.now();
    if (year < now.year) return false;
    if (year > now.year) {
      for (var i = 0; i < 12; i++) {
        if (!_isMonthExcluded(i)) return true;
      }
      return false;
    }
    for (var i = now.month - 1; i < 12; i++) {
      if (!_isMonthExcluded(i)) return true;
    }
    return false;
  }

  /// Año con el que abre Pagos:
  /// 1. El último año elegido manualmente (`payments_year`) si sigue vigente
  ///    (≥ año actual y dentro de `_maxYear`), salvo que sea el año actual y
  ///    ya no le queden meses cobrables.
  /// 2. Si al año actual ya no le quedan meses cobrables (todos los meses que
  ///    faltan están excluidos o ya pasaron), se avanza al siguiente año con
  ///    datos (inscripciones futuras o `_maxYear`).
  /// 3. Si no hay año futuro con datos: el año actual, o si todos los estudiantes
  ///    son de un año futuro, el año de inscripción más antiguo.
  int _initialBillingYear() {
    final nowYear = DateTime.now().year;
    final enrollYears = _activeStudents
        .map((s) => DateTime.tryParse(s.enrollmentDate ?? '')?.year)
        .whereType<int>()
        .toList()
      ..sort();

    final saved = _savedYear;
    if (saved != null && saved >= nowYear && saved <= _maxYear) {
      if (saved > nowYear || _hasBillableMonthsLeft(nowYear)) return saved;
    }

    if (!_hasBillableMonthsLeft(nowYear) && _maxYear > nowYear) {
      final nextEnroll = enrollYears.where((y) => y > nowYear);
      if (nextEnroll.isNotEmpty) {
        return nextEnroll.first.clamp(nowYear, _maxYear);
      }
      return (nowYear + 1).clamp(nowYear, _maxYear);
    }

    if (enrollYears.isEmpty) return nowYear;
    final billableNow = enrollYears.any((y) => y <= nowYear);
    if (billableNow) return nowYear;
    return enrollYears.first.clamp(nowYear, _maxYear);
  }

  int get _lastBillableIdx {
    final now = DateTime.now();
    if (_year < now.year) return 11;
    if (_year > now.year) return -1;
    return now.month - 1;
  }

  int _firstBillableMonthFor(StudentRecord s) {
    final d = DateTime.tryParse(s.enrollmentDate ?? '');
    if (d == null) return 0;
    if (_year < d.year) return 12;
    if (_year > d.year) return 0;
    return d.month - 1;
  }

  /// El panel individual cobra el mes en curso y permite adelantar uno.
  /// «Registrar pago» no usa este límite (sirve para varios meses).
  int get _lastPayableIdx =>
      _lastBillableIdx >= 11 ? 11 : _lastBillableIdx + 1;

  bool _isAdvanceMonth(int studentId, int monthIdx) =>
      monthIdx > _lastBillableIdx &&
      monthIdx <= _lastPayableIdx &&
      monthIdx >= (_firstBillableIdx[studentId] ?? 0) &&
      !_isMonthExcluded(monthIdx);

  void _rebuildMonthStatus() {
    final cache = <String, String>{};
    final payIndex = <String, PaymentWithStudent>{};
    final totals = <int, double>{};
    final fines = <int, double>{};
    _firstBillableIdx = {
      for (final s in _activeStudents) s.id: _firstBillableMonthFor(s),
    };
    for (final p in _allPayments) {
      if (p.status == 'cancelled' || p.year != _year) continue;
      if (p.month != null) {
        payIndex['${p.studentId}|${p.month}'] = p;
      }
      totals[p.studentId] = (totals[p.studentId] ?? 0) + (p.amount - p.discount);
      fines[p.studentId] = (fines[p.studentId] ?? 0) + p.fine;
    }
    for (final s in _activeStudents) {
      for (int i = 0; i < 12; i++) {
        cache['${s.id}|$i'] = _computeMonthStatus(s.id, i, payIndex);
      }
    }
    _paymentIndex = payIndex;
    _studentTotals = totals;
    _studentFines = fines;
    _monthStatusMap = cache;
  }

  String _computeMonthStatus(
      int studentId, int monthIdx, Map<String, PaymentWithStudent> payIndex) {
    final month = _months[monthIdx];
    final exempt = _exemptions[studentId] ?? [];
    if (exempt.contains(month)) return 'exempt';
    final pay = payIndex['$studentId|$month'];
    if (pay != null) {
      return pay.status == 'completed' ? 'paid' : 'pending';
    }
    if (_isMonthExcluded(monthIdx)) return 'excluded';
    if (monthIdx < (_firstBillableIdx[studentId] ?? 0)) return 'future';
    if (monthIdx > _lastBillableIdx) return 'future';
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
    return _paymentIndex['$studentId|${_months[monthIdx]}'];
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
    return _studentTotals[studentId] ?? 0;
  }

  double _getStudentFines(int studentId) {
    return _studentFines[studentId] ?? 0;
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

  double _sumStudentDebt(List<StudentRecord> students) {
    double total = 0;
    for (final s in students) {
      total += _getPendingDebt(s.id);
    }
    return total;
  }

  int _getUnpaidCount(int studentId) {
    final now = DateTime.now();
    final late = (now.day / 7).ceil() > 2;
    final first = _firstBillableIdx[studentId] ?? 0;
    int count = 0;
    for (int i = first; i <= _lastBillableIdx && i < 12; i++) {
      if (_monthStatus(studentId, i) == 'unpaid') {
        if (_year == now.year && i == now.month - 1 && !late) continue;
        count++;
      }
    }
    return count;
  }

  double _getPendingDebt(int studentId) {
    final now = DateTime.now();
    final late = (now.day / 7).ceil() > 2;
    double total = 0;
    final first = _firstBillableIdx[studentId] ?? 0;
    for (int i = first; i <= _lastBillableIdx && i < 12; i++) {
      if (_monthStatus(studentId, i) == 'unpaid') {
        if (_year == now.year && i == now.month - 1 && !late) continue;
        total += _priceForMonth(i) + _getFineForMonth(i, _year);
      }
    }
    return total;
  }

  // ═══════════════════════════════════════════════════════
  //  EARNINGS COMPUTED
  // ═══════════════════════════════════════════════════════

  List<_EarningsRow> get _earningsData {
    final data = List.generate(12, (_) => _EarningsRow());
    for (final p in _allPayments) {
      if (p.status == 'cancelled' || p.month == null) continue;
      // La ganancia se imputa al mes y año de la fecha en que se registró el
      // pago (payment_date), no al mes de mensualidad que cubre: es cuando el
      // dinero entra físicamente. Así varios meses pagados de una sola vez
      // cuentan en el mes del cobro, y un pago de enero 2027 registrado en
      // diciembre de 2026 cuenta en diciembre de 2026.
      final paidAt = DateTime.tryParse(p.paymentDate);
      final int idx;
      if (paidAt != null) {
        if (paidAt.year != _year) continue;
        idx = paidAt.month - 1;
      } else {
        if (p.year != _year) continue;
        idx = _months.indexOf(p.month!);
      }
      if (idx < 0 || idx > 11) continue;
      // Ganancias siempre es el total general: ignora el filtro de profesor.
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

  Future<void> _openPaymentModal(
    StudentRecord student, {
    int? defaultMonthIdx,
    bool allPending = false,
    bool singleMonth = false,
  }) async {
    _editingPaymentId = null;
    final available = _getUnpaidMonths(student.id);
    if (singleMonth &&
        defaultMonthIdx != null &&
        _isMonthExcluded(defaultMonthIdx)) {
      return;
    }
    if (available.isEmpty && defaultMonthIdx == null) {
      _showSnack('No hay meses disponibles para cobrar');
      return;
    }
    final initial = allPending
        ? _pendingMonthNames(student.id)
        : (defaultMonthIdx != null ? [_months[defaultMonthIdx]] : <String>[]);
    // Desde una celda del panel se cobra solo ese mes; el botón «Registrar
    // pago» mantiene la selección de varios meses.
    final single = singleMonth && defaultMonthIdx != null;
    final allowed = single ? [_months[defaultMonthIdx]] : available;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaymentFormDialog(
        isEditing: false,
        studentName: student.name,
        year: _year,
        monthlyPrice: _monthlyPrice,
        priceForMonth: _priceForMonth,
        months: _months,
        availableMonths: allowed,
        initialMonths: initial,
        lockMonth: single,
        getFineForMonth: _getFineForMonth,
        onSubmit: (amount, discount, date, method, selectedMonths, monthAmounts) async {
          final createdIds = <int>[];
          for (var i = 0; i < selectedMonths.length; i++) {
            final m = selectedMonths[i];
            final idx = _months.indexOf(m);
            final fine = _getFineForMonth(idx, _year);
            createdIds.add(await createPayment(
              studentId: student.id,
              amount: monthAmounts[m] ?? _priceForMonth(idx),
              date: date,
              method: method,
              concept: 'Mensualidad - $m $_year',
              month: m,
              year: _year,
              discount: i == 0 ? discount : 0,
              fine: fine,
              whatsappPending: !Platform.isAndroid,
            ));
          }
          if (createdIds.isNotEmpty) {
            Posthog().capture(
              eventName: 'payment_recorded',
              properties: {
                'source': 'payment_form',
                'method': method,
                'month_count': createdIds.length,
                'amount': selectedMonths.fold<double>(
                  0,
                  (s, m) => s + (monthAmounts[m] ?? _priceForMonth(_months.indexOf(m))),
                ),
                'discount': discount,
              },
            );
          }
          if (!Platform.isAndroid && createdIds.isNotEmpty) {
            ref.read(whatsAppStateProvider.notifier).notifyPaymentsCreated(createdIds);
          }
          if (mounted) _showSnack('Pago registrado');
          await _load();
          if (Platform.isAndroid) await _promptAndroidReceipt(createdIds);
        },
      ),
    );
  }

  /// Tocar una fila del panel: si el mes se puede cobrar abre directo la card
  /// de pago; si es un mes futuro/no cobrable avisa en el panel sin abrir un
  /// modal; los meses pagados/pendientes/exentos mantienen el detalle del mes.
  void _handleMonthTap(StudentRecord student, int monthIdx) {
    final status = _monthStatus(student.id, monthIdx);
    final exempt = _isExempt(student.id, monthIdx);
    final advance = _isAdvanceMonth(student.id, monthIdx);
    final payable = (status != 'future' && status != 'excluded') || advance;
    if (status == 'paid' || status == 'pending' || exempt) {
      _showMonthActionDialog(student, monthIdx);
      return;
    }
    if (payable) {
      _openQuickPaymentModal(student, monthIdx);
      return;
    }
    if (status == 'excluded') {
      AppSnack.warning(context, '${_months[monthIdx]} no se cobra.');
    } else {
      AppSnack.warning(
        context,
        '${_months[monthIdx]} todavía no se puede cobrar.',
      );
    }
  }

  /// Card compacta y moderna para registrar el pago de un solo mes desde la
  /// fila del panel (distinta al modal de «Registrar pago» de varios meses).
  Future<void> _openQuickPaymentModal(
    StudentRecord student,
    int monthIdx,
  ) async {
    _editingPaymentId = null;
    final month = _months[monthIdx];
    final basePrice = _priceForMonth(monthIdx);
    final fine = _getMonthFine(student.id, monthIdx, _year);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _QuickPaymentDialog(
        studentName: student.name,
        year: _year,
        month: month,
        basePrice: basePrice,
        fine: fine,
        onSubmit: (amount, discount, date, method) async {
          final id = await createPayment(
            studentId: student.id,
            amount: amount,
            date: date,
            method: method,
            concept: 'Mensualidad - $month $_year',
            month: month,
            year: _year,
            discount: discount,
            fine: fine,
            whatsappPending: !Platform.isAndroid,
          );
          Posthog().capture(
            eventName: 'payment_recorded',
            properties: {
              'source': 'quick_payment',
              'method': method,
              'month_count': 1,
              'amount': amount,
              'discount': discount,
              'fine': fine,
            },
          );
          if (!Platform.isAndroid) {
            ref.read(whatsAppStateProvider.notifier).notifyPaymentsCreated([id]);
          }
          if (mounted) _showSnack('Pago registrado');
          await _load();
          if (Platform.isAndroid) await _promptAndroidReceipt([id]);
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
        editMethod: p.paymentMethod,
        months: _months,
        getFineForMonth: _getFineForMonth,
        onSubmit: (amount, discount, date, method, selectedMonths, monthAmounts) async {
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

  List<String> _pendingMonthNames(int studentId) {
    final out = <String>[];
    for (int i = 0; i <= DateTime.now().month - 1 && i < 12; i++) {
      if (_isMonthExcluded(i)) continue;
      final st = _monthStatus(studentId, i);
      if (st == 'unpaid' || st == 'pending') out.add(_months[i]);
    }
    return out;
  }

  /// Meses ofrecidos en «Registrar pago»: los del año desde el mes de
  /// inscripción del estudiante, sin pagar, sin exonerar y que sí se cobren.
  List<String> _getUnpaidMonths(int studentId) {
    final exempt = _exemptions[studentId] ?? [];
    final first = _firstBillableIdx[studentId] ?? 0;
    final out = <String>[];
    for (var i = first; i < 12; i++) {
      final m = _months[i];
      if (_isMonthExcluded(i)) continue;
      if (exempt.contains(m)) continue;
      if (_getPayment(studentId, i) != null) continue;
      out.add(m);
    }
    return out;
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
    final result = await showDialog<_BulkExemptionResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BulkExemptionDialog(
        months: [
          for (var i = 0; i < _months.length; i++)
            if (!_isMonthExcluded(i)) _months[i],
        ],
        students: _filteredStudents,
        getPayment: _getPayment,
        getExemption: (sId, m) {
          final ex = _exemptions[sId] ?? [];
          return ex.contains(m);
        },
      ),
    );
    if (result == null || result.months.isEmpty) return;
    if (result.remove) {
      await _executeBulkRemoveExemption(result.months);
    } else {
      await _executeBulkExemption(result.months);
    }
  }

  Future<void> _executeBulkRemoveExemption(List<String> selectedMonths) async {
    if (selectedMonths.isEmpty) return;
    final students = _filteredStudents;
    if (students.isEmpty) return;
    await bulkRemoveExemptions(
      students.map((s) => s.id).toList(),
      selectedMonths,
      _year,
    );
    if (mounted) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (mounted) _load();
    }
  }

  Future<void> _executeBulkExemption(List<String> selectedMonths) async {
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

    if (conflicts.isNotEmpty) {
      final override = await _showConflictDialog(conflicts);
      if (override != true) return;
      for (final c in conflicts) {
        for (final m in c.months) {
          final pay = _getPayment(c.id, _months.indexOf(m));
          if (pay != null) {
            await deletePayment(pay.id);
          }
        }
      }
    }

    await bulkAddExemptions(
      students.map((s) => s.id).toList(),
      selectedMonths,
      _year,
    );
    if (mounted) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (mounted) _load();
    }
  }

  Future<bool?> _showConflictDialog(List<_ConflictItem> conflicts) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final totalPayments = conflicts.fold(0, (s, c) => s + c.months.length);
    return showAppDialog<bool>(
      context,
      title: 'Pagos existentes detectados',
      subtitle: 'Ya hay pagos registrados en los meses seleccionados',
      icon: Icons.warning_amber_rounded,
      maxWidth: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: colors.warningSurface,
              borderRadius: AppRadius.inputBorder,
            ),
            child: Text(
              '${conflicts.length} estudiante${conflicts.length != 1 ? 's' : ''} tiene '
              '$totalPayments pago${totalPayments != 1 ? 's' : ''} '
              'registrado${totalPayments != 1 ? 's' : ''} '
              'en los meses seleccionados.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.warning),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          ...conflicts.map((c) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  c.months.join(', '),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => closeAppDialog(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => closeAppDialog(context, true),
          child: const Text('Exonerar de todas formas'),
        ),
      ],
    );
  }

  /// Texto del recibo para WhatsApp (el mismo estilo que el envío automático).
  Future<String> _receiptMessage(List<PaymentWithStudent> payments) async {
    final schoolName = (await getSetting('school_name')) ?? 'ELA Academy';
    final first = payments.first;
    final amount = payments.fold<double>(0, (s, p) => s + p.amount);
    final discount = payments.fold<double>(0, (s, p) => s + p.discount);
    final fine = payments.fold<double>(0, (s, p) => s + p.fine);
    final total = amount - discount + fine;
    final months = payments
        .map((p) => '${p.month ?? ''} ${p.year ?? ''}'.trim())
        .where((m) => m.isNotEmpty)
        .join(', ');
    return '💳 *$schoolName*\n\n'
        'Su pago ha sido registrado con éxito\n\n'
        'Estudiante: ${first.studentName}\n'
        'Importe: C\$${amount.toStringAsFixed(2)}\n'
        'Dcto: C\$${discount.toStringAsFixed(2)}\n'
        'Recargo: C\$${fine.toStringAsFixed(2)}\n'
        'Total: C\$${total.toStringAsFixed(2)}\n'
        'Periodo: $months\n'
        'Fecha: ${formatDate(first.paymentDate)}\n\n'
        '¡Gracias!';
  }

  /// En Android envía el recibo como imagen (mismo PNG que el escritorio)
  /// compartiéndolo con WhatsApp; si falla el render cae al texto prellenado.
  Future<bool> _sendAndroidReceipt(
    List<PaymentWithStudent> payments,
    String phone,
  ) async {
    final msg = await _receiptMessage(payments);
    final total = payments.fold<double>(
      0,
      (sum, p) => sum + p.amount - p.discount + p.fine,
    );
    Future<bool> logAndReturn(bool ok) async {
      if (ok) {
        Posthog().capture(
          eventName: 'receipt_sent',
          properties: {
            'channel': 'whatsapp',
            'delivery': 'share',
            'payment_count': payments.length,
          },
        );
        await logReceiptSent(
          studentName: payments.first.studentName,
          amount: total,
          channel: 'whatsapp',
        );
      }
      return ok;
    }
    try {
      final schoolName = (await getSetting('school_name')) ?? 'ELA Academy';
      final receivedBy = (await getSetting('received_by')) ?? '';
      final fineAmount =
          double.tryParse(((await getSetting('fine_per_week')) ?? '').trim()) ??
              0;
      final pngBytes = await ReceiptRenderer.renderToPng(
        payments: payments,
        schoolName: schoolName,
        receivedBy: receivedBy,
        fineAmount: fineAmount,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}receipt_wa_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(pngBytes);
      final ok = await shareWhatsappImage(file.path, msg, phone: phone);
      if (ok) return await logAndReturn(true);
    } catch (e) {
      debugPrint('[WA_ANDROID] No se pudo compartir la imagen: $e');
    }
    return logAndReturn(await openWhatsappChat(phone, msg));
  }

  /// En Android, tras registrar un pago pregunta si se abre WhatsApp (la app
  /// del teléfono) con el recibo prellenado.
  Future<void> _promptAndroidReceipt(List<int> ids) async {
    if (!Platform.isAndroid || ids.isEmpty) return;
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final payments = ids
        .map((id) => _allPayments.firstWhereOrNull((p) => p.id == id))
        .whereType<PaymentWithStudent>()
        .toList();
    if (payments.isEmpty) return;
    final phone = payments.first.studentPhone;
    if (phone == null || phone.trim().isEmpty) return;
    final ok = await ConfirmDialog.show(
      context,
      title: '¿Enviar recibo por WhatsApp?',
      message:
          'Se abrirá WhatsApp en este teléfono con el recibo de ${payments.first.studentName} listo para enviar.',
      confirmText: 'Enviar',
      cancelText: 'No enviar',
      isDestructive: false,
      icon: Icons.chat_outlined,
    );
    if (ok != true) return;
    final opened = await _sendAndroidReceipt(payments, phone);
    if (mounted) {
      _showSnack(opened
          ? 'Abriendo WhatsApp para ${payments.first.studentName}…'
          : 'No se pudo abrir WhatsApp');
    }
  }

  Future<void> _resendReceipt(PaymentWithStudent p) async {
    final phone = p.studentPhone;
    if (phone == null || phone.trim().isEmpty) {
      if (mounted) _showSnack('El estudiante no tiene teléfono registrado');
      return;
    }
    try {
      final service = ref.read(whatsAppServiceProvider);
      if (!service.supported) {
        // Android: comparte la imagen del recibo con WhatsApp.
        final ok = await _sendAndroidReceipt([p], phone);
        if (mounted) {
          _showSnack(ok
              ? 'Abriendo WhatsApp para ${p.studentName}…'
              : 'No se pudo abrir WhatsApp');
        }
        return;
      }
      final wa = ref.read(whatsAppStateProvider);
      if (wa.status != 'connected') {
        if (mounted) _showSnack('WhatsApp no está conectado');
        return;
      }
      // Escritorio: reenvía por la misma cola que el envío automático para
      // mandar el recibo en imagen con el texto de caption.
      await markWhatsappPending(p.id);
      await ref.read(whatsAppStateProvider.notifier).resendPayment(p.id);
      if (mounted) _showSnack('Recibo en cola para ${p.studentName}');
    } catch (e) {
      if (mounted) _showSnack('Error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════
  //  WHATSAPP PENDING
  // ═══════════════════════════════════════════════════════

  Future<void> _showReceiptDialog(PaymentWithStudent p) async {
    final schoolName = await getSetting('school_name');
    final receivedByVal = await getSetting('received_by');
    final fineVal = await getSetting('fine_per_week');
    final receiptLogo = await getSetting('receipt_logo');
    final name = schoolName ?? 'ELA Academy';
    final receivedBy = receivedByVal ?? '';
    final fineAmount = double.tryParse((fineVal ?? '').trim()) ?? 0;
    bool sending = false;

    if (!mounted) return;
    await showReceiptViewer(
      context,
      title: 'Recibo · ${p.studentName}',
      receipt: ReceiptTemplate(
        payment: p,
        schoolName: name,
        receivedBy: receivedBy,
        fineAmount: fineAmount,
        logoDataUrl: receiptLogo,
      ),
      actions: (ctx, setPageState) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (!Platform.isAndroid) ...[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: sending
                        ? null
                        : () async {
                            setPageState(() => sending = true);
                            final ok = await ReceiptTemplate.printReceipt(
                              payment: p,
                              schoolName: name,
                              receivedBy: receivedBy,
                              fineAmount: fineAmount,
                            );
                            if (ok) {
                              Posthog().capture(
                                eventName: 'receipt_sent',
                                properties: {'channel': 'print', 'payment_count': 1},
                              );
                              await logReceiptSent(
                                studentName: p.studentName,
                                amount: p.amount - p.discount + p.fine,
                                channel: 'print',
                              );
                            }
                            setPageState(() => sending = false);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (mounted) {
                              _showSnack(ok
                                  ? 'Recibo enviado a la impresora'
                                  : 'Error: No se pudo imprimir');
                            }
                          },
                    icon: const AppIcon(Icons.print_outlined, size: 17),
                    label: Text(sending ? 'Enviando...' : 'Imprimir'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: sending
                      ? null
                      : () async {
                          setPageState(() => sending = true);
                          await _resendReceipt(p);
                          setPageState(() => sending = false);
                        },
                  icon: WhatsAppIcon(size: 17, color: Colors.white),
                  label: Text(sending ? 'Enviando...' : 'WhatsApp'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cerrar', style: TextStyle(fontSize: 12.5)),
          ),
        ],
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
      Posthog().capture(
        eventName: 'payment_deleted',
        properties: {'amount': p.amount - p.discount + p.fine},
      );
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
    final advance = _isAdvanceMonth(student.id, monthIdx);
    final payable = (status != 'future' && status != 'excluded') || advance;
    final fine = _getMonthFine(student.id, monthIdx, _year);
    final basePrice = _priceForMonth(monthIdx);
    final total = payment != null
        ? payment.amount - payment.discount + payment.fine
        : (advance ? basePrice : fine);

    String statusLabel;
    IconData statusIcon;
    if (status == 'paid') {
      statusLabel = 'Pagado'; statusIcon = Icons.check_circle_outline;
    } else if (status == 'pending') {
      statusLabel = 'Pendiente'; statusIcon = Icons.schedule;
    } else if (status == 'excluded') {
      statusLabel = 'No cobrable'; statusIcon = Icons.money_off;
    } else if (exempt) {
      statusLabel = 'Exento'; statusIcon = Icons.block;
    } else if (status == 'future') {
      statusLabel = advance ? 'Próximo mes' : 'Futuro';
      statusIcon = advance ? Icons.schedule : Icons.lock_outline;
    } else {
      statusLabel = 'Impago'; statusIcon = Icons.radio_button_unchecked;
    }

    final showAmount = payment != null || (!exempt && payable);
    final methodLabel = switch (payment?.paymentMethod) {
      'cash' => 'Efectivo',
      'card' => 'Tarjeta',
      'transfer' => 'Transferencia',
      'other' => 'Otro',
      _ => null,
    };

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final colors = AppColors.of(ctx);

        Widget infoRow(String label, String value,
            {Color? color, bool bold = false}) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color ?? cs.onSurface,
                  ),
                ),
              ],
            ),
          );
        }

        return _ModernCardDialog(
          icon: statusIcon,
          eyebrow: '$month $_year',
          title: student.name,
          chip: statusLabel,
          trailingLabel: showAmount ? 'Total' : null,
          trailingAmount: showAmount ? 'C\$${total.round()}' : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (payment != null) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    children: [
                      infoRow('Monto',
                          'C\$${(payment.amount - payment.discount).toStringAsFixed(2)}'),
                      if (fine > 0)
                        infoRow('Multa', 'C\$${fine.toStringAsFixed(2)}',
                            color: colors.warning),
                      if (payment.discount > 0)
                        infoRow('Descuento',
                            '-C\$${payment.discount.toStringAsFixed(2)}'),
                      if (payment.paymentDate.isNotEmpty)
                        infoRow('Fecha', formatDate(payment.paymentDate)),
                      if (methodLabel != null)
                        infoRow('Método', methodLabel),
                    ],
                  ),
                ),
              ] else if (!exempt && payable) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    children: [
                      infoRow('Monto base',
                          'C\$${basePrice.toStringAsFixed(2)}'),
                      if (fine > 0)
                        infoRow('Multa estimada',
                            'C\$${fine.toStringAsFixed(2)}',
                            color: colors.warning),
                      infoRow('Total', 'C\$${total.toStringAsFixed(2)}',
                          bold: true, color: cs.primary),
                    ],
                  ),
                ),
              ] else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.infoSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      AppIcon(Icons.info_outline_rounded,
                          size: 18, color: colors.info),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          exempt
                              ? 'Este mes está exonerado.'
                              : status == 'excluded'
                                  ? 'Este mes no se cobra.'
                                  : 'Todavía no se puede cobrar este mes.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              if (status == 'paid' || status == 'pending') ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openEditModal(payment!);
                        },
                        icon: const AppIcon(Icons.edit_outlined, size: 16),
                        label: const Text('Editar'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _showReceiptDialog(payment!);
                        },
                        icon: const AppIcon(Icons.receipt_long_outlined, size: 16),
                        label: const Text('Ver recibo'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (status == 'paid') ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _resendReceipt(payment!);
                    },
                    icon: WhatsAppIcon(size: 16, color: Colors.white),
                    label: Text(Platform.isAndroid
                        ? 'Enviar por WhatsApp'
                        : 'Reenviar recibo'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _deletePaymentFlow(payment!);
                  },
                  icon: AppIcon(Icons.delete_outline_rounded,
                      size: 16, color: colors.danger),
                  label: Text('Eliminar pago',
                      style: TextStyle(color: colors.danger, fontSize: 12.5)),
                ),
              ] else if (exempt) ...[
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _handleExemption(student.id, monthIdx);
                  },
                  icon: AppIcon(Icons.block, size: 16, color: colors.warning),
                  label: const Text('Quitar exoneración'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.warningSurface,
                    foregroundColor: colors.warning,
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ] else if (payable) ...[
                Row(
                  children: [
                    if (!advance) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            await toggleExemption(student.id, month, _year);
                            if (mounted) _load();
                          },
                          icon: const AppIcon(Icons.block, size: 16),
                          label: const Text('Exonerar'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openPaymentModal(student,
                              defaultMonthIdx: monthIdx, singleMonth: true);
                        },
                        icon: const AppIcon(Icons.payments_outlined, size: 16),
                        label: const Text('Pagar'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    AppSnack.info(context, msg);
  }

  /// Colores semánticos del tema activo (claro u oscuro).
  AppColors get _colors => AppColors.of(context);

  String _expenseConcept = '';
  double _expenseAmount = 0;
  int? _editingExpenseId;

  Future<void> _openExpenseModal(int monthIdx) async {
    _expenseConcept = '';
    _expenseAmount = 0;
    _editingExpenseId = null;
    final conceptCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    const quickConcepts = [
      'Pago Profesores',
      'Pago Alquiler Local',
      'Pago Asistentes',
      'Pago Alquiler Muebleria',
    ];
    await showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final expenses = _expensesMap[monthIdx] ?? [];
          final totalExpenses = expenses.fold(0.0, (s, e) => s + e.amount);
          final colors = AppColors.of(ctx);
          final cs = Theme.of(ctx).colorScheme;
          return _ModernCardDialog(
            icon: Icons.request_quote_outlined,
            eyebrow: 'Gastos del mes',
            title: '${_months[monthIdx]} $_year',
            chip:
                '${expenses.length} registro${expenses.length != 1 ? 's' : ''}',
            trailingLabel: 'Total gastos',
            trailingAmount: 'C\$${totalExpenses.toStringAsFixed(2)}',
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
                          labelText: 'Concepto',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                        ),
                        onChanged: (v) =>
                            setDialogState(() => _expenseConcept = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: amountCtrl,
                        decoration: const InputDecoration(
                          labelText: 'C\$',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                        ),
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (v) => setDialogState(
                            () => _expenseAmount = double.tryParse(v) ?? 0),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in quickConcepts)
                      ChoiceChip(
                        label: Text(c, style: const TextStyle(fontSize: 11.5)),
                        selected: _expenseConcept.trim() == c,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) {
                          conceptCtrl.text = c;
                          conceptCtrl.selection =
                              TextSelection.collapsed(offset: c.length);
                          setDialogState(() => _expenseConcept = c);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (_editingExpenseId != null) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            conceptCtrl.clear();
                            amountCtrl.clear();
                            setDialogState(() {
                              _editingExpenseId = null;
                              _expenseConcept = '';
                              _expenseAmount = 0;
                            });
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Cancelar'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _expenseConcept.trim().isEmpty ||
                                _expenseAmount <= 0
                            ? null
                            : () async {
                                if (_editingExpenseId != null) {
                                  await updateMonthlyExpense(
                                      _editingExpenseId!,
                                      _expenseConcept.trim(),
                                      _expenseAmount);
                                } else {
                                  await addMonthlyExpense(monthIdx + 1, _year,
                                      _expenseConcept.trim(), _expenseAmount);
                                }
                                await _loadExpensesForMonth(monthIdx);
                                _expenseConcept = '';
                                _expenseAmount = 0;
                                _editingExpenseId = null;
                                conceptCtrl.clear();
                                amountCtrl.clear();
                                setDialogState(() {});
                              },
                        icon: AppIcon(
                          _editingExpenseId != null
                              ? Icons.check_rounded
                              : Icons.add_rounded,
                          size: 17,
                        ),
                        label: Text(_editingExpenseId != null
                            ? 'Actualizar'
                            : 'Agregar'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (expenses.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        'Sin gastos registrados este mes',
                        style: TextStyle(
                            color: cs.onSurfaceVariant, fontSize: 13),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: expenses.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final e = expenses[i];
                        return Container(
                          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(e.concept,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500)),
                              ),
                              Text('C\$${e.amount.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13)),
                              IconButton(
                                icon: const AppIcon(Icons.edit_outlined, size: 16),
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
                                icon: AppIcon(Icons.delete_outline_rounded,
                                    size: 17, color: colors.danger),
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
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Cerrar'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final students = _filteredStudents;
    final paymentsTotal = _viewMode == 'grid' ? _sumStudentTotals(students) : 0.0;
    final finesTotal = _viewMode == 'grid' ? _sumStudentFines(students) : 0.0;
    final moraTotal = _viewMode == 'grid' ? _sumStudentDebt(students) : 0.0;
    final isPhone = MediaQuery.of(context).size.width < _phoneBreak;

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              isPhone ? AppSpace.lg : AppSpace.xl,
              isPhone ? AppSpace.sm : AppSpace.xl,
              isPhone ? AppSpace.lg : AppSpace.xl,
              0,
            ),
            child: AppPageHeader(
              title: 'Pagos',
              subtitle: _viewMode == 'earnings'
                  ? 'Resumen de ingresos y gastos · $_year'
                  : _viewMode == 'pending'
                      ? 'Mensualidades pendientes · $_year'
                      : 'Cobros y estado de cuenta · $_year',
              icon: Icons.payments_outlined,
              padding: const EdgeInsets.only(bottom: AppSpace.md),
            ),
          ),
          _buildToolbar(theme, students.length, paymentsTotal, finesTotal, moraTotal),
          Expanded(
            child: _loading
                ? const AppLoader(label: 'Cargando pagos...')
                : isPhone
                    ? PageView.builder(
                        controller: _modeCtrl,
                        onPageChanged: (i) {
                          final mode = _modeOrder[i % 3];
                          if (mode != _viewMode) {
                            setState(() => _viewMode = mode);
                          }
                        },
                        itemBuilder: (_, i) =>
                            _buildContent(theme, students, i % 3),
                      )
                    : _buildContent(theme, students),
          ),
        ],
      ),
    );
  }

  /// Mes que se preselecciona en «Registrar pago»: el mes actual si sigue
  /// impago o pendiente; si ya está al día, el primer mes pendiente anterior.
  /// Así el cobro del mes en curso no arrastra la multa de un mes viejo.
  int? _defaultPaymentMonthIdx(int studentId) {
    final now = DateTime.now();
    if (_year == now.year) {
      final currentIdx = now.month - 1;
      if (!_isMonthExcluded(currentIdx)) {
        final currentStatus = _monthStatus(studentId, currentIdx);
        if (currentStatus == 'unpaid' || currentStatus == 'pending') {
          return currentIdx;
        }
      }
    }
    final first = _firstBillableIdx[studentId] ?? 0;
    for (int i = first; i <= _lastBillableIdx && i < 12; i++) {
      if (_isMonthExcluded(i)) continue;
      final st = _monthStatus(studentId, i);
      if (st == 'unpaid' || st == 'pending') return i;
    }
    if (_year > now.year) {
      final available = _getUnpaidMonths(studentId);
      if (available.isNotEmpty) return _months.indexOf(available.first);
    }
    return null;
  }

  Widget _buildToolbar(ThemeData theme, int studentCount, double paymentsTotal, double finesTotal, double moraTotal) {
    final width = MediaQuery.of(context).size.width;
    final isPhone = width < _phoneBreak;
    final countLabel = _toolbarPill(
      icon: Icons.people_outline,
      label: '$studentCount',
      tooltip: '$studentCount estudiante${studentCount == 1 ? '' : 's'} en la lista',
    );
    final exonerarBtn = _exonerateButton();

    final tabs = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.47),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _viewTab('grid', 'Pagos', isPhone),
          const SizedBox(width: 4),
          _viewTab('pending', 'Pendientes', isPhone),
          const SizedBox(width: 4),
          _viewTab('earnings', 'Ganancias', isPhone),
        ],
      ),
    );

    final badges = [
      _statBadge(theme,
          icon: Icons.payments_outlined,
          label: 'Total pagos',
          value: _money(paymentsTotal),
          color: AppColors.of(context).success),
      _statBadge(theme,
          icon: Icons.warning_amber_rounded,
          label: 'Multas cobradas',
          value: _money(finesTotal),
          color: AppColors.of(context).warning),
      _statBadge(theme,
          icon: Icons.calculate_outlined,
          label: 'Total general',
          value: _money(paymentsTotal + finesTotal),
          color: AppColors.of(context).info),
      _statBadge(theme,
          icon: Icons.schedule,
          label: 'Deuda pendiente',
          value: _money(moraTotal),
          color: AppColors.of(context).danger),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(isPhone ? 12 : 24, 0, isPhone ? 12 : 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPhone) ...[
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: tabs,
                  ),
                ),
                const SizedBox(width: 6),
                _yearSelector(compact: true),
                const SizedBox(width: 4),
                SearchOverlayButton(
                  hintText: 'Buscar estudiante...',
                  initialQuery: _query,
                  onChanged: _onSearchChanged,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _filterTeacherDropdown(expanded: true)),
                const SizedBox(width: 6),
                countLabel,
                const SizedBox(width: 6),
                exonerarBtn,
              ],
            ),
            if (_viewMode == 'grid') ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _compactStatBadge(
                      theme,
                      icon: Icons.payments_outlined,
                      label: 'Total pagos',
                      value: _money(paymentsTotal),
                      color: AppColors.of(context).success,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _compactStatBadge(
                      theme,
                      icon: Icons.warning_amber_rounded,
                      label: 'Multas cobradas',
                      value: _money(finesTotal),
                      color: AppColors.of(context).warning,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _compactStatBadge(
                      theme,
                      icon: Icons.calculate_outlined,
                      label: 'Total general',
                      value: _money(paymentsTotal + finesTotal),
                      color: AppColors.of(context).info,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _compactStatBadge(
                      theme,
                      icon: Icons.schedule,
                      label: 'Deuda pendiente',
                      value: _money(moraTotal),
                      color: AppColors.of(context).danger,
                    ),
                  ),
                ],
              ),
            ],
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                tabs,
                SizedBox(width: 200, child: _searchField(theme)),
                _yearSelector(),
                _filterTeacherDropdown(),
                if (_viewMode == 'grid') ...[
                  countLabel,
                  ...badges,
                  exonerarBtn,
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _statBadge(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Tooltip(
      message: label,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 20, color: color),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant)),
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800, color: color)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Chip compacto para la fila única de estadísticas en móvil.
  Widget _compactStatBadge(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Tooltip(
      message: '$label: $value',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(icon, size: 13, color: color),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Botón de exoneración masiva con acento del tema.
  Widget _exonerateButton() {
    final cs = Theme.of(context).colorScheme;
    final end = Color.lerp(cs.primary, cs.tertiary, 0.6) ?? cs.primary;
    return Tooltip(
      message: 'Exoneración masiva',
      child: InkWell(
        onTap: _openBulkExemption,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: AppControlMetrics.pillHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [cs.primary, end],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: cs.primary.withValues(alpha: 0.28),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppIcon(Icons.auto_awesome_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                'Exonerar meses',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Control compacto del panel: misma altura y radio que las pestañas.
  Widget _toolbarPill({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool active = false,
    String? tooltip,
  }) {
    final theme = Theme.of(context);
    final color = active
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final body = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: AppControlMetrics.pillHeight,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? theme.colorScheme.primaryContainer : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? theme.colorScheme.primary : theme.dividerColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
    if (tooltip == null) return body;
    return Tooltip(message: tooltip, child: body);
  }

  Widget _viewTab(String mode, String label, bool isMobile) {
    final active = _viewMode == mode;
    final t = Theme.of(context);
    return InkWell(
      onTap: () => _selectMode(mode),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 18, vertical: 9),
        constraints: BoxConstraints(minHeight: AppControlMetrics.pillHeight),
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

  void _changeYear(int delta) {
    final next = _year + delta;
    if (next < _minYear || next > _maxYear) return;
    setState(() {
      _year = next;
      _selectedStudentId = null;
    });
    setSetting(BillingConfig.selectedYearKey, '$next').catchError((_) {});
    _load();
  }

  Widget _yearSelector({bool compact = false}) {
    final canGoBack = _year > _minYear;
    final canGoForward = _year < _maxYear;
    final cs = Theme.of(context).colorScheme;
    final side = compact ? 38.0 : 44.0;
    Widget arrow(IconData icon, bool enabled, VoidCallback onTap) {
      return InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: side,
          height: side,
          child: AppIcon(
            icon,
            size: 20,
            color: enabled ? cs.onSurface : cs.onSurface.withValues(alpha: 0.3),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrow(Icons.chevron_left, canGoBack, () => _changeYear(-1)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 6),
            child: Text(
              '$_year',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: compact ? 13 : null,
              ),
            ),
          ),
          arrow(Icons.chevron_right, canGoForward, () => _changeYear(1)),
        ],
      ),
    );
  }

  Widget _searchField(ThemeData theme) {
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Buscar...',
        prefixIcon: const AppIcon(Icons.search, size: 18),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                icon: const AppIcon(Icons.clear, size: 16),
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
    final T? effectiveValue =
        value != null && items.any((item) => item.value == value)
            ? value
            : null;
    final labels = <String>[
      'Todos',
      for (final item in items)
        if (item.child is Text) (item.child as Text).data ?? '',
    ];
    final allItems = <DropdownMenuItem<T>>[
      DropdownMenuItem<T>(value: null, child: const Text('Todos', style: TextStyle(fontSize: 13))),
      ...items,
    ];
    final field = AppDropdownField<T>(
      value: effectiveValue,
      label: label,
      items: allItems,
      onChanged: disabled ? null : onChanged,
      // El botón puede truncar el valor seleccionado, pero el menú se abre
      // con el ancho de la opción más larga para mostrar el texto completo.
      menuWidth: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13))
          .clamp(120.0, MediaQuery.sizeOf(context).width - 24)
          .toDouble(),
    );
    // `expanded`: el padre (Expanded/AppControlGrid) decide el ancho. Si no,
    // se acota al ancho de la opción más larga para que no trunque.
    if (expanded) return field;
    final maxWidth = MediaQuery.sizeOf(context).width - 48;
    return SizedBox(
      width: appDropdownWidth(context, labels, style: const TextStyle(fontSize: 13)).clamp(0.0, maxWidth).toDouble(),
      child: field,
    );
  }

  Widget _filterTeacherDropdown({bool expanded = false}) {
    // En Ganancias el filtro de profesor queda fijo en «Todos» para ver el
    // total general de ingresos.
    final allTeachers = _viewMode == 'earnings';
    return _filterDropdown<int>(
      value: allTeachers ? null : _filterTeacher,
      label: 'Profesor',
      expanded: expanded,
      disabled: allTeachers,
      items: _teachersWithStudents.map((t) => DropdownMenuItem(
        value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      )).toList(),
      onChanged: (v) => setState(() {
        _filterTeacher = v;
        _selectedStudentId = null;
        _ensureSelectedStudentId();
      }),
    );
  }

  // ═══════════════════════════════════════════════════════
  //  CONTENT
  // ═══════════════════════════════════════════════════════

  Widget _buildContent(ThemeData theme, List<StudentRecord> students, [int? modeIndex]) {
    final mode = modeIndex == null ? _viewMode : _modeOrder[modeIndex % 3];
    switch (mode) {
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

  Widget _buildStudentListPanel(ThemeData theme, List<StudentRecord> students, {EdgeInsetsGeometry? margin, bool flat = false}) {
    final content = students.isEmpty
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
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: selected ? theme.colorScheme.primaryContainer : null,
                      border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.24))),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34, height: 34,
                          decoration: BoxDecoration(
                            color: selected ? theme.colorScheme.primary : theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(17),
                          ),
                          child: Center(
                            child: Text(s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: selected ? theme.colorScheme.onPrimary : theme.colorScheme.primary,
                                )),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(s.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  overflow: TextOverflow.ellipsis),
                              Text(
                                _teachers.firstWhereOrNull((t) => t.id == s.teacherId)?.name ?? '',
                                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.47)),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_money(total),
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _colors.success)),
                            Text(
                              unpaid > 0 ? '$unpaid pend.' : 'Al día',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: unpaid > 0 ? FontWeight.w700 : FontWeight.w500,
                                color: unpaid > 0
                                    ? _colors.danger
                                    : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                        if (unpaid > 0) ...[
                          const SizedBox(width: 2),
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: IconButton(
                              icon: const AppIcon(Icons.payments_outlined, size: 16),
                              tooltip: 'Cobrar',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              onPressed: () => _openPaymentModal(
                                s,
                                defaultMonthIdx: _defaultPaymentMonthIdx(s.id),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
    if (flat) return content;
    return Padding(
      padding: margin ?? const EdgeInsets.fromLTRB(24, 0, 8, 24),
      child: AppCard(padding: EdgeInsets.zero, child: content),
    );
  }

  Widget _buildSplitLayout(ThemeData theme, List<StudentRecord> students) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final isMobile = constraints.maxWidth < _phoneBreak;
        if (isMobile) {
          if (_selectedStudentId == null) {
            return _buildStudentListPanel(theme, students, flat: true);
          }
          return _buildStudentDetail(theme, _selectedStudentId!, isMobile: true);
        }
        final listWidth = constraints.maxWidth < _compactBreak ? 280.0 : 320.0;
        return Row(
          children: [
            SizedBox(
              width: listWidth,
              child: _buildStudentListPanel(theme, students),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
                child: _selectedStudentId == null
                    ? AppCard(
                        padding: EdgeInsets.zero,
                        child: AppEmptyState(
                          icon: Icons.person_search_outlined,
                          title: 'Selecciona un estudiante',
                          message: 'Elige un estudiante de la lista para ver su estado de cuenta.',
                          compact: true,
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

    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Student header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.24),
              border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.31))),
            ),
            child: Row(
              children: [
                if (isMobile)
                  IconButton(
                    icon: const AppIcon(Icons.arrow_back),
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
                        Text(teacherName, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withValues(alpha: 0.59))),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_money(totalPaid, decimals: true), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _colors.success)),
                    if (totalFines > 0)
                      Text('Multas: ${_money(totalFines, decimals: true)}', style: TextStyle(fontSize: 11, color: _colors.warning)),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      onPressed: () => _openPaymentModal(
                        student,
                        defaultMonthIdx: _defaultPaymentMonthIdx(student.id),
                      ),
                      icon: const AppIcon(Icons.add, size: 16),
                      label: const Text('Registrar pago', style: TextStyle(fontSize: 12)),
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Month grid
          Expanded(
            child: LayoutBuilder(
              builder: (context, tableConstraints) {
                final avail = tableConstraints.maxWidth;
                final tableW = avail;
                const flex = [1.5, 1.35, 1.0, 1.0, 1.2];
                const flexSum = 6.05;
                final unit = ((tableW - 48) / flexSum).clamp(40.0, 400.0);
                double cw(int i) => unit * flex[i];
                final neededW = 48.0 + unit * flexSum;
                final contentW = neededW > tableW ? neededW : tableW;
                // Los meses no cobrables (p. ej. diciembre) no se listan.
                final visibleMonths = [
                  for (int i = 0; i < 12; i++)
                    if (!_isMonthExcluded(i)) i,
                ];
                const headerStyle = TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                );
                const colGap = SizedBox(width: 4);
                Widget cell(int col, Widget child) =>
                    SizedBox(width: cw(col), child: child);

                // Cabecera fija: no se desplaza con las filas al hacer scroll.
                final header = Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(
                        color: theme.dividerColor.withValues(alpha: 0.31),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      cell(0, const Text('Mes', style: headerStyle)),
                      colGap,
                      cell(1, const Text('Estado', style: headerStyle)),
                      colGap,
                      cell(2, const Text('Monto', style: headerStyle)),
                      colGap,
                      cell(3, const Text('Multa', style: headerStyle)),
                      colGap,
                      cell(4, const Text('Total', style: headerStyle)),
                    ],
                  ),
                );

                Widget buildRow(int i) {
                  final month = _months[i];
                  final status = _monthStatus(studentId, i);
                  final exempt = _isExempt(studentId, i);
                  final payment = _getPayment(studentId, i);
                  final advance = _isAdvanceMonth(studentId, i);
                  final fine = _getMonthFine(studentId, i, _year);
                  final total = payment != null
                      ? payment.amount - payment.discount + payment.fine
                      : (advance ? _priceForMonth(i) : fine);

                  Color statusColor;
                  IconData statusIcon;
                  String statusLabel;
                  if (status == 'paid') {
                    statusColor = _colors.success;
                    statusIcon = Icons.check_circle;
                    statusLabel = 'Pagado';
                  } else if (status == 'pending') {
                    statusColor = _colors.warning;
                    statusIcon = Icons.schedule;
                    statusLabel = 'Pendiente';
                  } else if (status == 'excluded') {
                    statusColor = _colors.neutral;
                    statusIcon = Icons.money_off;
                    statusLabel = 'No cobrable';
                  } else if (exempt) {
                    statusColor = _colors.info;
                    statusIcon = Icons.block;
                    statusLabel = 'Exento';
                  } else if (status == 'future') {
                    if (advance) {
                      statusColor = _colors.info;
                      statusIcon = Icons.schedule;
                      statusLabel = 'Próximo';
                    } else {
                      statusColor = _colors.neutral;
                      statusIcon = Icons.lock_outline;
                      statusLabel = 'Futuro';
                    }
                  } else {
                    statusColor = _colors.danger;
                    statusIcon = Icons.radio_button_unchecked;
                    statusLabel = 'Impago';
                  }

                  return InkWell(
                    onTap: () => _handleMonthTap(student, i),
                    child: SizedBox(
                      height: 46,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            cell(
                              0,
                              Text(month, style: const TextStyle(fontSize: 11)),
                            ),
                            colGap,
                            cell(
                              1,
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(statusIcon, size: 14, color: statusColor),
                                  const SizedBox(width: 4),
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            colGap,
                            cell(
                              2,
                              Text(
                                payment != null
                                    ? _money(payment.amount - payment.discount)
                                    : '—',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            colGap,
                            cell(
                              3,
                              Text(
                                fine > 0 ? _money(fine) : '—',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: fine > 0 ? _colors.warning : null,
                                ),
                              ),
                            ),
                            colGap,
                            cell(
                              4,
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    total > 0 ? _money(total) : '—',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: status == 'paid'
                                          ? _colors.success
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  AppIcon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: theme
                                        .colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                // Scroll horizontal para toda la tabla (cabecera + filas
                // alineadas) y vertical solo para las filas: la cabecera de
                // columnas queda siempre visible.
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: contentW,
                    height: tableConstraints.maxHeight,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(bottom: 72),
                            child: Column(
                              children: [
                                for (final i in visibleMonths) buildRow(i),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    if (isMobile) return body;
    return Card(clipBehavior: Clip.antiAlias, child: body);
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
    final mora = _activeStudents.fold<double>(0, (sum, s) => sum + _getPendingDebt(s.id));
    final expenseCount = _expensesMap.values.fold<int>(0, (s, l) => s + l.length);
    final colors = AppColors.of(context);

    final tiles = <({IconData icon, String label, String value, String subtitle, Color color})>[
      (
        icon: Icons.trending_up_rounded,
        label: 'Ingresos',
        value: _signedMoney(totals.total),
        subtitle: 'Recaudado ${_money(totals.collected)} · Multas ${_money(totals.fines)}',
        color: colors.success,
      ),
      (
        icon: Icons.shopping_cart_outlined,
        label: 'Gastos',
        value: _money(totals.expenses),
        subtitle: '$expenseCount gasto${expenseCount != 1 ? 's' : ''}',
        color: colors.danger,
      ),
      (
        icon: Icons.account_balance_wallet_outlined,
        label: 'Resultado neto',
        value: _signedMoney(totals.net),
        subtitle: 'Ingresos − Gastos',
        color: totals.net >= 0 ? colors.success : colors.danger,
      ),
      (
        icon: Icons.schedule,
        label: 'Deuda pendiente',
        value: _money(mora),
        subtitle: 'Por cobrar',
        color: colors.warning,
      ),
    ];

    final isPhone = MediaQuery.of(context).size.width < _phoneBreak;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(isPhone ? 0 : 24, 0, isPhone ? 0 : 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          // Resumen separado: Ingresos · Gastos · Resultado neto · Deuda.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) SizedBox(width: isPhone ? 4 : 10),
                    Expanded(
                      child: _earningsSummaryTile(
                        theme,
                        icon: tiles[i].icon,
                        label: tiles[i].label,
                        value: tiles[i].value,
                        subtitle: tiles[i].subtitle,
                        color: tiles[i].color,
                        compact: isPhone,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Monthly table
          Card(
            margin: isPhone ? EdgeInsets.zero : null,
            shape: isPhone ? const RoundedRectangleBorder() : null,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Detalle mensual',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: theme.colorScheme.onSurface)),
                      ),
                      Text('Toca un mes para ver o editar sus gastos',
                          style: TextStyle(
                              fontSize: 10,
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                _earningsTable(theme, data, totals, maxCollected),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _earningsSummaryTile(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String value,
    String? subtitle,
    required Color color,
    bool compact = false,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 14, vertical: compact ? 8 : 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AppIcon(icon, size: compact ? 13 : 16, color: color),
              SizedBox(width: compact ? 4 : 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 4 : 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: compact ? 13 : 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          if (!compact && subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _earningsTable(
    ThemeData theme,
    List<_EarningsRow> data,
    _EarningsRow totals,
    double maxCollected,
  ) {
    const double wMonth = 86;
    const double wRecMin = 150;
    const double wFine = 64;
    const double wExp = 78;
    const double wNet = 86;
    const double wPay = 46;
    const double gap = 10;
    const double minTableWidth = wMonth +
        gap +
        wRecMin +
        gap +
        wFine +
        gap +
        wExp +
        gap +
        wNet +
        gap +
        wPay;
    final cs = theme.colorScheme;
    final headerStyle = TextStyle(
        fontSize: 11, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant);

    Widget cell(double w, Widget child) => SizedBox(width: w, child: child);
    Widget hGap() => const SizedBox(width: gap);

    Widget buildTable(double wRec) {
      final tableWidth = wMonth +
          gap +
          wRec +
          gap +
          wFine +
          gap +
          wExp +
          gap +
          wNet +
          gap +
          wPay;
      return SizedBox(
          width: tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabecera agrupada: Ingresos | Gastos | Resultado | Pagos.
              Container(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.24),
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    cell(wMonth, const SizedBox()),
                    hGap(),
                    cell(
                      wRec + gap + wFine,
                      Center(
                        child: Text('INGRESOS',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: _colors.success)),
                      ),
                    ),
                    hGap(),
                    cell(
                      wExp,
                      Center(
                        child: Text('GASTOS',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: _colors.danger)),
                      ),
                    ),
                    hGap(),
                    cell(
                      wNet,
                      Center(
                        child: Text('RESULTADO',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: cs.onSurfaceVariant)),
                      ),
                    ),
                    hGap(),
                    cell(
                      wPay,
                      Center(
                        child: Text('PAGOS',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: cs.onSurfaceVariant)),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    cell(wMonth, Text('Mes', style: headerStyle)),
                    hGap(),
                    cell(wRec, Text('Recaudado', style: headerStyle)),
                    hGap(),
                    cell(wFine, Text('Multas', style: headerStyle)),
                    hGap(),
                    cell(wExp, Text('Gastos', style: headerStyle)),
                    hGap(),
                    cell(wNet, Text('Neto', style: headerStyle)),
                    hGap(),
                    cell(wPay, Text('Pagos', style: headerStyle)),
                  ],
                ),
              ),
              Divider(height: 1, color: theme.dividerColor),
              for (var i = 0; i < data.length; i++)
                InkWell(
                  onTap: () => _openExpenseModal(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(
                              color: theme.dividerColor.withValues(alpha: 0.31))),
                    ),
                    child: Row(
                      children: [
                        cell(
                          wMonth,
                          Row(
                            children: [
                              Text(data[i].month,
                                  style: const TextStyle(
                                      fontSize: 12, fontWeight: FontWeight.w600)),
                              if (data[i].expenses > 0) ...[
                                const SizedBox(width: 4),
                                Text('💸',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: cs.onSurface.withValues(alpha: 0.47))),
                              ],
                            ],
                          ),
                        ),
                        hGap(),
                        cell(wRec, _barCell(theme, data[i].collected, maxCollected)),
                        hGap(),
                        cell(
                          wFine,
                          Text(
                              data[i].fines > 0 ? _money(data[i].fines) : '—',
                              style: const TextStyle(fontSize: 11)),
                        ),
                        hGap(),
                        cell(
                          wExp,
                          Text(
                              data[i].expenses > 0
                                  ? _money(data[i].expenses)
                                  : '—',
                              style: TextStyle(
                                  fontSize: 11, color: _colors.warning)),
                        ),
                        hGap(),
                        cell(
                          wNet,
                          Builder(builder: (_) {
                            final r = data[i];
                            final hasMovement = r.total > 0 || r.expenses > 0;
                            return Text(
                              hasMovement ? _signedMoney(r.net) : '—',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: r.net >= 0
                                      ? _colors.success
                                      : _colors.danger),
                            );
                          }),
                        ),
                        hGap(),
                        cell(
                          wPay,
                          Text('${data[i].paymentCount}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                  ),
                ),
              // Fila de totales.
              Container(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.18),
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    cell(
                      wMonth,
                      const Text('Total',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                    hGap(),
                    cell(
                      wRec,
                      Text(_money(totals.collected),
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                    hGap(),
                    cell(
                      wFine,
                      Text(_money(totals.fines),
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                    hGap(),
                    cell(
                      wExp,
                      Text(_money(totals.expenses),
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _colors.warning)),
                    ),
                    hGap(),
                    cell(
                      wNet,
                      Text(_signedMoney(totals.net),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: totals.net >= 0
                                  ? _colors.success
                                  : _colors.danger)),
                    ),
                    hGap(),
                    cell(
                      wPay,
                      Text('${totals.paymentCount}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < minTableWidth) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: buildTable(wRecMin),
          );
        }
        // La columna «Recaudado» absorbe el ancho extra para que la tabla
        // use todo el espacio disponible.
        final fixed = wMonth + wFine + wExp + wNet + wPay + 5 * gap;
        final recWidth = (constraints.maxWidth - fixed).clamp(wRecMin, double.infinity);
        return buildTable(recWidth);
      },
    );
  }

  Widget _barCell(ThemeData theme, double value, double maxValue) {
    final pct = maxValue > 0 ? (value / maxValue) * 100 : 0.0;
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.31),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        children: [
          FractionallySizedBox(
            widthFactor: (pct / 100).clamp(0.01, 1.0),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [theme.colorScheme.primary.withValues(alpha: 0.71), theme.colorScheme.primary],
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

  // ═══════════════════════════════════════════════════════
  //  PENDING VIEW
  // ═══════════════════════════════════════════════════════

  // ═══════════════════════════════════════════════════════
  //  PENDING (split layout)
  // ═══════════════════════════════════════════════════════

  List<({int index, String month, double amount, double fine, bool advance})>
      _pendingMonthsFor(int studentId) {
    final now = DateTime.now();
    final late = (now.day / 7).ceil() > 2;
    final out = <({int index, String month, double amount, double fine, bool advance})>[];
    final first = _firstBillableIdx[studentId] ?? 0;
    for (int i = first; i <= _lastBillableIdx && i < 12; i++) {
      if (_monthStatus(studentId, i) != 'unpaid') continue;
      if (_year == now.year && i == now.month - 1 && !late) continue;
      out.add((
        index: i,
        month: _months[i],
        amount: _priceForMonth(i),
        fine: _getFineForMonth(i, _year),
        advance: false,
      ));
    }
    // Mes adelantado: se ofrece aquí para cobrarlo de forma anticipada, aunque
    // no cuenta como atraso ni entra en «Cobrar todos».
    final advIdx = _lastPayableIdx;
    if (advIdx > _lastBillableIdx &&
        advIdx < 12 &&
        _isAdvanceMonth(studentId, advIdx)) {
      final st = _monthStatus(studentId, advIdx);
      if (st != 'paid' && st != 'pending' && !_isExempt(studentId, advIdx)) {
        out.add((
          index: advIdx,
          month: _months[advIdx],
          amount: _priceForMonth(advIdx),
          fine: 0,
          advance: true,
        ));
      }
    }
    return out;
  }

  List<StudentRecord> _pendingStudents() {
    return _activeStudents.where((s) {
      if (_filterTeacher != null && s.teacherId != _filterTeacher) return false;
      if (_query.isNotEmpty && !s.name.toLowerCase().contains(_query.toLowerCase())) return false;
      final count = _getUnpaidCount(s.id);
      return count >= 1;
    }).toList();
  }

  /// Estudiantes activos y visibles (según filtro de profesor/búsqueda) que ya
  /// tienen al menos un mes pendiente. No incluye a quien está al día con el
  /// mes en curso ni al que solo debe el mes próximo.
  List<PaymentReminderTarget> _reminderTargetsForVisible() {
    final plan = _reminderPlan;
    if (plan == null) return const [];
    final visible = _filteredStudents.map((s) => s.id).toSet();
    return plan.targets
        .where((t) => visible.contains(t.studentId) && t.hasOverdue)
        .toList();
  }

  Future<void> _sendPaymentReminder(PaymentReminderTarget target) async {
    final phone = (target.phone ?? '').trim();
    if (phone.isEmpty) {
      _showSnack('${target.studentName} no tiene teléfono registrado');
      return;
    }
    final msg = buildPaymentReminderMessage(
      target: target,
      schoolName: _schoolName,
    );
    try {
      final service = ref.read(whatsAppServiceProvider);
      if (!service.supported) {
        final ok = await openWhatsappChat(phone, msg);
        if (ok) await markPaymentReminderSent(target.studentId);
        if (ok) {
          Posthog().capture(
            eventName: 'payment_reminder_sent',
            properties: {'delivery': 'chat_link'},
          );
        }
        if (mounted) {
          _showSnack(ok
              ? 'Abriendo WhatsApp para ${target.studentName}…'
              : 'No se pudo abrir WhatsApp');
        }
        return;
      }
      final wa = ref.read(whatsAppStateProvider);
      if (wa.status != 'connected') {
        if (mounted) _showSnack('WhatsApp no está conectado');
        return;
      }
      await ref
          .read(whatsAppStateProvider.notifier)
          .sendReminder(target.studentId, phone, msg);
      if (mounted) _showSnack('Recordatorio en cola para ${target.studentName}');
    } catch (e) {
      if (mounted) _showSnack('Error: $e');
    }
  }

  Future<void> _sendPaymentRemindersToAll(
    List<PaymentReminderTarget> targets,
  ) async {
    if (!mounted) return;
    final plan = _reminderPlan;
    final withPhone = targets
        .where((t) => (t.phone ?? '').trim().isNotEmpty)
        .toList();
    final fresh = withPhone
        .where((t) => !(plan?.wasRemindedToday(t.studentId) ?? false))
        .toList();
    if (withPhone.isEmpty) {
      _showSnack('Los estudiantes no tienen teléfono registrado');
      return;
    }
    if (fresh.isEmpty) {
      _showSnack('Todos ya fueron recordados hoy');
      return;
    }
    final ok = await ConfirmDialog.show(
      context,
      title: '¿Enviar recordatorios por WhatsApp?',
      message:
          'Se enviarán ${fresh.length} recordatorio${fresh.length == 1 ? '' : 's'} de pago por WhatsApp.',
      confirmText: 'Enviar',
      cancelText: 'Cancelar',
      isDestructive: false,
      icon: Icons.notifications_active_outlined,
    );
    if (ok != true || !mounted) return;
    try {
      final service = ref.read(whatsAppServiceProvider);
      if (!service.supported) {
        var sent = 0;
        for (final t in fresh) {
          final phone = (t.phone ?? '').trim();
          final msg = buildPaymentReminderMessage(
            target: t,
            schoolName: _schoolName,
          );
          final opened = await openWhatsappChat(phone, msg);
          if (opened) {
            await markPaymentReminderSent(t.studentId);
            Posthog().capture(
              eventName: 'payment_reminder_sent',
              properties: {'delivery': 'chat_link'},
            );
            sent++;
          }
        }
        if (mounted) {
          _showSnack(sent > 0
              ? 'Abriendo WhatsApp para $sent estudiante${sent == 1 ? '' : 's'}…'
              : 'No se pudo abrir WhatsApp');
        }
        return;
      }
      final wa = ref.read(whatsAppStateProvider);
      if (wa.status != 'connected') {
        if (mounted) _showSnack('WhatsApp no está conectado');
        return;
      }
      final notifier = ref.read(whatsAppStateProvider.notifier);
      for (final t in fresh) {
        final phone = (t.phone ?? '').trim();
        final msg = buildPaymentReminderMessage(
          target: t,
          schoolName: _schoolName,
        );
        await notifier.sendReminder(t.studentId, phone, msg);
      }
      if (mounted) {
        _showSnack(
          '${fresh.length} recordatorio${fresh.length == 1 ? '' : 's'} en cola',
        );
      }
    } catch (e) {
      if (mounted) _showSnack('Error: $e');
    }
  }

  Widget _pendingReminderBanner(
    ThemeData theme,
    PaymentReminderPlan plan,
    bool isPhone,
  ) {
    final colors = AppColors.of(context);
    final overdue = plan.overdueTargets.length;
    final days = plan.daysUntilNextMonth;
    final title = days <= 0
        ? '${plan.nextMonthName} ya está por comenzar'
        : 'Se acerca ${plan.nextMonthName} · faltan $days día${days == 1 ? '' : 's'}';
    return Container(
      margin: EdgeInsets.fromLTRB(
        isPhone ? 12 : 24,
        0,
        isPhone ? 12 : 24,
        10,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.info.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.info.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          AppIcon(Icons.notifications_active_outlined,
              size: 18, color: colors.info),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.info,
                  ),
                ),
                Text(
                  '$overdue estudiante${overdue == 1 ? '' : 's'} con mensualidades pendientes. Envía recordatorios por WhatsApp.',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPending(ThemeData theme) {
    final pendingStudents = _pendingStudents();
    final isPhone = MediaQuery.sizeOf(context).width < _phoneBreak;
    final plan = _reminderPlan;
    final bulkTargets = _reminderTargetsForVisible();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan != null && plan.showAlert)
          _pendingReminderBanner(theme, plan, isPhone),
        Padding(
          padding: EdgeInsets.fromLTRB(isPhone ? 12 : 24, 0, isPhone ? 12 : 24, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '👥 ${pendingStudents.length} estudiante${pendingStudents.length != 1 ? 's' : ''} con pagos pendientes',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.71),
                  ),
                ),
              ),
              if (bulkTargets.isNotEmpty) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _sendPaymentRemindersToAll(bulkTargets),
                  icon: WhatsAppIcon(size: 15, color: _colors.success),
                  label: const Text(
                    'Recordar a todos',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isMobile = constraints.maxWidth < _phoneBreak;
              final selected = _selectedStudentId;
              if (isMobile) {
                if (selected == null) {
                  return _buildPendingList(theme, pendingStudents, flat: true);
                }
                return _buildPendingDetail(theme, selected, isMobile: true);
              }
              final listWidth = constraints.maxWidth < _compactBreak ? 300.0 : 340.0;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: listWidth,
                    child: _buildPendingList(theme, pendingStudents),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
                      child: selected == null
                          ? Card(
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '👈',
                                      style: TextStyle(
                                        fontSize: 40,
                                        color: theme.colorScheme.onSurface.withValues(alpha: 0.31),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Selecciona un estudiante',
                                      style: TextStyle(
                                        color: theme.colorScheme.onSurface.withValues(alpha: 0.47),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _buildPendingDetail(theme, selected),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPendingList(ThemeData theme, List<StudentRecord> students, {bool flat = false}) {
    final content = students.isEmpty
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(Icons.check_circle, size: 44, color: _colors.success),
                const SizedBox(height: 10),
                Text(
                  'No hay estudiantes con este nivel de retraso',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.47)),
                ),
              ],
            ),
          )
        : ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: students.length,
            itemBuilder: (_, i) {
              final s = students[i];
              final selected = s.id == _selectedStudentId;
              final pending = _pendingMonthsFor(s.id).where((m) => !m.advance).toList();
              final months = pending.length;
              final debt = pending.fold<double>(0, (a, m) => a + m.amount + m.fine);
              final teacherName =
                  _teachers.firstWhereOrNull((t) => t.id == s.teacherId)?.name ?? '';
              final reminderTarget = _reminderPlan?.targetFor(s.id);
              final remindedToday =
                  _reminderPlan?.wasRemindedToday(s.id) ?? false;
              return InkWell(
                onTap: () => setState(() => _selectedStudentId = s.id),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: selected ? theme.colorScheme.primaryContainer : null,
                    border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.24))),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: selected ? theme.colorScheme.primary : _colors.dangerSurface,
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Center(
                          child: Text(
                            s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: selected ? theme.colorScheme.onPrimary : _colors.danger,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              teacherName.isNotEmpty
                                  ? teacherName
                                  : '$months mes${months != 1 ? 'es' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.47),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _money(debt, decimals: true),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _colors.danger,
                            ),
                          ),
                          Text(
                            '$months mes${months != 1 ? 'es' : ''}',
                            style: TextStyle(
                              fontSize: 10,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                      if (reminderTarget != null && reminderTarget.hasPhone)
                        IconButton(
                          onPressed: () => _sendPaymentReminder(reminderTarget),
                          icon: WhatsAppIcon(
                            size: 16,
                            color: remindedToday
                                ? _colors.neutral
                                : _colors.success,
                          ),
                          tooltip: remindedToday
                              ? 'Recordatorio enviado hoy'
                              : 'Enviar recordatorio por WhatsApp',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
    if (flat) return content;
    return Card(
      margin: const EdgeInsets.fromLTRB(24, 0, 8, 24),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _buildPendingDetail(ThemeData theme, int studentId, {bool isMobile = false}) {
    final student = _activeStudents.firstWhereOrNull((s) => s.id == studentId);
    if (student == null) return const SizedBox();
    final allMonths = _pendingMonthsFor(studentId);
    final overdue = allMonths.where((m) => !m.advance).toList();
    final total = overdue.fold<double>(0, (a, m) => a + m.amount + m.fine);
    final fines = overdue.fold<double>(0, (a, m) => a + m.fine);
    final teacherName = _teachers.firstWhereOrNull((t) => t.id == student.teacherId)?.name ?? '';
    final reminderTarget = _reminderPlan?.targetFor(studentId);
    final remindedToday = _reminderPlan?.wasRemindedToday(studentId) ?? false;
    final reminderBtn = reminderTarget != null && reminderTarget.hasPhone
        ? OutlinedButton.icon(
            onPressed: () => _sendPaymentReminder(reminderTarget),
            icon: WhatsAppIcon(
              size: 15,
              color: remindedToday ? _colors.neutral : _colors.success,
            ),
            label: Text(
              remindedToday ? 'Recordado hoy' : 'Recordar',
              style: const TextStyle(fontSize: 12),
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          )
        : null;
    final chargeBtn = FilledButton.icon(
      onPressed: overdue.isEmpty
          ? null
          : () => _openPaymentModal(student, allPending: true),
      icon: const AppIcon(Icons.done_all, size: 16),
      label: const Text('Cobrar todos', style: TextStyle(fontSize: 12)),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.24),
            border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.31))),
          ),
          child: Row(
            children: [
              if (isMobile)
                IconButton(
                  icon: const AppIcon(Icons.arrow_back),
                  onPressed: () => setState(() => _selectedStudentId = null),
                  tooltip: 'Volver a la lista',
                ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Center(
                  child: Text(
                    student.name.isNotEmpty ? student.name[0].toUpperCase() : '?',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    if (teacherName.isNotEmpty)
                      Text(
                        teacherName,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.59),
                        ),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(total, decimals: true),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: _colors.danger,
                    ),
                  ),
                  Text(
                    '${overdue.length} mes${overdue.length != 1 ? 'es' : ''} pendiente${overdue.length != 1 ? 's' : ''}',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.59),
                    ),
                  ),
                  if (fines > 0)
                    Text(
                      'Incluye ${_money(fines, decimals: true)} de multas',
                      style: TextStyle(fontSize: 10, color: _colors.warning),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: allMonths.isEmpty
              ? Center(
                  child: Text(
                    'Sin meses pendientes',
                    style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.47)),
                  ),
                )
              : Scrollbar(
                  child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  itemCount: allMonths.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final m = allMonths[i];
                    final isAdv = m.advance;
                    final accent = isAdv ? _colors.info : _colors.danger;
                    return Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.31)),
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                            isAdv ? Icons.schedule : Icons.radio_button_unchecked,
                            size: 16,
                            color: accent.withValues(alpha: 0.5),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '${m.month} $_year',
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                    ),
                                    if (isAdv) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: _colors.info.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'Próximo',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            color: _colors.info,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  isAdv
                                      ? 'Pago anticipado · ${_money(m.amount, decimals: true)}'
                                      : m.fine > 0
                                          ? 'Mensualidad ${_money(m.amount, decimals: true)} · multa ${_money(m.fine, decimals: true)}'
                                          : 'Mensualidad ${_money(m.amount, decimals: true)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isAdv
                                        ? _colors.info
                                        : m.fine > 0
                                            ? _colors.warning
                                            : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _money(m.amount + m.fine, decimals: true),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () => _openPaymentModal(student, defaultMonthIdx: m.index, singleMonth: true),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            ),
                            child: const Text('Pagar', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    );
                  },
                  ),
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: isMobile
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Total pendiente: ${_money(total, decimals: true)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (reminderBtn != null) ...[
                          Expanded(child: reminderBtn),
                          const SizedBox(width: 8),
                        ],
                        Expanded(child: chargeBtn),
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total pendiente: ${_money(total, decimals: true)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (reminderBtn != null) ...[
                      reminderBtn,
                      const SizedBox(width: 8),
                    ],
                    chargeBtn,
                  ],
                ),
        ),
      ],
    );

    if (isMobile) {
      return Container(color: theme.colorScheme.surface, child: body);
    }
    return Card(clipBehavior: Clip.antiAlias, child: body);
  }
}

// ═══════════════════════════════════════════════════════════
//  SUPPORTING CLASSES
// ═══════════════════════════════════════════════════════════

/// Marco moderno compartido por los diálogos de pagos: card redondeada con
/// cabecera degradada, icono, título, chip opcional y monto destacado.
class _ModernCardDialog extends StatelessWidget {
  final IconData icon;
  final String eyebrow;
  final String title;
  final String? chip;
  final String? trailingLabel;
  final String? trailingAmount;
  final Widget child;

  const _ModernCardDialog({
    required this.icon,
    required this.eyebrow,
    required this.title,
    this.chip,
    this.trailingLabel,
    this.trailingAmount,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          AppIcon(icon, size: 29, color: cs.onPrimary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  eyebrow,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                    color: cs.onPrimary.withValues(alpha: 0.82),
                                  ),
                                ),
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (chip != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: cs.onPrimary.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                chip!,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (trailingAmount != null) ...[
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Text(
                                trailingLabel ?? '',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: cs.onPrimary.withValues(alpha: 0.82),
                                ),
                              ),
                            ),
                            Text(
                              trailingAmount!,
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: cs.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Card de pago rápido para un solo mes, abierta al tocar la fila del mes en
/// el panel del estudiante.
class _QuickPaymentDialog extends StatefulWidget {
  final String studentName;
  final int year;
  final String month;
  final double basePrice;
  final double fine;
  final Future<void> Function(
    double amount,
    double discount,
    String date,
    String method,
  ) onSubmit;

  const _QuickPaymentDialog({
    required this.studentName,
    required this.year,
    required this.month,
    required this.basePrice,
    required this.fine,
    required this.onSubmit,
  });

  @override
  State<_QuickPaymentDialog> createState() => _QuickPaymentDialogState();
}

class _QuickPaymentDialogState extends State<_QuickPaymentDialog> {
  final _amountCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  double _amount = 0;
  double _discount = 0;
  String _date = '';
  final String _method = 'cash';
  bool _submitting = false;

  static String _fmtAmount(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _amount = widget.basePrice;
    _amountCtrl.text = _fmtAmount(_amount);
    final now = DateTime.now();
    _date = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final total = _amount - _discount + widget.fine;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cabecera con degradado
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          AppIcon(Icons.payments_rounded,
                                size: 29, color: cs.onPrimary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Registrar pago',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                    color: cs.onPrimary.withValues(alpha: 0.82),
                                  ),
                                ),
                                Text(
                                  widget.studentName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: cs.onPrimary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${widget.month} ${widget.year}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              'Total a pagar',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: cs.onPrimary.withValues(alpha: 0.82),
                              ),
                            ),
                          ),
                          Text(
                            'C\$${total.round()}',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              color: cs.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Cuerpo
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _amountCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Monto (C\$)',
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 11),
                              ),
                              onChanged: (v) => setState(
                                  () => _amount = double.tryParse(v) ?? 0),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _discountCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Descuento (C\$)',
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 11),
                              ),
                              onChanged: (v) => setState(
                                  () => _discount = double.tryParse(v) ?? 0),
                            ),
                          ),
                        ],
                      ),
                      if (widget.fine > 0) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: colors.warningSurface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              AppIcon(Icons.warning_amber_rounded,
                                  size: 16, color: colors.warning),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Multa por mora',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.warning,
                                  ),
                                ),
                              ),
                              Text(
                                'C\$${widget.fine.round()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.warning,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        key: ValueKey(_date),
                        initialValue: formatDate(_date),
                        readOnly: true,
                        decoration: const InputDecoration(
                          labelText: 'Fecha de pago',
                          isDense: true,
                          border: OutlineInputBorder(),
                          prefixIcon: AppIcon(Icons.calendar_today, size: 16),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                        ),
                        onTap: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                            firstDate: DateTime(widget.year - 1),
                            lastDate: DateTime(widget.year + 1),
                          );
                          if (d != null) {
                            setState(() {
                              _date =
                                  '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _submitting
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('Cancelar'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: _submitting
                                  ? null
                                  : () async {
                                      setState(() => _submitting = true);
                                      await widget.onSubmit(
                                        _amount,
                                        _discount,
                                        _date,
                                        _method,
                                      );
                                      if (context.mounted) {
                                        Navigator.of(context).pop();
                                      }
                                    },
                              icon: _submitting
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const AppIcon(Icons.check_rounded, size: 18),
                              label: Text(
                                  _submitting ? 'Guardando...' : 'Registrar pago'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

}

class _PaymentFormDialog extends StatefulWidget {
  final bool isEditing;
  final String studentName;
  final int year;
  final double monthlyPrice;
  /// Precio configurado para cada mes (0-based). Si es null se usa monthlyPrice.
  final double Function(int monthIdx)? priceForMonth;
  final List<String> months;
  final List<String> availableMonths;
  final List<String> initialMonths;
  /// Bloquea el mes: el panel cobra un mes concreto y no permite elegir otros.
  final bool lockMonth;
  final double Function(int monthIdx, int year) getFineForMonth;
  final Future<void> Function(double amount, double discount, String date, String method, List<String> selectedMonths, Map<String, double> monthAmounts) onSubmit;
  final double? editAmount;
  final double? editDiscount;
  final String? editDate;
  final String? editMonth;
  final String? editMethod;

  const _PaymentFormDialog({
    required this.isEditing,
    required this.studentName,
    required this.year,
    required this.monthlyPrice,
    this.priceForMonth,
    required this.months,
    required this.getFineForMonth,
    required this.onSubmit,
    this.availableMonths = const [],
    this.initialMonths = const [],
    this.lockMonth = false,
    this.editAmount,
    this.editDiscount,
    this.editDate,
    this.editMonth,
    this.editMethod,
  });

  @override
  State<_PaymentFormDialog> createState() => _PaymentFormDialogState();
}

class _PaymentFormDialogState extends State<_PaymentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController();
  double _amount = 0;
  double _discount = 0;
  String _date = '';
  String _method = 'cash';
  List<String> _selectedMonths = [];
  bool _amountEdited = false;
  bool _submitting = false;

  double _basePriceForMonth(String month) {
    final idx = widget.months.indexOf(month);
    if (idx < 0) return widget.monthlyPrice;
    return widget.priceForMonth?.call(idx) ?? widget.monthlyPrice;
  }

  void _syncAmountToSelection() {
    if (widget.isEditing || _amountEdited) return;
    final next = _selectedMonths.isNotEmpty
        ? _basePriceForMonth(_selectedMonths.first)
        : widget.monthlyPrice;
    _amount = next;
    _amountCtrl.text = '${next.round()}';
  }

  @override
  void initState() {
    super.initState();
    _amount = widget.editAmount ?? widget.monthlyPrice;
    _amountCtrl.text = '${_amount.round()}';
    _discount = widget.editDiscount ?? 0;
    _discountCtrl.text = '${_discount.round()}';
    _date = widget.editDate ?? '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    // Solo efectivo por ahora (aunque se edite un pago antiguo con otro método).
    _method = 'cash';
    if (!widget.isEditing) {
      _selectedMonths = widget.initialMonths
          .where(widget.availableMonths.contains)
          .toList();
      _syncAmountToSelection();
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colors = AppColors.of(context);
    final isEditing = widget.isEditing;
    final monthCount = _selectedMonths.length;
    final totalFine = isEditing
        ? widget.getFineForMonth(widget.months.indexOf(widget.editMonth ?? ''), widget.year)
        : _selectedMonths.fold(0.0, (sum, m) => sum + widget.getFineForMonth(widget.months.indexOf(m), widget.year));
    final double baseTotal;
    if (isEditing) {
      baseTotal = _amount;
    } else if (_amountEdited) {
      baseTotal = _amount * monthCount;
    } else {
      baseTotal = _selectedMonths.fold(0.0, (sum, m) => sum + _basePriceForMonth(m));
    }
    final totalAmount = baseTotal - _discount + totalFine;
    final isDark = theme.brightness == Brightness.dark;
    final headerEnd = Color.lerp(cs.primary, cs.tertiary, 0.35) ?? cs.primary;
    final headerChip = isEditing
        ? '${widget.editMonth ?? ''} ${widget.year}'.trim()
        : widget.lockMonth && _selectedMonths.isNotEmpty
            ? '${_selectedMonths.first} ${widget.year}'
            : monthCount == 1
                ? '${_selectedMonths.first} ${widget.year}'
                : '${widget.year}';

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cabecera con degradado
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [cs.primary, headerEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          AppIcon(
                              isEditing
                                  ? Icons.edit_rounded
                                  : Icons.payments_rounded,
                              size: 29,
                              color: cs.onPrimary,
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEditing ? 'Editar pago' : 'Registrar pago',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                    color: cs.onPrimary.withValues(alpha: 0.82),
                                  ),
                                ),
                                Text(
                                  widget.studentName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: cs.onPrimary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              headerChip,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              'Total a pagar',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: cs.onPrimary.withValues(alpha: 0.82),
                              ),
                            ),
                          ),
                          Text(
                            'C\$${totalAmount.round()}',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              color: cs.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Cuerpo
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!isEditing && widget.availableMonths.isNotEmpty) ...[
                          if (widget.lockMonth)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: cs.primary.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Row(
                                children: [
                                  AppIcon(Icons.calendar_month_outlined,
                                      size: 16, color: cs.primary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Mes: ${_selectedMonths.isEmpty ? '—' : _selectedMonths.first}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            Text(
                              'Meses a pagar (${widget.availableMonths.length} disponible${widget.availableMonths.length != 1 ? 's' : ''})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                const cols = 3;
                                const gap = 6.0;
                                final cellW =
                                    (constraints.maxWidth - gap * (cols - 1)) / cols;
                                return Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: widget.availableMonths.map((m) {
                                    final checked = _selectedMonths.contains(m);
                                    return SizedBox(
                                      width: cellW,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => setState(() {
                                          if (checked) {
                                            _selectedMonths.remove(m);
                                          } else {
                                            _selectedMonths.add(m);
                                          }
                                          _syncAmountToSelection();
                                        }),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: checked
                                                ? cs.primaryContainer
                                                : cs.surfaceContainerLow,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: checked
                                                  ? cs.primary
                                                  : cs.outlineVariant
                                                      .withValues(alpha: 0.7),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              AppIcon(
                                                checked
                                                    ? Icons.check_circle_rounded
                                                    : Icons.circle_outlined,
                                                size: 16,
                                                color: checked
                                                    ? cs.primary
                                                    : cs.onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  m,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: checked
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                );
                              },
                            ),
                          ],
                          const SizedBox(height: 14),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _amountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Monto (C\$)',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 11),
                                ),
                                onChanged: (v) => setState(() {
                                  _amountEdited = true;
                                  _amount = double.tryParse(v) ?? 0;
                                }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _discountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Descuento (C\$)',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 11),
                                ),
                                onChanged: (v) => setState(
                                    () => _discount = double.tryParse(v) ?? 0),
                              ),
                            ),
                          ],
                        ),
                        if (totalFine > 0) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: colors.warningSurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                AppIcon(Icons.warning_amber_rounded,
                                    size: 16, color: colors.warning),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Multa por mora',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.warning,
                                    ),
                                  ),
                                ),
                                Text(
                                  'C\$${totalFine.round()}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: colors.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          key: ValueKey(_date),
                          initialValue: formatDate(_date),
                          readOnly: true,
                          decoration: const InputDecoration(
                            labelText: 'Fecha de pago',
                            isDense: true,
                            border: OutlineInputBorder(),
                            prefixIcon: AppIcon(Icons.calendar_today, size: 16),
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 11),
                          ),
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                              firstDate: DateTime(widget.year - 1),
                              lastDate: DateTime(widget.year + 1),
                            );
                            if (d != null) {
                              setState(() {
                                _date =
                                    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _submitting
                                    ? null
                                    : () => Navigator.of(context).pop(),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Cancelar'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                onPressed: _submitting
                                    ? null
                                    : () async {
                                        setState(() => _submitting = true);
                                        final monthAmounts = <String, double>{};
                                        if (isEditing) {
                                          final m = widget.editMonth ??
                                              (_selectedMonths.isNotEmpty
                                                  ? _selectedMonths.first
                                                  : '');
                                          monthAmounts[m] = _amount;
                                        } else if (_amountEdited) {
                                          for (final m in _selectedMonths) {
                                            monthAmounts[m] = _amount;
                                          }
                                        } else {
                                          for (final m in _selectedMonths) {
                                            monthAmounts[m] = _basePriceForMonth(m);
                                          }
                                        }
                                        await widget.onSubmit(
                                          _amount,
                                          _discount,
                                          _date,
                                          _method,
                                          _selectedMonths,
                                          monthAmounts,
                                        );
                                        if (context.mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                icon: _submitting
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const AppIcon(Icons.check_rounded, size: 18),
                                label: Text(
                                  _submitting
                                      ? 'Guardando...'
                                      : isEditing
                                          ? 'Guardar cambios'
                                          : monthCount > 1
                                              ? 'Registrar ($monthCount meses)'
                                              : 'Registrar pago',
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

}

class _BulkExemptionResult {
  final List<String> months;
  final bool remove;
  const _BulkExemptionResult({required this.months, required this.remove});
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
  bool _remove = false;

  bool _hasAnyExemption(String m) =>
      widget.students.any((s) => widget.getExemption(s.id, m));

  List<String> get _availableMonths => _remove
      ? widget.months.where(_hasAnyExemption).toList()
      : widget.months;

  bool _isEnabled(String m) => !_remove || _hasAnyExemption(m);

  int _exemptionCount(String m) =>
      widget.students.where((s) => widget.getExemption(s.id, m)).length;

  bool get _allSelected {
    final avail = _availableMonths;
    return avail.isNotEmpty && _selectedMonths.length == avail.length;
  }

  void _toggleAll() {
    final avail = _availableMonths;
    setState(() {
      if (_allSelected) {
        _selectedMonths = [];
      } else {
        _selectedMonths = List.from(avail);
      }
    });
  }

  void _setRemove(bool remove) {
    if (_remove == remove) return;
    setState(() {
      _remove = remove;
      _selectedMonths = [];
    });
  }

  void _toggleMonth(String m) {
    if (!_isEnabled(m)) return;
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
    final cs = theme.colorScheme;
    final count = _remove
        ? _selectedMonths.fold<int>(0, (sum, m) => sum + _exemptionCount(m))
        : widget.students.length * _selectedMonths.length;

    return _ModernCardDialog(
      icon: _remove ? Icons.lock_open_rounded : Icons.block_outlined,
      eyebrow: _remove ? 'Quitar exoneración' : 'Exoneración masiva',
      title:
          '${widget.students.length} estudiante${widget.students.length != 1 ? 's' : ''} seleccionado${widget.students.length != 1 ? 's' : ''}',
      chip: _selectedMonths.isEmpty
          ? null
          : '${_selectedMonths.length} mes${_selectedMonths.length != 1 ? 'es' : ''}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                icon: AppIcon(Icons.block_outlined, size: 15),
                label: Text('Exonerar'),
              ),
              ButtonSegment(
                value: true,
                icon: AppIcon(Icons.lock_open_rounded, size: 15),
                label: Text('Quitar exoneración'),
              ),
            ],
            selected: {_remove},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _setRemove(s.first),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  _remove ? 'Meses a quitar exoneración:' : 'Meses a exonerar:',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: _availableMonths.isEmpty ? null : _toggleAll,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 4, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(
                        _allSelected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 16,
                        color: _allSelected ? cs.primary : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _allSelected
                            ? 'Deseleccionar todos'
                            : 'Seleccionar todos',
                        style: TextStyle(fontSize: 11.5, color: cs.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: List.generate(4, (row) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: List.generate(3, (col) {
                  final idx = row * 3 + col;
                  if (idx >= widget.months.length) return const Spacer();
                  final m = widget.months[idx];
                  final enabled = _isEnabled(m);
                  final checked = _selectedMonths.contains(m);
                  return Expanded(
                    child: Opacity(
                      opacity: enabled ? 1 : 0.4,
                      child: InkWell(
                        onTap: enabled ? () => _toggleMonth(m) : null,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          margin: EdgeInsets.only(right: col < 2 ? 6 : 0),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 9),
                          decoration: BoxDecoration(
                            color: checked
                                ? cs.primaryContainer.withValues(alpha: 0.65)
                                : cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: checked
                                  ? cs.primary
                                  : cs.outlineVariant.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(
                                checked
                                    ? Icons.check_circle_rounded
                                    : Icons.circle_outlined,
                                size: 15,
                                color:
                                    checked ? cs.primary : cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  m,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: checked
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            )),
          ),
          if (_remove && _availableMonths.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Ninguno de los estudiantes seleccionados tiene meses exonerados este año.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          if (_selectedMonths.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  AppIcon(Icons.info_outline_rounded,
                      size: 16, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _remove
                          ? 'Se quitará la exoneración de ${_selectedMonths.length} mes${_selectedMonths.length != 1 ? 'es' : ''} '
                              'a ${widget.students.length} estudiante${widget.students.length != 1 ? 's' : ''} '
                              '($count registro${count != 1 ? 's' : ''} en total)'
                          : '${_selectedMonths.length} mes${_selectedMonths.length != 1 ? 'es' : ''} a '
                              '${widget.students.length} estudiante${widget.students.length != 1 ? 's' : ''} '
                              '($count registro${count != 1 ? 's' : ''} en total)',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _selectedMonths.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(
                            _BulkExemptionResult(
                              months: List.of(_selectedMonths),
                              remove: _remove,
                            ),
                          ),
                  icon: AppIcon(
                    _remove ? Icons.lock_open_rounded : Icons.block_outlined,
                    size: 17,
                  ),
                  label: Text(
                    _remove ? 'Quitar exoneración' : 'Aplicar exoneración',
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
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
