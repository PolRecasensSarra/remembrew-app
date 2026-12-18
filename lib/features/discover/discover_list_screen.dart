import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../common/catalog_tile.dart';
import '../common/widgets.dart';

/// All the coffees of a roaster, a country or a brew method.
class DiscoverListScreen extends ConsumerWidget {
  DiscoverListScreen.roaster(String id, {super.key}) : kind = DiscoverRoasterList(id);
  DiscoverListScreen.origin(String code, {super.key}) : kind = DiscoverOriginList(code);
  DiscoverListScreen.method(String name, {super.key}) : kind = DiscoverMethodList(name);

  final DiscoverListKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(discoverListProvider(kind));
    final data = list.value;
    return Scaffold(
      appBar: AppBar(title: Text(data?.title ?? '')),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : data.coffees.isEmpty
          ? const EmptyState(icon: Icons.coffee, title: 'No coffees')
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                for (final e in data.coffees)
                  CatalogCoffeeTile(
                    entry: e,
                    inLibrary: data.inLibrary.contains(e.id),
                    onTap: () => context.push('/catalog/${e.id}'),
                  ),
              ],
            ),
    );
  }
}
