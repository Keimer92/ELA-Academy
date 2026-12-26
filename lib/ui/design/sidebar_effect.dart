import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/database.dart';

/// Efecto decorativo de fondo del menú de navegación (rail en escritorio y
/// drawer en Android).
enum SidebarEffectType {
  none(
    'none',
    'Ninguno',
    'Menú limpio, sin efecto de fondo',
    Icons.block_rounded,
  ),
  aurora(
    'aurora',
    'Aurora',
    'Manchas de color difusas que se desplazan',
    Icons.auto_awesome_rounded,
  ),
  dots(
    'dots',
    'Puntos',
    'Malla fina de puntos con desvanecido',
    Icons.grain_rounded,
  ),
  waves(
    'waves',
    'Ondas',
    'Curvas suaves en movimiento lento',
    Icons.waves_rounded,
  ),
  spotlight(
    'spotlight',
    'Spotlight',
    'Halo de luz que acompaña al elemento activo',
    Icons.light_mode_rounded,
  );

  const SidebarEffectType(this.id, this.label, this.description, this.icon);

  final String id;
  final String label;
  final String description;
  final IconData icon;

  static SidebarEffectType fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return aurora;
  }
}

enum SidebarEffectIntensity {
  subtle('subtle', 'Sutil', 0.6),
  medium('medium', 'Media', 1.0),
  high('high', 'Alta', 1.5);

  const SidebarEffectIntensity(this.id, this.label, this.factor);

  final String id;
  final String label;
  final double factor;

  static SidebarEffectIntensity fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return subtle;
  }
}

/// Estilo visual del ítem activo del menú lateral (rail de escritorio y
/// drawer de Android).
enum NavActiveStyle {
  classic(
    'classic',
    'Píldora',
    'Píldora con fondo tonal alrededor del icono y la etiqueta',
    Icons.crop_square_rounded,
  ),
  bar(
    'bar',
    'Barra lateral',
    'Barrita vertical en el borde izquierdo, sin caja de fondo',
    Icons.border_left_rounded,
  ),
  gradient(
    'gradient',
    'Degradado',
    'Píldora con degradado del acento y sombra suave',
    Icons.gradient_rounded,
  ),
  card(
    'card',
    'Tarjeta',
    'Tarjeta tonal elevada con el icono en un círculo tintado',
    Icons.style_rounded,
  ),
  minimal(
    'minimal',
    'Minimal',
    'Sin contenedor: icono relleno, texto en primario y un punto',
    Icons.radio_button_checked_rounded,
  ),
  halo(
    'halo',
    'Halo',
    'Resplandor suave detrás del icono activo',
    Icons.blur_on_rounded,
  );

  const NavActiveStyle(this.id, this.label, this.description, this.icon);

  final String id;
  final String label;
  final String description;
  final IconData icon;

  static NavActiveStyle fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return bar;
  }
}

class SidebarEffectSettings {
  const SidebarEffectSettings({
    this.type = SidebarEffectType.aurora,
    this.intensity = SidebarEffectIntensity.subtle,
    this.animated = true,
    this.activeStyle = NavActiveStyle.bar,
    this.slideIndicator = true,
  });

  final SidebarEffectType type;
  final SidebarEffectIntensity intensity;
  final bool animated;
  final NavActiveStyle activeStyle;
  final bool slideIndicator;

  SidebarEffectSettings copyWith({
    SidebarEffectType? type,
    SidebarEffectIntensity? intensity,
    bool? animated,
    NavActiveStyle? activeStyle,
    bool? slideIndicator,
  }) {
    return SidebarEffectSettings(
      type: type ?? this.type,
      intensity: intensity ?? this.intensity,
      animated: animated ?? this.animated,
      activeStyle: activeStyle ?? this.activeStyle,
      slideIndicator: slideIndicator ?? this.slideIndicator,
    );
  }
}

const kSidebarEffectKey = 'sidebar_effect';
const kSidebarEffectIntensityKey = 'sidebar_effect_intensity';
const kSidebarEffectAnimatedKey = 'sidebar_effect_animated';
const kSidebarActiveStyleKey = 'sidebar_active_style';
const kSidebarIndicatorSlideKey = 'sidebar_indicator_slide';

final sidebarEffectProvider =
    StateProvider<SidebarEffectSettings>((ref) => const SidebarEffectSettings());

