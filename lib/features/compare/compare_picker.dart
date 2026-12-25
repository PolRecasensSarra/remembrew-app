import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../lookup/lookup_screen.dart';
import 'compare_providers.dart';

/// Picks the coffee to compare [a] with. With [leaving], the coffee being
/// changed in an open comparison, it gives back the one picked; without it,
/// the comparison takes its place.
class ComparePicker extends ConsumerStatefulWidget {
  const ComparePicker({super.key, required this.a, this.leaving});
  final String a;
  final String? leaving;

  @override
  ConsumerState<ComparePicker> createState() => _ComparePickerState();
}

class _ComparePickerState extends ConsumerState<ComparePicker> {
  /// How many of the recently viewed are offered.
  static const _recent = 3;

  final _query = TextEditingController();
  Timer? _pause;

  /// Grows with each search, so that the answer of an old one is dropped.
  int _search = 0;

  /// Null while nothing is searched for.
  ({List<Coffee> library, List<Coffee> catalog})? _found;

  /// One letter is not enough.
  String get _text {
    final text = _query.text.trim();
    return text.length >= 2 ? text : '';
  }

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(catalogSyncProvider)?.syncIfStale());
  }

  @override
  void dispose() {
    _pause?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _changed() {
    _pause?.cancel();
    setState(() {
      if (_text.isEmpty) {
        _search++;
        _found = null;
      }
    });
    if (_text.isNotEmpty) _pause = Timer(LookupScreen.typingPause, _run);
  }

  Future<void> _run() async {
    final text = _text;
    if (text.isEmpty) return;
    final search = ++_search;
    final repo = ref.read(repositoryProvider);
    final database = ref.read(catalogDatabaseProvider);
    final library = await repo.search(CoffeeFilter(query: text));
    final catalog = await database?.search(text, excluding: await repo.libraryCatalogIds());
    if (!mounted || search != _search) return;
    setState(
      () => _found = (
        library: [for (final i in library) i.coffee],
        catalog: [
          for (final e in [...?catalog?.verified, ...?catalog?.unverified]) e.toCoffee(),
        ],
      ),
    );
  }

  void _pick(Coffee coffee) {
    final key = compareKeyOf(coffee);
    if (widget.leaving != null) {
      context.pop(key);
    } else {
      context.pushReplacement('/compare?a=${widget.a}&b=$key');
    }
  }

  @override
  Widget build(BuildContext context) {
    // What was found can change under the screen.
    ref.listen(catalogStateProvider.select((s) => (s.revision, s.hasCopy)), (_, _) => _run());
    ref.listen(dataRevisionProvider, (_, _) => _run());

    // The coffees already in the comparison are not offered.
    final sides = [
      for (final key in [widget.a, ?widget.leaving]) ref.watch(compareCoffeeProvider(key)),
    ];
    final choices = ref.watch(compareChoicesProvider).value;
    final ready = choices != null && !sides.any((s) => s.isLoading && !s.hasValue);
    final taken = {
      widget.a,
      ?widget.leaving,
      for (final s in sides)
        if (s.value?.coffee case final c?) compareKeyOf(c),
    };
    // Each coffee once, in the first group that has it.
    List<Coffee> fresh(Iterable<Coffee> coffees) => [
      for (final c in coffees)
        if (taken.add(compareKeyOf(c))) c,
    ];

    final found = _found;
    final List<(String, List<Coffee>)> groups;
    if (found != null) {
      groups = [
        (l10n.library, fresh(found.library)),
        (l10n.remembrewCatalog, fresh(found.catalog)),
      ];
    } else if (ready) {
      final recent = [
        for (final c in choices.recent)
          if (!taken.contains(compareKeyOf(c))) c,
      ].take(_recent);
      groups = [
        (l10n.recentlyViewed, fresh(recent)),
        (l10n.wishlist, fresh(choices.wishlist)),
        (l10n.library, fresh(choices.library)),
      ];
    } else {
      groups = const [];
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.compareWith)),
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            sliver: SliverToBoxAdapter(
              child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onChanged: (_) => _changed(),
                decoration: InputDecoration(
                  hintText: l10n.searchAnyCoffee,
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: l10n.clearSearch,
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _query.clear();
                            _changed();
                          },
                        ),
                ),
              ),
            ),
          ),
          for (final (title, coffees) in groups)
            if (coffees.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(child: SectionLabel(title)),
              ),
              SliverList.builder(
                itemCount: coffees.length,
                itemBuilder: (_, i) =>
                    _CoffeeRow(coffee: coffees[i], onTap: () => _pick(coffees[i])),
              ),
            ],
          if (found == null && !ready)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            ),
          if (found != null && groups.every((g) => g.$2.isEmpty))
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              sliver: SliverToBoxAdapter(child: Text(l10n.noResults)),
            ),
          SliverPadding(
            padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

class _CoffeeRow extends StatelessWidget {
  const _CoffeeRow({required this.coffee, required this.onTap});
  final Coffee coffee;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final t = Theme.of(context).textTheme;
    final countries = {for (final o in c.origins) ?o.countryCode}.map(countryName);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            CoffeeThumb(coffee: c, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [c.displayRoaster, ...countries].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (c.rating case final rating?) ...[
              const SizedBox(width: 8),
              RatingNumber(rating: rating),
            ],
          ],
        ),
      ),
    );
  }
}
