import 'package:material_ui/material_ui.dart';

/// Icono multicolor (PNG de Fluent Emoji, licencia MIT) empaquetado en
/// `assets/icons/color/`.
class ColorIconAsset extends StatelessWidget {
  const ColorIconAsset(
    this.asset, {
    super.key,
    this.size = 24,
    this.opacity = 1,
  });

  final String asset;
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    if (opacity >= 1) return image;
    return Opacity(opacity: opacity, child: image);
  }
}

/// Asset a color para los iconos de navegación y secciones principales.
String? colorIconAssetFor(IconData icon) {
  if (icon == Icons.home_outlined || icon == Icons.home) {
    return 'assets/icons/color/home.webp';
  }
  if (icon == Icons.payments_outlined || icon == Icons.payments) {
    return 'assets/icons/color/payments.webp';
  }
  if (icon == Icons.calendar_month_outlined ||
      icon == Icons.calendar_month) {
    return 'assets/icons/color/attendance.webp';
  }
  if (icon == Icons.grade_outlined || icon == Icons.grade) {
    return 'assets/icons/color/grades.webp';
  }
  if (icon == Icons.people_outline ||
      icon == Icons.people ||
      icon == Icons.school_outlined ||
      icon == Icons.school) {
    return 'assets/icons/color/students.webp';
  }
  if (icon == Icons.people_alt_outlined || icon == Icons.people_alt) {
    return 'assets/icons/color/members.webp';
  }
  if (icon == Icons.layers_outlined || icon == Icons.layers) {
    return 'assets/icons/color/levels.webp';
  }
  if (icon == Icons.settings_outlined || icon == Icons.settings) {
    return 'assets/icons/color/settings.webp';
  }
  if (icon == Icons.info_outline ||
      icon == Icons.info ||
      icon == Icons.info_outline_rounded ||
      icon == Icons.info_rounded) {
    return 'assets/icons/color/info.webp';
  }
  return null;
}

