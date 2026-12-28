import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../database/database.dart' show kAppName;
import '../../services/d1_sync.dart';
import '../../services/sync_provider.dart';
import '../../services/welcome_store.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

/// Pantalla de bienvenida que se muestra al arrancar la app.
///
/// Cloudflare puede tardar en despertar (cold start) la primera vez. Esta
/// pantalla aprovecha ese tiempo para hacer el pull completo: cuando termina,
/// el login ya encuentra todos los usuarios y avatares sin needing recargar.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage>
    with TickerProviderStateMixin {
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat(reverse: true);

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  /// `waiting` → sincronizando, `ready` → terminado, `error` → falló pero se
  /// puede continuar igualmente.
  String _phase = 'waiting';
  String _message = 'Preparando todo...';
  int _step = 0;

  static const _messages = [
    'Conectando con la nube...',
    'Sincronizando usuarios y grupos...',
    'Descargando avatares y datos...',
    'Casi listo...',
  ];
  Timer? _stepTimer;

  @override
  void initState() {
    super.initState();
    _stepTimer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (_phase != 'waiting' || !mounted) return;
      setState(() {
        if (_step < _messages.length - 1) _step++;
        _message = _messages[_step];
      });
    });
    _start();
  }

  @override
  void dispose() {
    _stepTimer?.cancel();
    _ambient.dispose();
    _intro.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final configured = await D1Config.isConfigured();
    if (!configured) {
      _finish('ready');
      return;
    }
    try {
      // El provider comparte un único futuro: si otra pantalla ya está
      // sincronizando, esperamos a ese mismo pull en vez de lanzar otro.
      // El timeout global evita quedarse aquí para siempre si Cloudflare
      // tarda en despertar (cold start).
      await ref
          .read(syncStateProvider.notifier)
          .syncNow()
          .timeout(const Duration(seconds: 45));
      if (mounted) _finish('ready');
    } catch (_) {
      // Un fallo de red no debe bloquear el acceso: la app funciona con los
      // datos locales y reintentará en cuanto haya conexión.
      if (mounted) _finish('error');
    }
  }

  void _finish(String phase) {
    _stepTimer?.cancel();
    if (!mounted) return;
    // Ya se cumplió el arranque inicial: en los próximos inicios, sin sesión,
    // se irá directo al login en vez de repetir la bienvenida y su sync.
    unawaited(WelcomeStore.markSeen());
    setState(() {
      _phase = phase;
      _message = phase == 'ready'
          ? 'Todo listo'
          : 'Sin conexión · puedes continuar igualmente';
    });
  }

  void _goToLogin() {
    if (!mounted) return;
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final primary = theme.colorScheme.primary;
    final deep = Color.lerp(primary, const Color(0xFF0B1020), 0.72)!;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF0C0C0F), const Color(0xFF141418)]
                : [const Color(0xFFF8F8FB), const Color(0xFFECEEF5)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: FadeTransition(
              opacity: _intro,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ClipRRect(
                  borderRadius: AppRadius.dialogBorder,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                      borderRadius: AppRadius.dialogBorder,
                      boxShadow: AppShadows.dialog(context),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Cabecera de marca con el mismo degradado que el login.
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [primary, deep],
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.antiAlias,
                            children: [
                              Positioned(
                                right: -60,
                                top: -70,
                                child: _Glow(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    size: 220),
                              ),
                              Positioned(
                                left: -70,
                                bottom: -80,
                                child: _Glow(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    size: 200),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: AppSpace.xxl, horizontal: AppSpace.xl),
                                child: Column(
                                  children: [
                                    AnimatedBuilder(
                                      animation: _ambient,
                                      builder: (context, child) => Transform.translate(
                                        offset: Offset(
                                          0,
                                          math.sin(_ambient.value * 2 * math.pi) * 5,
                                        ),
                                        child: child,
                                      ),
                                      child: _Logo(size: 92),
                                    ),
                                    const SizedBox(height: AppSpace.lg),
                                    Text(
                                      kAppName,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 21,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpace.xs),
                                    Text(
                                      'Todo tu colegio, en un solo lugar.',
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.82),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Cuerpo: spinner → listo / error.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.xl, AppSpace.xl, AppSpace.xl, AppSpace.xl,
                          ),
                          child: AnimatedSwitcher(
                            duration: AppDurations.slow,
                            switchInCurve: Curves.easeOut,
                            child: _phase == 'waiting'
                                ? _buildWaiting(theme, primary)
                                : _buildDone(theme, colors, primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWaiting(ThemeData theme, Color primary) {
    return Column(
      key: const ValueKey('waiting'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 54,
          height: 54,
          child: CircularProgressIndicator(
            strokeWidth: 3.5,
            color: primary,
            backgroundColor: primary.withValues(alpha: 0.12),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        AnimatedSwitcher(
          duration: AppDurations.normal,
          child: Text(
            _message,
            key: ValueKey(_message),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          'Estamos descargando tus datos. Esto puede tardar unos segundos.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildDone(ThemeData theme, AppColors colors, Color primary) {
    final ok = _phase == 'ready';
    final color = ok ? colors.success : colors.warning;
    return Column(
      key: const ValueKey('done'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.14),
          ),
          child: AppIcon(
            ok ? Icons.check_rounded : Icons.cloud_off_outlined,
            color: color,
            size: 32,
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        Text(
          ok ? 'Listo' : 'Modo sin conexión',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          _message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.xl),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _goToLogin,
            icon: const AppIcon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('Ir al inicio de sesión'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: AppRadius.inputBorder),
              textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ),
        ),
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, Colors.transparent],
        ),
      ),
    );
  }
}

/// Reutiliza el emblema del login sin acoplarse a su widget privado.
class _Logo extends StatelessWidget {
  final double size;
  const _Logo({this.size = 92});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(size * 0.12),
        child: Image.asset(
          'assets/icons/English ELA Academy Icon.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => AppIcon(
            Icons.school_rounded,
            size: size * 0.5,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
