import 'package:material_ui/material_ui.dart';

import '../../database/database.dart' show kAppName;
import '../../services/app_version.dart';
import '../../services/logo_store.dart';
import '../../services/update_service.dart';
import '../components/update_dialog.dart';
import '../design/app_card.dart';
import '../design/app_snack.dart';
import '../design/app_tokens.dart';
import '../design/app_icons.dart';

class InfoPage extends StatelessWidget {
  const InfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final hPad = isMobile ? AppSpace.lg : AppSpace.xxl;

    return Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          hPad,
          isMobile ? AppSpace.lg : AppSpace.xl,
          hPad,
          AppSpace.xxl,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Hero(isMobile: isMobile),
                const SizedBox(height: AppSpace.lg),
                const _UpdatesCard(),
                const SizedBox(height: AppSpace.xl),
                const _Stats(),
                const SizedBox(height: AppSpace.xl),
                const _TechSection(),
                const SizedBox(height: AppSpace.xl),
                const _Credits(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────── HERO ───────────────────────────

class _Hero extends StatefulWidget {
  const _Hero({required this.isMobile});
  final bool isMobile;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  /// La versión sale de `pubspec.yaml` (ver `AppVersion`), no se escribe a mano.
  late final Future<String> _version = AppVersion.loadLabel();

  @override
  Widget build(BuildContext context) {
    final isMobile = widget.isMobile;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final logo = _AppLogo(size: isMobile ? 76 : 92);
    final text = Column(
      crossAxisAlignment:
          isMobile ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          kAppName,
          textAlign: isMobile ? TextAlign.center : TextAlign.start,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          'Gestión escolar integral, simple y siempre disponible.',
          textAlign: isMobile ? TextAlign.center : TextAlign.start,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: Colors.white.withValues(alpha: 0.86),
            height: 1.45,
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          alignment: isMobile ? WrapAlignment.center : WrapAlignment.start,
          children: [
            FutureBuilder<String>(
              future: _version,
              builder: (context, snap) {
                final v = snap.data;
                return _GlassChip(
                  icon: Icons.tag_rounded,
                  label: v == null ? 'Versión' : 'Versión $v',
                );
              },
            ),
            const _GlassChip(
              icon: Icons.devices_rounded,
              label: 'Windows · Android · Linux',
            ),
            const _GlassChip(
              icon: Icons.cloud_done_outlined,
              label: 'Sincronizado',
            ),
          ],
        ),
      ],
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.dialog),
        gradient: LinearGradient(
          colors: [
            cs.primary,
            Color.lerp(cs.primary, cs.tertiary, 0.45) ?? cs.primary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: cs.primary.withValues(alpha: 0.28),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(top: -50, right: -30, child: _Bubble(size: 180, alpha: 0.10)),
          Positioned(bottom: -70, left: -40, child: _Bubble(size: 210, alpha: 0.07)),
          Padding(
            padding: EdgeInsets.all(isMobile ? AppSpace.xl : AppSpace.xxl),
            child: isMobile
                ? Column(
                    children: [
                      logo,
                      const SizedBox(height: AppSpace.lg),
                      text,
                    ],
                  )
                : Row(
                    children: [
                      logo,
                      const SizedBox(width: AppSpace.xxl),
                      Expanded(child: text),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.size, required this.alpha});
  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: alpha),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Logo real de la app: el subido en Configuración o el icono empaquetado.
class _AppLogo extends StatelessWidget {
  const _AppLogo({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: LogoStore.value,
      builder: (context, logo, _) {
        final bytes = LogoStore.bytesOf(logo);
        return Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(size * 0.26),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: size * 0.18,
                offset: Offset(0, size * 0.06),
              ),
            ],
          ),
          child: bytes != null
              ? Image.memory(bytes, fit: BoxFit.cover)
              : Image.asset('assets/icons/English ELA Academy Icon.png', fit: BoxFit.cover),
        );
      },
    );
  }
}

// ─────────────────────────── STATS ───────────────────────────

class _Stats extends StatelessWidget {
  const _Stats();

  static const _items = <_Stat>[
    _Stat(
      icon: Icons.storage_rounded,
      label: 'Base local',
      value: 'SQLite',
      hint: 'Funciona sin conexión',
    ),
    _Stat(
      icon: Icons.cloud_done_outlined,
      label: 'Nube',
      value: 'Cloudflare D1',
      hint: 'Datos compartidos',
    ),
    _Stat(
      icon: Icons.system_update_alt_rounded,
      label: 'Actualizaciones',
      value: 'Automáticas',
      hint: 'Windows, Android y Linux',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 720 ? 3 : (c.maxWidth >= 480 ? 2 : 1);
        const spacing = AppSpace.md;
        final w = (c.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final s in _items)
              SizedBox(width: w, child: _StatCard(stat: s)),
          ],
        );
      },
    );
  }
}

