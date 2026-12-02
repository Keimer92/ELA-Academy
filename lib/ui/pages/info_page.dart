import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart' show kAppName;
import '../../services/app_version.dart';
import '../design/app_badge.dart';
import '../design/app_card.dart';
import '../design/app_tokens.dart';

class InfoPage extends ConsumerWidget {
  const InfoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Hero(),
                const SizedBox(height: AppSpace.xl),
                SectionCard(
                  title: 'Tecnologías',
                  subtitle: 'Stack con el que está construida la aplicación',
                  icon: Icons.layers_outlined,
                  padding: EdgeInsets.zero,
                  child: const _TechList(),
                ),
                const SizedBox(height: AppSpace.xl),
                const _Footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl, vertical: AppSpace.xxl),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [cs.primary, cs.primary.withValues(alpha: 0.70)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: cs.primary.withValues(alpha: 0.28),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: const Icon(Icons.school_rounded, size: 42, color: Colors.white),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            kAppName,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          // Misma fuente que el instalador y los manifiestos: `version:` de
          // pubspec.yaml, que se empaqueta como asset (ver AppVersion).
          FutureBuilder<String>(
            future: AppVersion.loadLabel(),
            builder: (context, snap) {
              final version = snap.data;
              if (version == null) return const SizedBox(height: 24);
              return AppBadge.info('Versión $version', icon: Icons.tag_rounded);
            },
          ),
          const SizedBox(height: AppSpace.lg),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              'Sistema de gestión escolar integral. Administración de estudiantes, '
              'profesores, niveles, pagos, asistencia y calificaciones.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TechList extends StatelessWidget {
  const _TechList();

  static const _items = <(IconData, String, String)>[
    (Icons.flutter_dash, 'Flutter', 'Framework multiplataforma'),
    (Icons.code, 'Dart', 'Lenguaje de programación'),
    (Icons.storage, 'SQLite', 'Base de datos local'),
    (Icons.cloud_outlined, 'Cloudflare D1', 'Base de datos cloud compartida'),
    (Icons.alt_route, 'Riverpod', 'Manejo de estado'),
    (Icons.map_outlined, 'GoRouter', 'Enrutamiento declarativo'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (var i = 0; i < _items.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              indent: 68,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          _TechRow(
            icon: _items[i].$1,
            name: _items[i].$2,
            description: _items[i].$3,
          ),
        ],
      ],
    );
  }
}

class _TechRow extends StatelessWidget {
  const _TechRow({
    required this.icon,
    required this.name,
    required this.description,
  });

  final IconData icon;
  final String name;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md + 2,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.inputBorder,
            ),
            child: Icon(icon, size: 18, color: cs.primary),
          ),
          const SizedBox(width: AppSpace.md + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  description,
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

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      children: [
        Divider(color: cs.outlineVariant.withValues(alpha: 0.5)),
        const SizedBox(height: AppSpace.lg),
        Text(
          'Hecho por Pedro Luis Barrera Arostegui (Keimer)',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          '© ${DateTime.now().year} $kAppName',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}