Future<SidebarEffectSettings> loadSidebarEffectSettings() async {
  final type = SidebarEffectType.fromId(await getSetting(kSidebarEffectKey));
  final intensity =
      SidebarEffectIntensity.fromId(await getSetting(kSidebarEffectIntensityKey));
  final animatedRaw = await getSetting(kSidebarEffectAnimatedKey);
  final activeStyle =
      NavActiveStyle.fromId(await getSetting(kSidebarActiveStyleKey));
  final slideRaw = await getSetting(kSidebarIndicatorSlideKey);
  return SidebarEffectSettings(
    type: type,
    intensity: intensity,
    animated: animatedRaw != 'false',
    activeStyle: activeStyle,
    slideIndicator: slideRaw != 'false',
  );
}

Future<void> saveSidebarEffectSettings(SidebarEffectSettings settings) async {
  await setSetting(kSidebarEffectKey, settings.type.id);
  await setSetting(kSidebarEffectIntensityKey, settings.intensity.id);
  await setSetting(kSidebarEffectAnimatedKey, settings.animated.toString());
  await setSetting(kSidebarActiveStyleKey, settings.activeStyle.id);
  await setSetting(kSidebarIndicatorSlideKey, settings.slideIndicator.toString());
}

/// Pinta el efecto seleccionado ocupando todo el espacio disponible.
class SidebarEffectBackground extends StatefulWidget {
  const SidebarEffectBackground({
    super.key,
    required this.settings,
    this.focusFraction = 0.3,
  });

  final SidebarEffectSettings settings;

  /// Posición vertical (0..1) del elemento activo; la usa `spotlight`.
  final double focusFraction;

  @override
  State<SidebarEffectBackground> createState() => _SidebarEffectBackgroundState();
}

