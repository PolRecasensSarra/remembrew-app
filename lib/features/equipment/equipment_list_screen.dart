import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/equipment.dart';
import '../common/widgets.dart';
import '../common/equipment_glyph.dart';

/// Recipes › Equipment.
class EquipmentListScreen extends ConsumerWidget {
  const EquipmentListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(equipmentListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My equipment')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNewEquipmentSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Add equipment'),
      ),
      body: list.when(
      skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (items) => items.isEmpty
            ? EmptyState(
                icon: Icons.coffee_maker_outlined,
                title: 'No equipment yet',
                message:
                    'Add the machines and brewers you use (super-automatic, espresso machine, V60, '
                    'French press…). Each one has its own settings, so your recipes match your gear.',
                action: FilledButton.icon(
                  onPressed: () => showNewEquipmentSheet(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Add equipment'),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  for (final e in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(child: equipmentGlyph(e.type)),
                          title: Text(e.name),
                          subtitle: Text([
                            e.type.label,
                            plural(e.params.length, 'setting'),
                            plural(e.drinks.length, 'drink'),
                            if ((e.grinder ?? '').isNotEmpty) 'Grinder: ${e.grinder}',
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/equipment/${e.id}'),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Lets the user pick a type; the editor opens prefilled with its template.
/// Completes with the id of the equipment saved, or null if there is none.
Future<int?> showNewEquipmentSheet(BuildContext context) async {
  final type = await showModalBottomSheet<EquipmentType>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('What kind of equipment?',
                  style: Theme.of(sheet).textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('It starts with typical settings. You can change everything.',
                  style: Theme.of(sheet).textTheme.bodySmall),
            ),
            for (final t in EquipmentType.values)
              ListTile(
                leading: equipmentGlyph(t),
                title: Text(t.label),
                subtitle: Text(_templateSummary(t)),
                onTap: () => Navigator.pop(sheet, t),
              ),
          ],
        ),
      ),
    ),
  );
  if (type == null || !context.mounted) return null;
  return context.push<int>('/equipment/new', extra: type);
}

String _templateSummary(EquipmentType t) {
  final tpl = templateFor(t);
  if (tpl.params.isEmpty) return 'Start empty and add your own settings';
  return tpl.params.map((p) => p.label).join(', ');
}