/// Color semántico para los iconos Material que no tienen versión multicolor.
Color colorIconTint(IconData icon, ColorScheme cs) {
  const green = Color(0xFF16A34A);
  const blue = Color(0xFF2563EB);
  const amber = Color(0xFFD97706);
  const purple = Color(0xFF7C3AED);
  const pink = Color(0xFFDB2777);
  const red = Color(0xFFDC2626);
  const cyan = Color(0xFF0891B2);
  const teal = Color(0xFF0D9488);
  const indigo = Color(0xFF4F46E5);

  switch (icon) {
    // Dinero / pagos
    case Icons.payments_outlined:
    case Icons.payments:
    case Icons.attach_money:
    case Icons.account_balance_wallet_outlined:
    case Icons.account_balance_wallet:
    case Icons.savings_outlined:
    case Icons.receipt_long_outlined:
    case Icons.receipt_outlined:
      return green;
    // Calendario / tiempo
    case Icons.calendar_month:
    case Icons.calendar_month_outlined:
    case Icons.calendar_today:
    case Icons.calendar_view_month_outlined:
    case Icons.event_available_outlined:
    case Icons.date_range_outlined:
    case Icons.schedule:
    case Icons.access_time:
    case Icons.history:
    case Icons.history_rounded:
      return blue;
    // Notas / logros
    case Icons.grade:
    case Icons.grade_outlined:
    case Icons.workspace_premium_outlined:
    case Icons.workspace_premium:
    case Icons.star:
    case Icons.star_outline:
    case Icons.emoji_events_outlined:
      return amber;
    // Personas
    case Icons.people_outline_rounded:
    case Icons.people_outline:
    case Icons.people:
    case Icons.people_alt_outlined:
    case Icons.groups_outlined:
    case Icons.person:
    case Icons.person_outline:
    case Icons.account_circle_outlined:
    case Icons.badge_outlined:
      return purple;
    // Cursos / academia
    case Icons.class_outlined:
    case Icons.layers_outlined:
    case Icons.layers:
    case Icons.book_outlined:
    case Icons.menu_book_outlined:
      return teal;
    // Configuración / herramientas
    case Icons.settings_outlined:
    case Icons.settings:
    case Icons.tune:
    case Icons.build_outlined:
    case Icons.construction_rounded:
    case Icons.palette_outlined:
    case Icons.light_mode_outlined:
    case Icons.light_mode_rounded:
    case Icons.dark_mode_outlined:
    case Icons.brightness_auto_outlined:
      return indigo;
    // Ayuda / información
    case Icons.info_outline:
    case Icons.info:
    case Icons.info_outline_rounded:
    case Icons.info_rounded:
    case Icons.help_outline:
    case Icons.help_outline_rounded:
      return cyan;
    // Alertas / errores
    case Icons.warning_amber_rounded:
    case Icons.warning_amber:
    case Icons.error_outline:
    case Icons.error_outline_rounded:
    case Icons.error_rounded:
    case Icons.error:
    case Icons.block:
    case Icons.block_outlined:
    case Icons.block_rounded:
    case Icons.cancel_outlined:
      return amber;
    // Eliminar / cerrar
    case Icons.delete_outline:
    case Icons.delete_outline_rounded:
    case Icons.delete_forever:
    case Icons.close:
    case Icons.close_rounded:
    case Icons.clear:
      return red;
    // Éxito / verificación
    case Icons.check:
    case Icons.check_rounded:
    case Icons.check_circle:
    case Icons.check_circle_outline:
    case Icons.check_circle_outline_rounded:
    case Icons.check_circle_rounded:
    case Icons.done_all:
    case Icons.verified_outlined:
      return green;
    // Edición
    case Icons.edit_outlined:
    case Icons.edit_rounded:
    case Icons.edit:
      return indigo;
    // Nube / sincronización
    case Icons.cloud_outlined:
    case Icons.cloud_done_outlined:
    case Icons.cloud_off_outlined:
    case Icons.cloud_sync_outlined:
    case Icons.cloud_upload_outlined:
    case Icons.sync:
    case Icons.sync_rounded:
      return cyan;
    // Seguridad / contraseñas
    case Icons.lock_outline:
    case Icons.lock_outline_rounded:
    case Icons.lock_open_rounded:
    case Icons.key_outlined:
    case Icons.lock_reset:
    case Icons.lock_reset_outlined:
    case Icons.lock_reset_rounded:
    case Icons.admin_panel_settings_outlined:
    case Icons.admin_panel_settings_rounded:
      return amber;
    // Sesión
    case Icons.login_rounded:
    case Icons.logout_rounded:
    case Icons.exit_to_app_outlined:
      return teal;
    // Comunicación
    case Icons.chat_outlined:
    case Icons.email_outlined:
    case Icons.phone_outlined:
    case Icons.smartphone_outlined:
      return green;
    // Archivos / impresión
    case Icons.description_outlined:
    case Icons.file_upload_outlined:
    case Icons.file_download_outlined:
    case Icons.file_open_outlined:
    case Icons.folder_outlined:
    case Icons.folder_open:
    case Icons.print_outlined:
    case Icons.print:
      return indigo;
    // Imágenes / cámara
    case Icons.image_outlined:
    case Icons.camera_alt_rounded:
    case Icons.photo_camera_outlined:
      return pink;
    // Favoritos / destacados
    case Icons.favorite_rounded:
    case Icons.favorite:
    case Icons.favorite_border:
    case Icons.auto_awesome_rounded:
      return pink;
    // Agregar
    case Icons.add:
    case Icons.add_rounded:
    case Icons.add_circle_outline:
    case Icons.add_circle_outline_rounded:
      return green;
    // Gráficas / estadísticas
    case Icons.bar_chart_outlined:
    case Icons.bar_chart:
    case Icons.show_chart:
    case Icons.trending_up:
    case Icons.pie_chart_outline:
      return blue;
  }
  // Iconos de navegación (flechas, chevrones, etc.): acento del tema.
  return cs.primary;
}

/// Reemplazo de `Icon` que dibuja iconos multicolor cuando existe un asset
/// para ese icono y, si no, lo tiñe con un color semántico vivo.
///
/// Mantiene la misma API que `Icon` para poder usarlo en cualquier lugar.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.fill,
    this.weight,
    this.grade,
    this.opticalSize,
    this.color,
    this.shadows,
    this.semanticLabel,
    this.textDirection,
    this.applyTextScaling,
    this.blendMode,
  });

  final IconData? icon;
  final double? size;
  final double? fill;
  final double? weight;
  final double? grade;
  final double? opticalSize;
  final Color? color;
  final List<Shadow>? shadows;
  final String? semanticLabel;
  final TextDirection? textDirection;
  final bool? applyTextScaling;
  final BlendMode? blendMode;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    if (icon == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final asset = colorIconAssetFor(icon);
    if (asset != null) {
      final s = size ?? IconTheme.of(context).size ?? 24;
      return ColorIconAsset(asset, size: s);
    }
    return Icon(
      icon,
      size: size,
      fill: fill,
      weight: weight,
      grade: grade,
      opticalSize: opticalSize,
      color: color ?? colorIconTint(icon, theme.colorScheme),
      shadows: shadows,
      semanticLabel: semanticLabel,
      textDirection: textDirection,
      applyTextScaling: applyTextScaling,
      blendMode: blendMode,
    );
  }
}
