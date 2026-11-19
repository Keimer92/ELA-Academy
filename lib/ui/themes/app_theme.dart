import 'package:flutter/material.dart';

class AppTheme {
  final String id;
  final String label;
  final Color light;
  final Color dark;

  const AppTheme({
    required this.id,
    required this.label,
    required this.light,
    required this.dark,
  });

  ThemeData get lightTheme => _buildTheme(Brightness.light);
  ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static const _fontFamily = 'Segoe UI Variable';
  static const _fontFallback = ['Segoe UI', 'SF Pro Text', 'Roboto', 'sans-serif'];

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? dark : light;

    final surface = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final background = isDark ? const Color(0xFF111113) : const Color(0xFFF5F5F7);
    final onSurface = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
    final onBackground = isDark ? const Color(0xFF98989D) : const Color(0xFF6E6E73);
    final outline = isDark ? const Color(0xFF3A3A3C) : const Color(0xFFD2D2D7);
    final subtle = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);

    final onPrimary = primary.computeLuminance() > 0.4
        ? const Color(0xFF1D1D1F)
        : Colors.white;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      surface: surface,
    ).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      surface: surface,
      onSurface: onSurface,
      outline: outline,
      surfaceContainerHighest: subtle,
    );

    final borderSide = BorderSide(color: outline, width: 1);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(7));

    final inputDecoration = InputDecorationTheme(
      filled: true,
      fillColor: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF),
      hintStyle: TextStyle(color: onBackground.withAlpha(180), fontSize: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: borderSide),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: borderSide),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: colorScheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: colorScheme.error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );

    final textTheme = TextTheme(
      displayLarge: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: onSurface, letterSpacing: -0.5),
      displayMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: onSurface, letterSpacing: -0.4),
      displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: onSurface, letterSpacing: -0.3),
      headlineMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: onSurface),
      headlineSmall: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: onSurface),
      titleLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: onSurface),
      titleMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: onSurface),
      titleSmall: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: onSurface),
      bodyLarge: TextStyle(fontSize: 14, color: onSurface),
      bodyMedium: TextStyle(fontSize: 13, color: onSurface),
      bodySmall: TextStyle(fontSize: 12, color: onBackground),
      labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: onSurface),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: onSurface),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: onBackground),
    ).apply(fontFamily: _fontFamily, fontFamilyFallback: _fontFallback);

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: onSurface),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: borderSide,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: borderSide),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14)), side: borderSide),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
          disabledForegroundColor: onBackground,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
          disabledForegroundColor: onBackground,
          elevation: 0,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: borderSide,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: onBackground,
          highlightColor: primary.withAlpha(25),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.selected)) return isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA);
            return null;
          }),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.selected)) return onSurface;
            return onBackground;
          }),
          side: WidgetStateProperty.all(borderSide),
          shape: WidgetStateProperty.all(shape),
          padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
          textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      ),
      inputDecorationTheme: inputDecoration,
      dropdownMenuTheme: DropdownMenuThemeData(inputDecorationTheme: inputDecoration),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStateProperty.all(subtle),
        headingTextStyle: textTheme.labelMedium!.copyWith(fontWeight: FontWeight.w600, color: onBackground),
        dataTextStyle: textTheme.bodyMedium,
        headingRowHeight: 44,
        dataRowMinHeight: 42,
        dataRowMaxHeight: 56,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) return onBackground.withAlpha(120);
          if (states.contains(WidgetState.selected)) return onPrimary;
          return surface;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) return primary;
          return isDark ? const Color(0xFF3A3A3C) : const Color(0xFFD2D2D7);
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) return primary;
          return isDark ? const Color(0xFF3A3A3C) : const Color(0xFFFFFFFF);
        }),
        checkColor: WidgetStateProperty.all(onPrimary),
        side: WidgetStateBorderSide.resolveWith((states) => borderSide),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) return primary;
          return outline;
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: subtle),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFF1D1D1F),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2C2C2E) : const Color(0xFF1D1D1F),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: DividerThemeData(color: outline.withAlpha(120), space: 1, thickness: 1),
      listTileTheme: ListTileThemeData(
        iconColor: onBackground,
        titleTextStyle: textTheme.bodyMedium,
        subtitleTextStyle: textTheme.bodySmall,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: subtle,
        selectedColor: primary.withAlpha(40),
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium,
        side: borderSide,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: outline.withAlpha(120),
        indicatorColor: primary,
        labelColor: primary,
        unselectedLabelColor: onBackground,
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        indicatorSize: TabBarIndicatorSize.label,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: borderSide),
        textStyle: textTheme.bodyMedium,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        selectedIconTheme: IconThemeData(color: primary),
        unselectedIconTheme: IconThemeData(color: onBackground),
        selectedLabelTextStyle: textTheme.labelSmall?.copyWith(color: primary, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: textTheme.labelSmall?.copyWith(color: onBackground),
        indicatorColor: primary.withAlpha(30),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  static const List<AppTheme> allThemes = [
    AppTheme(id: 'blue', label: 'Azul', light: Color(0xFF007AFF), dark: Color(0xFF0A84FF)),
    AppTheme(id: 'purple', label: 'Púrpura', light: Color(0xFFAF52DE), dark: Color(0xFFBF5AF2)),
    AppTheme(id: 'pink', label: 'Rosa', light: Color(0xFFFF2D55), dark: Color(0xFFFF375F)),
    AppTheme(id: 'red', label: 'Rojo', light: Color(0xFFFF3B30), dark: Color(0xFFFF453A)),
    AppTheme(id: 'orange', label: 'Naranja', light: Color(0xFFFF9500), dark: Color(0xFFFF9F0A)),
    AppTheme(id: 'yellow', label: 'Ámbar', light: Color(0xFFE6A700), dark: Color(0xFFFFD60A)),
    AppTheme(id: 'green', label: 'Verde', light: Color(0xFF34C759), dark: Color(0xFF30D158)),
    AppTheme(id: 'graphite', label: 'Grafito', light: Color(0xFF48484A), dark: Color(0xFF98989D)),
    AppTheme(id: 'slate', label: 'Pizarra', light: Color(0xFF64748B), dark: Color(0xFF94A3B8)),
  ];

  static AppTheme fromId(String? id) {
    if (id == null) return allThemes.first;
    final direct = allThemes.where((t) => t.id == id);
    if (direct.isNotEmpty) return direct.first;
    const legacy = <String, String>{
      'indigo': 'blue',
      'ocean': 'blue',
      'teal': 'green',
      'forest': 'green',
      'sunset': 'orange',
      'amber': 'yellow',
      'lavender': 'purple',
      'rose': 'pink',
      'slate': 'slate',
    };
    for (final entry in legacy.entries) {
      if (id.startsWith(entry.key)) {
        return allThemes.firstWhere((t) => t.id == entry.value);
      }
    }
    return allThemes.first;
  }
}
