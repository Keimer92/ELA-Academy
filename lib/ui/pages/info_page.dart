import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/app_version.dart';

class InfoPage extends ConsumerWidget {
  const InfoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final hp = isMobile ? 16.0 : 40.0;
    return Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 0 : 40, vertical: isMobile ? 0 : 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Hero(theme: theme, flat: isMobile),
            SizedBox(height: isMobile ? 20 : 32),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hp),
              child: _sectionHeader(theme, 'Tecnologías'),
            ),
            const SizedBox(height: 10),
            _TechList(theme: theme, flat: isMobile),
            SizedBox(height: isMobile ? 28 : 40),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hp),
              child: Column(
                children: [
                  Divider(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: 16),
                  Text(
                    'Hecho por Pedro Luis Barrera Arostegui (Keimer)',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '© ${DateTime.now().year} ELA Academy',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(ThemeData theme, String text) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 16,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
            color: theme.colorScheme.primary,
          ),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  final ThemeData theme;
  final bool flat;
  const _Hero({required this.theme, required this.flat});

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: EdgeInsets.symmetric(vertical: flat ? 28 : 40, horizontal: flat ? 16 : 32),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.school, size: 40, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 18),
          Text('ELA Academy',
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          FutureBuilder<String>(
            future: AppVersion.load(),
            builder: (context, snap) {
              final version = snap.data;
              if (version == null) return const SizedBox(height: 26);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('Versión $version',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600)),
              );
            },
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              'Sistema de gestión escolar integral. Administración de estudiantes, '
              'profesores, niveles, pagos, asistencia y calificaciones.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );

    if (flat) {
      return Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
        ),
        child: content,
      );
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      color: theme.colorScheme.surface,
      child: content,
    );
  }
}

class _TechList extends StatelessWidget {
  final ThemeData theme;
  final bool flat;
  const _TechList({required this.theme, required this.flat});

  static const _items = <(IconData, String, String)>[
    (Icons.flutter_dash, 'Flutter', 'Framework multiplataforma'),
    (Icons.code, 'Dart', 'Lenguaje de programación'),
    (Icons.storage, 'SQLite', 'Base de datos local'),
    (Icons.cloud, 'Cloudflare D1', 'Base de datos cloud compartida'),
    (Icons.alt_route, 'Riverpod', 'Manejo de estado'),
    (Icons.map, 'GoRouter', 'Enrutamiento declarativo'),
  ];

  @override
  Widget build(BuildContext context) {
    final body = Column(
      children: [
        for (var i = 0; i < _items.length; i++) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.only(left: flat ? 16 : 74),
              child: Divider(
                  height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
            ),
          _TechRow(
            theme: theme,
            icon: _items[i].$1,
            name: _items[i].$2,
            description: _items[i].$3,
            flat: flat,
          ),
        ],
      ],
    );

    if (flat) {
      return Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
            bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
        ),
        child: body,
      );
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

class _TechRow extends StatelessWidget {
  final ThemeData theme;
  final IconData icon;
  final String name;
  final String description;
  final bool flat;

  const _TechRow({
    required this.theme,
    required this.icon,
    required this.name,
    required this.description,
    required this.flat,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: flat ? 16 : 24, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text(description,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
