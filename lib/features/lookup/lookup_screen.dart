import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../data/db/catalog_database.dart';
import '../../data/remote/lookup_result.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import '../library/coffee_card.dart';
import '../library/filter_sheet.dart';

/// Search a coffee by name in the library and in the Coffee DB, while typing
/// or by filters.
/// The Coffee DB is the copy on the phone, so it works without a connection.
class LookupScreen extends ConsumerStatefulWidget {
  const LookupScreen({super.key, this.initialQuery});
  final String? initialQuery;

  /// How long typing has to stop before searching.
  static const typingPause = Duration(milliseconds: 250);

  @override
  ConsumerState<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends ConsumerState<LookupScreen> {
  late final _query = TextEditingController(text: widget.initialQuery ?? '');
  late String _typed;
  Timer? _pause;

  /// Grows with each search, so that the answer of an old one is dropped.
  int _search = 0;
  List<CoffeeListItem> _local = const [];

  /// Null until the Coffee DB has answered.
  CatalogSearchResult? _catalog;
  bool _unverified = false;

  /// Its own filters, not the library's; gone with the screen.
  CoffeeFilter _filter = const CoffeeFilter();

  /// What is searched for: one letter is not enough.
  String get _text {
    final text = _query.text.trim();
    return text.length >= 2 ? text : '';
  }

  bool get _searching => _text.isNotEmpty || _filter.activeCount > 0;

  @override
  void initState() {
    super.initState();
    _typed = _query.text;
    unawaited(ref.read(catalogSyncProvider)?.syncIfStale());
    _run();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _query.dispose();
    super.dispose();
  }

  /// The text also "changes" when only the cursor moves.
  void _changed(String text) {
    if (text == _typed) return;
    _typed = text;
    _pause?.cancel();
    setState(() {
      if (!_searching) _forget();
    });
    if (_searching) _pause = Timer(LookupScreen.typingPause, _run);
  }

  void _filtered(CoffeeFilter filter) {
    if (!mounted) return;
    _pause?.cancel();
    setState(() {
      _filter = filter;
      if (!_searching) _forget();
    });
    _run();
  }

  void _openFilters() {
    // Closing the sheet would bring the keyboard back otherwise.
    FocusManager.instance.primaryFocus?.unfocus();
    showFilterSheet(
      context,
      kind: FilterSheetKind.catalog,
      initial: _filter,
      onApply: _filtered,
    );
  }

  void _forget() {
    _search++;
    _local = const [];
    _catalog = null;
  }

  Future<void> _run() async {
    if (!_searching) return;
    final search = ++_search;
    final q = _text;
    final filter = _filter;
    final repo = ref.read(repositoryProvider);
    final database = ref.read(catalogDatabaseProvider);
    final local = await repo.search(filter.copyWith(query: q, shelf: ShelfView.library));
    final catalog = database == null
        ? null
        : await database.search(q, filter: filter, excluding: await repo.libraryCatalogIds());
    if (!mounted || search != _search) return;
    setState(() {
      _local = local;
      _catalog = catalog;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(catalogSyncProvider);
    // What was found can change under the screen.
    ref.listen(catalogStateProvider.select((s) => (s.revision, s.hasCopy)), (_, _) => _run());
    ref.listen(dataRevisionProvider, (_, _) => _run());

    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        TextField(
          controller: _query,
          autofocus: widget.initialQuery == null,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          decoration: InputDecoration(
            hintText: 'Coffee or roaster name',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _query.clear();
                      _changed('');
                    },
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FiltersChip(count: _filter.activeCount, onPressed: _openFilters),
          ),
        ),
        if (!_searching)
          const Padding(
            padding: EdgeInsets.only(top: 48),
            child: EmptyState(
              icon: Icons.travel_explore,
              title: 'Find your coffee',
              message: 'We search your library and the Coffee DB.',
            ),
          )
        else ...[
          if (_local.isNotEmpty) ...[
            const SectionLabel('Already in my library'),
            for (final item in _local.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CoffeeCard(item: item),
              ),
          ],
          if (sync != null) ..._catalogSection(context, sync),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.pushReplacement(
              '/add',
              extra: LookupResult(
                coffee: Coffee(name: _query.text.trim()),
                source: LookupSource.manual,
              ),
            ),
            icon: const Icon(Icons.edit_note),
            label: const Text('Not found? Enter it manually'),
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Search by name')),
      body: sync == null ? list : RefreshIndicator(onRefresh: sync.sync, child: list),
    );
  }

  List<Widget> _catalogSection(BuildContext context, CatalogSync sync) {
    final state = ref.watch(catalogStateProvider);
    return [
      const SectionLabel('Remembrew Coffee DB'),
      if (state.hasCopy)
        ..._results(context, state)
      else if (state.phase == CatalogSyncPhase.failed) ...[
        Text(
          state.failure == CatalogSyncFailure.offline
              ? 'Connect to the internet once to get the coffees. After that, search works '
                    'offline too.'
              : "Couldn't get the coffees.",
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(onPressed: sync.sync, child: const Text('Try again')),
        ),
      ] else
        const Row(
          children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Expanded(child: Text('Getting the coffees for the first time…')),
          ],
        ),
    ];
  }

  List<Widget> _results(BuildContext context, CatalogSyncState state) {
    final theme = Theme.of(context);
    final found = _catalog;
    final checked = state.checkedAt;
    return [
      if (state.failure != null && checked != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${state.failure == CatalogSyncFailure.offline ? 'Offline' : "Couldn't update"}'
            ' · updated ${DateFormat('MMM d').format(checked)}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      if (found == null)
        const SizedBox.shrink()
      else if (found.verifiedCount == 0 && found.unverifiedCount == 0)
        const Text('No results.')
      else if (found.verifiedCount == 0) ...[
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('No verified coffees match. These are waiting for review.'),
        ),
        for (final entry in found.unverified) _CatalogTile(entry: entry),
      ] else ...[
        if (found.unverifiedCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: Text('Include unverified · ${found.unverifiedCount}'),
                selected: _unverified,
                onSelected: (on) => setState(() => _unverified = on),
              ),
            ),
          ),
        for (final entry in found.verified) _CatalogTile(entry: entry),
        if (_unverified)
          for (final entry in found.unverified) _CatalogTile(entry: entry),
      ],
    ];
  }
}

class _CatalogTile extends StatelessWidget {
  const _CatalogTile({required this.entry});
  final CatalogEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = entry.toCoffee();
    final verified = entry.coffee.verified;
    final countries = {for (final o in c.origins) ?o.countryCode}.map(countryName).join('/');
    final subtitle = Text(
      [c.displayRoaster, if (countries.isNotEmpty) countries, ?c.processLabel].join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    return Card(
      key: ValueKey(entry.id),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CoffeeThumb(coffee: c, size: 48, radius: 8),
        title: Row(
          children: [
            Flexible(child: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            if (verified) ...const [SizedBox(width: 6), VerifiedIcon(size: 18)],
          ],
        ),
        subtitle: verified
            ? subtitle
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [subtitle, const SizedBox(height: 4), const UnverifiedTag()],
              ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/catalog/${entry.id}'),
      ),
    );
  }
}