class _Stat {
  const _Stat({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
  });
  final IconData icon;
  final String label;
  final String value;
  final String hint;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.stat});
  final _Stat stat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.inputBorder,
            ),
            child: AppIcon(stat.icon, size: 22, color: cs.primary),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  stat.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  stat.value,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  stat.hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── TECNOLOGÍAS ───────────────────────────

class _Tech {
  const _Tech(this.icon, this.name, this.description);
  final IconData icon;
  final String name;
  final String description;
}

class _TechSection extends StatelessWidget {
  const _TechSection();

  static const _items = <_Tech>[
    _Tech(Icons.flutter_dash, 'Flutter', 'Interfaz multiplataforma'),
    _Tech(Icons.code_rounded, 'Dart', 'Lenguaje de la aplicación'),
    _Tech(Icons.storage_rounded, 'SQLite', 'Base de datos local'),
    _Tech(Icons.cloud_outlined, 'Cloudflare D1', 'Base compartida en la nube'),
    _Tech(Icons.alt_route_rounded, 'Riverpod', 'Estado de la aplicación'),
    _Tech(Icons.map_outlined, 'GoRouter', 'Navegación declarativa'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppIcon(Icons.layers_outlined, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: AppSpace.sm),
            Text(
              'Tecnologías',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 760 ? 3 : (c.maxWidth >= 500 ? 2 : 1);
            const spacing = AppSpace.md;
            final w = (c.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final t in _items)
                  SizedBox(width: w, child: _TechCard(tech: t)),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _TechCard extends StatelessWidget {
  const _TechCard({required this.tech});
  final _Tech tech;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.inputBorder,
            ),
            child: AppIcon(tech.icon, size: 20, color: cs.primary),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            tech.name,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            tech.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── CRÉDITOS ───────────────────────────

class _Credits extends StatelessWidget {
  const _Credits();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      child: Column(
        children: [
          AppIcon(Icons.favorite_rounded, size: 20, color: cs.primary),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Hecho por Pedro Luis Barrera Arostegui (Keimer)',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            '© ${DateTime.now().year} $kAppName',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ────────────────────── ACTUALIZACIONES ──────────────────────

/// Versión instalada + comprobación manual. La versión sale de `pubspec.yaml`
/// (`AppVersion`), la misma fuente que usa el actualizador.
class _UpdatesCard extends StatefulWidget {
  const _UpdatesCard();

  @override
  State<_UpdatesCard> createState() => _UpdatesCardState();
}

class _UpdatesCardState extends State<_UpdatesCard> {
  String _version = '';
  UpdateInfo? _remote;
  DateTime? _lastCheck;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final label = await AppVersion.loadLabel();
    final last = await UpdateService.lastCheck();
    if (!mounted) return;
    setState(() {
      _version = label;
      _lastCheck = last;
    });
    // El manifiesto remoto puede tardar (o fallar sin conexión): se pinta
    // aparte para no dejar la tarjeta en blanco mientras tanto.
    final remote = await UpdateService.fetchLatest();
    if (mounted && remote != null) setState(() => _remote = remote);
  }

  String _since(DateTime? d) {
    if (d == null) return 'Aún no se ha comprobado';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'Comprobada hace un momento';
    if (diff.inMinutes < 60) return 'Comprobada hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Comprobada hace ${diff.inHours} h';
    return 'Comprobada hace ${diff.inDays} d';
  }

  Future<void> _check() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await UpdateService.check(force: true);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.latest != null) _remote = result.latest;
      if (result.status != UpdateStatus.error) _lastCheck = DateTime.now();
    });
    if (result.status == UpdateStatus.error) {
      AppSnack.error(
        context,
        result.error ?? 'No se pudo comprobar la actualización.',
      );
      return;
    }
    if (result.status == UpdateStatus.upToDate) {
      await showUpToDateDialog(context, versionLabel: _version);
      return;
    }
    await showUpdateDialog(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final info = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: cs.primary.withValues(alpha: 0.10),
            borderRadius: AppRadius.inputBorder,
          ),
          child: AppIcon(
            Icons.system_update_alt_rounded,
            size: 20,
            color: cs.primary,
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _version.isEmpty ? 'Instalada' : 'Instalada $_version',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                _remote == null
                    ? 'Publicada: sin datos del servidor'
                    : 'Publicada: ${_remote!.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              Text(
                _since(_lastCheck),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final button = FilledButton.tonal(
      onPressed: _busy ? null : _check,
      child: _busy
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text(
              'Buscar actualizaciones',
              style: TextStyle(fontSize: 12),
            ),
    );

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 460) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                info,
                const SizedBox(height: AppSpace.sm),
                SizedBox(width: double.infinity, child: button),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: AppSpace.md),
              button,
            ],
          );
        },
      ),
    );
  }
}