class _SidebarEffectBackgroundState extends State<SidebarEffectBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant SidebarEffectBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final shouldAnimate = widget.settings.animated &&
        widget.settings.type != SidebarEffectType.none &&
        !reduceMotion;
    if (shouldAnimate) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      // Se congela en el fotograma actual: no se resetea a 0 para evitar
      // saltos visuales y notificaciones durante el ciclo de build.
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    if (settings.type == SidebarEffectType.none) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return CustomPaint(
          painter: _SidebarEffectPainter(
            type: settings.type,
            intensity: settings.intensity.factor,
            primary: cs.primary,
            tertiary: cs.tertiary,
            isDark: theme.brightness == Brightness.dark,
            focusFraction: widget.focusFraction,
            progress: _ctrl.value,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _SidebarEffectPainter extends CustomPainter {
  _SidebarEffectPainter({
    required this.type,
    required this.intensity,
    required this.primary,
    required this.tertiary,
    required this.isDark,
    required this.focusFraction,
    required this.progress,
  });

  final SidebarEffectType type;
  final double intensity;
  final Color primary;
  final Color tertiary;
  final bool isDark;
  final double focusFraction;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress * 2 * math.pi;
    switch (type) {
      case SidebarEffectType.none:
        return;
      case SidebarEffectType.aurora:
        _paintAurora(canvas, size, t);
        break;
      case SidebarEffectType.dots:
        _paintDots(canvas, size, t);
        break;
      case SidebarEffectType.waves:
        _paintWaves(canvas, size, t);
        break;
      case SidebarEffectType.spotlight:
        _paintSpotlight(canvas, size, t);
        break;
    }
  }

  void _paintAurora(Canvas canvas, Size size, double t) {
    final blobs = <({double x, double y, double r, Color color, double phase})>[
      (
        x: 0.18 + 0.10 * math.sin(t * 0.7),
        y: 0.16 + 0.06 * math.cos(t * 0.5),
        r: 0.72,
        color: primary,
        phase: 0.0,
      ),
      (
        x: 0.86 + 0.08 * math.cos(t * 0.6 + 1),
        y: 0.38 + 0.08 * math.sin(t * 0.8 + 0.5),
        r: 0.66,
        color: tertiary,
        phase: 1.0,
      ),
      (
        x: 0.25 + 0.09 * math.cos(t * 0.5 + 2),
        y: 0.72 + 0.07 * math.sin(t * 0.7 + 1.5),
        r: 0.78,
        color: primary,
        phase: 2.0,
      ),
      (
        x: 0.78 + 0.10 * math.sin(t * 0.4 + 3),
        y: 0.92 + 0.05 * math.cos(t * 0.6 + 2.5),
        r: 0.60,
        color: tertiary,
        phase: 3.0,
      ),
    ];
    final maxR = math.max(size.width, size.height);
    for (final b in blobs) {
      final center = Offset(size.width * b.x, size.height * b.y);
      final radius = maxR * b.r;
      final pulse = 0.85 + 0.15 * math.sin(t + b.phase);
      final alpha =
          ((isDark ? 0.20 : 0.14) * intensity * pulse).clamp(0.0, 1.0);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            b.color.withValues(alpha: alpha),
            b.color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  void _paintDots(Canvas canvas, Size size, double t) {
    const spacing = 18.0;
    final baseAlpha = (isDark ? 0.30 : 0.22) * intensity;
    final paint = Paint()..style = PaintingStyle.fill;
    final cols = (size.width / spacing).ceil() + 1;
    final rows = (size.height / spacing).ceil() + 1;
    final cx = size.width / 2;
    final cy = size.height * 0.45;
    final maxDist = math.sqrt(
      cx * cx + (size.height * 0.55) * (size.height * 0.55),
    );
    for (var row = 0; row < rows; row++) {
      final stagger = row.isOdd ? spacing / 2 : 0.0;
      final dy = row * spacing;
      for (var col = 0; col < cols; col++) {
        final dx = col * spacing + stagger;
        final dist = math.sqrt((dx - cx) * (dx - cx) + (dy - cy) * (dy - cy));
        final fade = (1.0 - dist / maxDist).clamp(0.0, 1.0);
        final wave = 0.75 + 0.25 * math.sin(t + (dx + dy) * 0.045);
        final alpha = (baseAlpha * (0.25 + 0.75 * fade) * wave).clamp(0.0, 1.0);
        if (alpha <= 0.005) continue;
        paint.color = primary.withValues(alpha: alpha);
        canvas.drawCircle(Offset(dx, dy), 1.35, paint);
      }
    }
  }

  void _paintWaves(Canvas canvas, Size size, double t) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    const lines = 6;
    for (var i = 0; i < lines; i++) {
      final baseY = size.height * (0.10 + i * 0.16);
      final amp = (10.0 + (i % 3) * 5.0) * (isDark ? 1.0 : 0.85);
      final phase = t * (i.isEven ? 1.0 : -0.8) + i * 0.9;
      final path = Path();
      for (double x = 0; x <= size.width + 8; x += 8) {
        final y = baseY +
            math.sin(x * 0.024 + phase) * amp +
            math.sin(x * 0.011 - phase * 0.6) * amp * 0.45;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final color = i.isEven ? primary : tertiary;
      paint.color = color.withValues(
        alpha: ((isDark ? 0.20 : 0.15) * intensity).clamp(0.0, 1.0),
      );
      canvas.drawPath(path, paint);
    }
  }

  void _paintSpotlight(Canvas canvas, Size size, double t) {
    final focus = (focusFraction + 0.02 * math.sin(t)).clamp(0.0, 1.0);
    final center = Offset(size.width * 0.5, size.height * focus);
    final radius =
        math.max(size.width * 1.1, size.height * 0.32) *
        (1 + 0.04 * math.sin(t * 0.7));
    final alpha = ((isDark ? 0.28 : 0.20) * intensity).clamp(0.0, 1.0);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          primary.withValues(alpha: alpha),
          primary.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);

    final lowerCenter = Offset(size.width * 0.5, size.height * 0.88);
    final lowerRadius = size.width * 1.0;
    final lowerAlpha = (alpha * 0.5).clamp(0.0, 1.0);
    final lowerPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          tertiary.withValues(alpha: lowerAlpha),
          tertiary.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: lowerCenter, radius: lowerRadius));
    canvas.drawCircle(lowerCenter, lowerRadius, lowerPaint);
  }

  @override
  bool shouldRepaint(_SidebarEffectPainter oldDelegate) {
    return oldDelegate.type != type ||
        oldDelegate.intensity != intensity ||
        oldDelegate.primary != primary ||
        oldDelegate.tertiary != tertiary ||
        oldDelegate.isDark != isDark ||
        oldDelegate.focusFraction != focusFraction ||
        oldDelegate.progress != progress;
  }
}
