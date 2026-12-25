import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/equipment.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../common/equipment_glyph.dart';

/// Recipes › Equipment.
class EquipmentListScreen extends ConsumerWidget {
  const EquipmentListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(equipmentListProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.myEquipment)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNewEquipmentSheet(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.addEquipment),
      ),
      body: list.when(
      skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (items) => items.isEmpty
            ? EmptyState(
                icon: Icons.coffee_maker_outlined,
                title: l10n.noEquipment,
                message:
                    l10n.noEquipmentInfo,
                action: FilledButton.icon(
                  onPressed: () => showNewEquipmentSheet(context),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.addEquipment),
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
                            l10n.settingsCount(e.params.length),
                            l10n.drinksCount(e.drinks.length),
                            if ((e.grinder ?? '').isNotEmpty) l10n.grinderNamed(e.grinder!),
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
              child: Text(l10n.whatKindOfEquipment,
                  style: Theme.of(sheet).textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(l10n.startsTypical,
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
  if (tpl.params.isEmpty) return l10n.startsEmpty;
  return tpl.params.map((p) => p.title).join(', ');
}
