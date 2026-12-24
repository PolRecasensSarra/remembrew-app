import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/countries.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// Shown in the library in place of the list while the search field is open
/// and empty: recent searches, and suggestions from the user's own coffees.
class SearchSuggestions extends ConsumerWidget {
  const SearchSuggestions({super.key, required this.onPick, required this.onRecent});

  /// Puts a suggestion in the search field.
  final ValueChanged<String> onPick;

  /// Runs a recent search again.
  final ValueChanged<String> onRecent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recents = ref.watch(recentSearchesProvider);
    final roasters = ref.watch(roastersProvider).value ?? const [];
    final countries = ref.watch(usedCountriesProvider).value ?? const [];
    final notes = ref.watch(tastingNotesProvider).value ?? const [];
    final recentNotifier = ref.read(recentSearchesProvider.notifier);

    if (recents.isEmpty && roasters.isEmpty && countries.isEmpty && notes.isEmpty) {
      return EmptyState(
        icon: Icons.search,
        title: l10n.searchLibrary,
        message: l10n.searchLibraryInfo,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recents.isNotEmpty) ...[
            _Header(l10n.recent, action: TextButton(
              onPressed: recentNotifier.clear,
              child: Text(l10n.clear),
            )),
            for (final r in recents)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => onRecent(r),
                trailing: IconButton(
                  tooltip: l10n.removeFromRecent,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => recentNotifier.remove(r),
                ),
              ),
          ],
          if (roasters.isNotEmpty)
            _ChipSection(
              title: l10n.roasters,
              chips: [for (final r in roasters) (r, r)],
              onPick: onPick,
            ),
          if (countries.isNotEmpty)
            _ChipSection(
              title: l10n.origins,
              chips: [
                for (final c in countries)
                  ('${countryByCode(c)?.flag ?? ''} ${countryName(c)}'.trim(), countryName(c)),
              ],
              onPick: onPick,
            ),
          if (notes.isNotEmpty)
            _ChipSection(
              title: l10n.tastingNotes,
              chips: [for (final n in noteLabels(notes)) (n, n)],
              onPick: onPick,
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            Expanded(
              child: Text(title,
                  style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

/// A titled group of suggestion chips. Long groups show the first
/// [collapsedCount] chips and a chip to reveal the rest.
class _ChipSection extends StatefulWidget {
  const _ChipSection({required this.title, required this.chips, required this.onPick});
  final String title;

  /// (label shown, text searched).
  final List<(String, String)> chips;
  final ValueChanged<String> onPick;

  static const collapsedCount = 12;

  @override
  State<_ChipSection> createState() => _ChipSectionState();
}

class _ChipSectionState extends State<_ChipSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.chips;
    // Hiding a single chip behind "+1 more" saves nothing.
    final collapsible = all.length > _ChipSection.collapsedCount + 1;
    final shown = collapsible && !_expanded ? all.take(_ChipSection.collapsedCount) : all;
    final hidden = all.length - _ChipSection.collapsedCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(widget.title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, value) in shown)
                ActionChip(label: Text(label), onPressed: () => widget.onPick(value)),
              if (collapsible)
                ActionChip(
                  avatar: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
                  label: Text(_expanded ? l10n.showLess : l10n.hiddenMore(hidden)),
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
