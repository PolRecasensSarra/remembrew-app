import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/countries.dart';
import '../../domain/enum_labels.dart';
import '../../l10n/l10n.dart';
import 'grouped_card.dart';

/// Every country of the Coffee DB, by continent.
class AllOriginsScreen extends ConsumerWidget {
  const AllOriginsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countries = ref.watch(allOriginsProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final groups = <Continent, List<String>>{};
    for (final (code, _) in countries ?? const <(String, int)>[]) {
      groups.putIfAbsent(countryByCode(code)!.continent, () => []).add(code);
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.origins)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          for (final continent in Continent.values.where(groups.containsKey)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Text(
                continent.label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            GroupedCard(
              rows: [
                for (final code in groups[continent]!)
                  GroupedRow(
                    key: ValueKey('origin-$code'),
                    onTap: () => context.pop(code),
                    leading: Text(countryByCode(code)!.flag, style: const TextStyle(fontSize: 22)),
                    title: countryName(code),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
