import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database.dart';
import '../components/confirm_dialog.dart';

const _defaultLevels = [
  '1er Nivel', '2do Nivel', '3er Nivel', '4to Nivel',
  '5to Nivel', '6to Nivel', '7mo Nivel', '8vo Nivel',
  '9no Nivel', '10mo Nivel',
];

bool _isDefault(String name) => _defaultLevels.contains(name);

class LevelsPage extends ConsumerStatefulWidget {
  const LevelsPage({super.key});

  @override
  ConsumerState<LevelsPage> createState() => _LevelsPageState();
}

class _LevelsPageState extends ConsumerState<LevelsPage> {
  List<LevelRecord> _levels = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    dataChangeCallbacks.add(_onDataChange);
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _levels = await getLevels();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _create() async {
    final name = await _showDialog(null);
    if (name != null) {
      await createLevel(name, _levels.length + 1);
      await _load();
    }
  }

  Future<void> _edit(LevelRecord l) async {
    final name = await _showDialog(l.name);
    if (name != null && name != l.name) {
      await updateLevel(l.id, name, l.displayOrder);
      await _load();
    }
  }

  Future<String?> _showDialog(String? initial) async {
    final ctrl = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(initial == null ? 'Nuevo Nivel' : 'Editar Nivel'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            hintText: 'Ej: 11vo Nivel',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _delete(int id, String name) async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Eliminar nivel',
      message: '¿Eliminar el nivel $name?',
    );
    if (ok == true) {
      await deleteLevel(id);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final hp = isMobile ? 12.0 : 24.0;

        return Scaffold(
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hp, isMobile ? 8 : 24, hp, 0),
                child: Row(
                  children: [
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _create,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Nuevo Nivel'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: isMobile
                    ? (_loading
                        ? const Center(child: CircularProgressIndicator())
                        : _levels.isEmpty
                            ? _buildEmpty()
                            : _buildLevelCardList(theme))
                    : Padding(
                        padding: EdgeInsets.symmetric(horizontal: hp),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : _levels.isEmpty
                                  ? _buildEmpty()
                                  : _buildTable(theme),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmpty() {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.layers_outlined, size: 30, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 16),
          Text('No hay niveles registrados',
              style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(150))),
        ],
      ),
    );
  }

  Widget _buildLevelCardList(ThemeData theme) {
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _levels.length,
      itemBuilder: (context, i) {
        final l = _levels[i];
        final isDef = _isDefault(l.name);
        return Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('${l.displayOrder}',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: theme.colorScheme.primary)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      if (isDef)
                        Text('Predeterminado', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withAlpha(120))),
                    ],
                  ),
                ),
                if (!isDef) ...[
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Editar',
                    onPressed: () => _edit(l),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Eliminar',
                    onPressed: () => _delete(l.id, l.name),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTable(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 24,
              headingRowHeight: 48,
              dataRowMinHeight: 52,
              dataRowMaxHeight: 52,
              columns: const [
                DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Nombre', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Orden', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataColumn(label: Text('Acciones', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
              ],
              rows: _levels.map((l) {
                final isDef = _isDefault(l.name);
                return DataRow(
                  cells: [
                    DataCell(Text('${l.id}')),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(l.name,
                              style: TextStyle(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13)),
                        ),
                        if (isDef) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('Por defecto',
                                style: TextStyle(
                                    color: Colors.amber.shade800,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 10)),
                          ),
                        ],
                      ],
                    )),
                    DataCell(Text('${l.displayOrder}')),
                    DataCell(Row(
                      children: [
                        if (!isDef) ...[
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            tooltip: 'Editar',
                            onPressed: () => _edit(l),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            tooltip: 'Eliminar',
                            onPressed: () => _delete(l.id, l.name),
                          ),
                        ],
                      ],
                    )),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Text(
            '${_levels.length} nivel${_levels.length != 1 ? 'es' : ''}',
            style: TextStyle(color: theme.colorScheme.onSurface.withAlpha(150), fontSize: 13),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    dataChangeCallbacks.remove(_onDataChange);
    super.dispose();
  }

  void _onDataChange() {
    if (mounted) _load();
  }
}
