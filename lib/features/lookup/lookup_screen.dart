import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/remote/lookup_result.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import '../library/coffee_card.dart';

/// Search a coffee by name in the library and in public databases.
class LookupScreen extends ConsumerStatefulWidget {
  const LookupScreen({super.key, this.initialQuery});
  final String? initialQuery;

  @override
  ConsumerState<LookupScreen> createState() => _LookupScreenState();
}

class _SourceState {
  bool loading = false;
  String? error;
  List<LookupResult> results = const [];
}

class _LookupScreenState extends ConsumerState<LookupScreen> {
  late final _query = TextEditingController(text: widget.initialQuery ?? '');
  List<CoffeeListItem> _local = const [];
  final _off = _SourceState();
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(catalogSyncProvider)?.syncIfStale());
    if (_query.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.length < 2) return;
    FocusScope.of(context).unfocus();
    setState(() => _searched = true);

    ref.read(repositoryProvider).search(CoffeeFilter(query: q)).then((r) {
      if (mounted) setState(() => _local = r);
    });

    Future<void> run(_SourceState s, Future<List<LookupResult>> Function() f) async {
      setState(() {
        s.loading = true;
        s.error = null;
      });
      try {
        final r = await f();
        if (mounted) setState(() => s.results = r);
      } on LookupException catch (e) {
        if (mounted) setState(() => s.error = e.message);
      } catch (e) {
        if (mounted) setState(() => s.error = '$e');
      } finally {
        if (mounted) setState(() => s.loading = false);
      }
    }

    await run(_off, () => ref.read(openFoodFactsProvider).searchByName(q));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search by name')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            controller: _query,
            autofocus: widget.initialQuery == null,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Coffee or roaster name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                  tooltip: 'Search', icon: const Icon(Icons.arrow_forward), onPressed: _search),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.pushReplacement('/add',
                  extra: LookupResult(
                      coffee: Coffee(name: _query.text.trim()),
                      source: LookupSource.manual)),
              icon: const Icon(Icons.edit_note),
              label: const Text('Not found? Enter it manually'),
            ),
          ),
          if (!_searched)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: EmptyState(
                icon: Icons.travel_explore,
                title: 'Find your coffee',
                message: 'We search your library and Open Food Facts.',
              ),
            ),
          if (_searched) ...[
            if (_local.isNotEmpty) ...[
              const SectionLabel('Already in my library'),
              for (final item in _local.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CoffeeCard(item: item),
                ),
            ],
            _SourceSection(title: 'Open Food Facts', state: _off),
          ],
        ],
      ),
    );
  }
}

class _SourceSection extends StatelessWidget {
  const _SourceSection({required this.title, required this.state});
  final String title;
  final _SourceState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(title,
            trailing: state.loading
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : null),
        if (state.error != null)
          Text(state.error!, style: TextStyle(color: Theme.of(context).colorScheme.error))
        else if (!state.loading && state.results.isEmpty)
          const Text('No results.')
        else
          for (final r in state.results) _ResultTile(result: r),
      ],
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({required this.result});
  final LookupResult result;

  @override
  Widget build(BuildContext context) {
    final c = result.coffee;
    final subtitle = [
      c.displayRoaster,
      if (c.origins.isNotEmpty) c.origins.map((o) => o.countryCode).whereType<String>().join('/'),
      ?c.processLabel,
      if (c.roasterNotes.isNotEmpty) c.roasterNotes.take(3).join(', '),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: result.imageUrl == null
              ? CoffeeThumb(coffee: c, size: 48, radius: 8)
              : Image.network(result.imageUrl!,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => CoffeeThumb(coffee: c, size: 48, radius: 8)),
        ),
        title: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: c.scaScore != null ? ScaBadge(score: c.scaScore!) : const Icon(Icons.chevron_right),
        onTap: () => context.pushReplacement('/add', extra: result),
      ),
    );
  }
}
