import 'package:flutter/material.dart';

import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits, catalogVarieties;
import '../../domain/duplicate_keys.dart' show normalizeText;
import '../../domain/varieties.dart';
import '../../l10n/l10n.dart';

/// Known varieties to offer for what is being typed, best first: those that
/// start with it, then those that contain it. Case and accents don't matter,
/// and the ones in [chosen] are left out.
List<String> suggestVarieties(String typed, List<String> chosen, {int max = 4}) {
  final q = normalizeText(typed);
  if (q.isEmpty) return const [];
  final taken = {for (final v in chosen) normalizeText(v)};
  final starts = <String>[], contains = <String>[];
  for (final v in catalogVarieties) {
    final n = normalizeText(v);
    if (taken.contains(n)) continue;
    if (n.startsWith(q)) {
      starts.add(v);
    } else if (n.contains(q)) {
      contains.add(v);
    }
  }
  return [...starts, ...contains].take(max).toList();
}

/// The varieties of one origin: a chip with × for each, and a field to type
/// more. A comma, Enter or leaving the field turns the text into chips;
/// known varieties are suggested while typing.
///
/// Text not yet turned into a chip stays in [input], so the form can save it.
class VarietyField extends StatefulWidget {
  const VarietyField({super.key, required this.chosen, required this.input});
  final ValueNotifier<List<String>> chosen;
  final TextEditingController input;

  @override
  State<VarietyField> createState() => _VarietyFieldState();
}

class _VarietyFieldState extends State<VarietyField> {
  static final _ends = RegExp(r'[,;\n\r]');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) _commit(widget.input.text);
  }

  void _commit(String text) {
    if (text.isEmpty) return;
    widget.input.clear();
    // A lone separator is not a variety.
    if (normalizeText(text).isEmpty) return;
    widget.chosen.value = mergeVarieties(widget.chosen.value, splitVarieties(text));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.chosen, widget.input]),
      builder: (context, _) {
        final t = Theme.of(context).textTheme;
        final chosen = widget.chosen.value;
        final full = chosen.length >= CatalogLimits.varieties;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (chosen.isNotEmpty) ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in chosen)
                InputChip(
                  key: ValueKey('variety-$v'),
                  label: Text(v),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  deleteIcon: const Icon(Icons.close, size: 18),
                  deleteButtonTooltipMessage: l10n.removeThing(v),
                  onDeleted: () =>
                      widget.chosen.value = [for (final o in chosen) if (o != v) o],
                ),
            ]),
            const SizedBox(height: 8),
          ],
          if (full)
            Text(l10n.maxVarieties(CatalogLimits.varieties), style: t.bodySmall)
          else
            // Tapping a suggestion counts as inside the field: it keeps the
            // focus, so what was typed is not turned into a chip first.
            TextFieldTapRegion(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  key: const ValueKey('variety-input'),
                  controller: widget.input,
                  focusNode: _focus,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  // Scrolls far enough to keep the suggestions above the keyboard.
                  scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 280),
                  decoration: InputDecoration(
                      hintText: chosen.isEmpty ? 'Bourbon, Caturra' : l10n.addVariety),
                  onChanged: (text) {
                    if (_ends.hasMatch(text)) _commit(text);
                  },
                  // Enter adds the variety and keeps the keyboard for the next
                  // one; on an empty field it closes the keyboard.
                  onEditingComplete: () {
                    if (widget.input.text.trim().isEmpty) {
                      _focus.unfocus();
                    } else {
                      _commit(widget.input.text);
                    }
                  },
                ),
                ..._suggestions(context, chosen),
              ]),
            ),
        ]);
      },
    );
  }

  List<Widget> _suggestions(BuildContext context, List<String> chosen) {
    final typed = widget.input.text.trim();
    final q = normalizeText(typed);
    if (q.isEmpty) return const [];
    final known = suggestVarieties(typed, chosen);
    final exact = [...known, ...chosen].any((v) => normalizeText(v) == q);
    final rows = [
      for (final v in known) (v, v),
      if (!exact) (l10n.addQuoted(typed), typed),
    ];
    if (rows.isEmpty) return const [];
    final scheme = Theme.of(context).colorScheme;
    return [
      const SizedBox(height: 8),
      Material(
        key: const ValueKey('variety-suggestions'),
        color: scheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            InkWell(
              canRequestFocus: false,
              onTap: () => _commit(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(label, style: Theme.of(context).textTheme.bodyLarge),
              ),
            ),
          ],
        ]),
      ),
    ];
  }
}
