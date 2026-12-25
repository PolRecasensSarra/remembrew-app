import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import 'grouped_card.dart';

/// Every roaster of the Coffee DB, by name.
class AllRoastersScreen extends ConsumerWidget {
  const AllRoastersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roasters = ref.watch(allRoastersProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.roasters)),
      body: roasters == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                GroupedCard(
                  rowHeight: 60,
                  rows: [
                    for (final r in roasters)
                      GroupedRow(
                        key: ValueKey('roaster-${r.id}'),
                        onTap: () => context.pop(r),
                        leading: r.covers.isEmpty
                            ? const SizedBox(
                                width: 36,
                                height: 36,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.all(Radius.circular(8)),
                                  child: CoffeeThumbDrawing(),
                                ),
                              )
                            : CoffeeThumb(coffee: r.covers.first.toCoffee(), size: 36, radius: 8),
                        title: r.name,
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
