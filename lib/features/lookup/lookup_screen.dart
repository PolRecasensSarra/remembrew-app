import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../data/catalog/upload_queue.dart';
import '../../data/db/catalog_database.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/models.dart';
import '../common/catalog_results.dart';
import '../common/widgets.dart';
import '../library/coffee_card.dart';
import '../library/filter_sheet.dart';
import '../scanner/owned_card.dart';

/// Search a coffee by name in the library and in the Coffee DB, while typing
/// or by filters.
/// The Coffee DB is the copy on the phone, so it works without a connection.
class LookupScreen extends ConsumerStatefulWidget {
  const LookupScreen({super.key, this.initialQuery, this.barcode});
  final String? initialQuery;

  /// Scanned, and no coffee has it: the one picked keeps it.
  final String? barcode;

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

  void _openEntry(CatalogEntry entry) {
    final code = widget.barcode;
    context.push(
      code == null
          ? '/catalog/${entry.id}'
          : '/catalog/${entry.id}?barcode=${Uri.encodeQueryComponent(code)}',
    );
  }

  /// The bag scanned is of a coffee of the library: the same card as when the
  /// scanner finds it. The barcode is only kept once an action is chosen.
  Future<void> _scannedOwned(Coffee coffee) async {
    final action = await showOwnedCard(context, ref, coffee);
    if (!mounted || (action != 'open' && action != 'buy')) return;
    await ref.read(repositoryProvider).addBarcode(coffee.id!, widget.barcode!);
    unawaited(ref.read(uploadQueueProvider)?.request(UploadTrigger.edited));
    if (!mounted) return;
    context.pushReplacement('/coffee/${coffee.id}${action == 'buy' ? '?purchase=1' : ''}');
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

    final offline =
        sync != null &&
        ref.watch(catalogStateProvider.select((s) => s.failure == CatalogSyncFailure.offline));

    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      // At its end, room for the offline pill.
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        32 + OfflineBanner.room + MediaQuery.paddingOf(context).bottom,
      ),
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
              message: 'We search your library and the catalog.',
            ),
          )
        else ...[
          if (_local.isNotEmpty) ...[
            const SectionLabel('Already in my library'),
            for (final item in _local.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CoffeeCard(
                  item: item,
                  onTap: widget.barcode == null ? null : () => _scannedOwned(item.coffee),
                ),
              ),
          ],
          if (sync != null) ..._catalogSection(context),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.pushReplacement(
              '/add',
              extra: Coffee(
                name: _query.text.trim(),
                packages: [CoffeePackage(barcode: widget.barcode)],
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
      body: Stack(
        fit: StackFit.expand,
        children: [
          sync == null ? list : RefreshIndicator(onRefresh: sync.sync, child: list),
          if (sync != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: OfflineBanner(offline: offline),
            ),
        ],
      ),
    );
  }

  /// Nothing at all, not even the title, when there is no copy and it could not
  /// be got.
  List<Widget> _catalogSection(BuildContext context) {
    final state = ref.watch(catalogStateProvider);
    if (!state.hasCopy && state.phase == CatalogSyncPhase.failed) return const [];
    return [
      const SectionLabel('Remembrew catalog'),
      if (state.hasCopy) ...[
        ..._results(context),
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

  List<Widget> _results(BuildContext context) {
    final found = _catalog;
    return [
      if (found == null)
        const SizedBox.shrink()
      else if (found.verifiedCount == 0 && found.unverifiedCount == 0)
        const Text('No results.')
      else
        CatalogResults(result: found, onOpen: _openEntry),
    ];
  }
}
