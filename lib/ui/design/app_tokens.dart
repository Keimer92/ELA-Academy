import 'package:flutter/material.dart';

/// Escala única de radios de la app (alineada con Material 3).
///
/// Regla: no usar `BorderRadius.circular(<número>)` suelto en pantallas ni
/// componentes; siempre uno de estos valores.
abstract final class AppRadius {
  static const double input = 12;
  static const double button = 12;
  static const double card = 12;
  static const double dialog = 28;
  static const double popup = 14;
  static const double pill = 999;

  static BorderRadius get inputBorder => BorderRadius.circular(input);
  static BorderRadius get cardBorder => BorderRadius.circular(card);
  static BorderRadius get dialogBorder => BorderRadius.circular(dialog);
}

/// Escala de espaciado (múltiplos de 4).
abstract final class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Duraciones de animación compartidas.
abstract final class AppDurations {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 400);
}

/// Sombras suaves reutilizables.
abstract final class AppShadows {
  static List<BoxShadow> card(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.30 : 0.05),
        blurRadius: 18,
        offset: const Offset(0, 6),
      ),
    ];
  }

  static List<BoxShadow> dialog(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.45 : 0.10),
        blurRadius: 40,
        offset: const Offset(0, 18),
      ),
    ];
  }
}

/// Colores semánticos (éxito, aviso, información, peligro, neutro) que no
/// existen en el `ColorScheme` de Material.
///
/// Se registran como `ThemeExtension` en `app_theme.dart`, así que cualquier
/// widget puede leerlos con `AppColors.of(context)` y respetar claro/oscuro.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color success;
  final Color onSuccess;
  final Color successSurface;
  final Color warning;
  final Color onWarning;
  final Color warningSurface;
  final Color info;
  final Color onInfo;
  final Color infoSurface;
  final Color danger;
  final Color onDanger;
  final Color dangerSurface;
  final Color neutral;
  final Color onNeutral;
  final Color neutralSurface;

  const AppColors({
    required this.success,
    required this.onSuccess,
    required this.successSurface,
    required this.warning,
    required this.onWarning,
    required this.warningSurface,
    required this.info,
    required this.onInfo,
    required this.infoSurface,
    required this.danger,
    required this.onDanger,
    required this.dangerSurface,
    required this.neutral,
    required this.onNeutral,
    required this.neutralSurface,
  });

  static const AppColors light = AppColors(
    success: Color(0xFF1E9E54),
    onSuccess: Color(0xFFFFFFFF),
    successSurface: Color(0xFFE7F7ED),
    warning: Color(0xFFB45309),
    onWarning: Color(0xFFFFFFFF),
    warningSurface: Color(0xFFFFF3E0),
    info: Color(0xFF007AFF),
    onInfo: Color(0xFFFFFFFF),
    infoSurface: Color(0xFFE7F1FF),
    danger: Color(0xFFD92D20),
    onDanger: Color(0xFFFFFFFF),
    dangerSurface: Color(0xFFFFEBE9),
    neutral: Color(0xFF6E6E73),
    onNeutral: Color(0xFFFFFFFF),
    neutralSurface: Color(0xFFF2F2F7),
  );

  static const AppColors dark = AppColors(
    success: Color(0xFF30D158),
    onSuccess: Color(0xFF0B1F12),
    successSurface: Color(0xFF12301E),
    warning: Color(0xFFFFD60A),
    onWarning: Color(0xFF241D00),
    warningSurface: Color(0xFF332B0A),
    info: Color(0xFF0A84FF),
    onInfo: Color(0xFF04121F),
    infoSurface: Color(0xFF10233A),
    danger: Color(0xFFFF6961),
    onDanger: Color(0xFF2A0B09),
    dangerSurface: Color(0xFF3A1512),
    neutral: Color(0xFF98989D),
    onNeutral: Color(0xFF1C1C1E),
    neutralSurface: Color(0xFF2C2C2E),
  );

  static AppColors forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// Nunca lanza: si el tema no registró la extensión, devuelve la paleta
  /// correspondiente al brillo actual.
  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppColors>() ?? forBrightness(theme.brightness);
  }

  @override
  AppColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successSurface,
    Color? warning,
    Color? onWarning,
    Color? warningSurface,
    Color? info,
    Color? onInfo,
    Color? infoSurface,
    Color? danger,
    Color? onDanger,
    Color? dangerSurface,
    Color? neutral,
    Color? onNeutral,
    Color? neutralSurface,
  }) {
    return AppColors(
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      successSurface: successSurface ?? this.successSurface,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      warningSurface: warningSurface ?? this.warningSurface,
      info: info ?? this.info,
      onInfo: onInfo ?? this.onInfo,
      infoSurface: infoSurface ?? this.infoSurface,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      dangerSurface: dangerSurface ?? this.dangerSurface,
      neutral: neutral ?? this.neutral,
      onNeutral: onNeutral ?? this.onNeutral,
      neutralSurface: neutralSurface ?? this.neutralSurface,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppColors(
      success: mix(success, other.success),
      onSuccess: mix(onSuccess, other.onSuccess),
      successSurface: mix(successSurface, other.successSurface),
      warning: mix(warning, other.warning),
      onWarning: mix(onWarning, other.onWarning),
      warningSurface: mix(warningSurface, other.warningSurface),
      info: mix(info, other.info),
      onInfo: mix(onInfo, other.onInfo),
      infoSurface: mix(infoSurface, other.infoSurface),
      danger: mix(danger, other.danger),
      onDanger: mix(onDanger, other.onDanger),
      dangerSurface: mix(dangerSurface, other.dangerSurface),
      neutral: mix(neutral, other.neutral),
      onNeutral: mix(onNeutral, other.onNeutral),
      neutralSurface: mix(neutralSurface, other.neutralSurface),
    );
  }
}
