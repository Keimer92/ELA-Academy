import 'dart:convert';

/// Configuración de cobros: precio mensual por mes y meses que no se cobran.
///
/// Se guarda en la tabla `settings`:
/// - `monthly_price_overrides`: JSON `{"0": 350}` (índice de mes 0-11 → precio).
/// - `billing_excluded_months`: JSON `[11]` (índices de mes que no se cobran).
class BillingConfig {
  static const String priceOverridesKey = 'monthly_price_overrides';
  static const String excludedMonthsKey = 'billing_excluded_months';
  /// Último año elegido manualmente en el selector de Pagos.
  static const String selectedYearKey = 'payments_year';

  static Map<int, double> parsePriceOverrides(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <int, double>{};
        decoded.forEach((key, value) {
          final idx = int.tryParse(key.toString());
          final price = value is num
              ? value.toDouble()
              : double.tryParse(value.toString());
          if (idx != null && idx >= 0 && idx < 12 && price != null && price > 0) {
            out[idx] = price;
          }
        });
        return out;
      }
    } catch (_) {}
    return {};
  }

  static String encodePriceOverrides(Map<int, double> overrides) {
    final sorted = overrides.keys.toList()..sort();
    return jsonEncode({for (final i in sorted) '$i': overrides[i]});
  }

  static Set<int> parseExcludedMonths(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final out = <int>{};
        for (final value in decoded) {
          final idx = value is num
              ? value.toInt()
              : int.tryParse(value.toString());
          if (idx != null && idx >= 0 && idx < 12) out.add(idx);
        }
        return out;
      }
    } catch (_) {}
    return {};
  }

  static String encodeExcludedMonths(Set<int> months) {
    final sorted = months.toList()..sort();
    return jsonEncode(sorted);
  }
}
