import 'package:flutter/material.dart';

import '../../domain/currencies.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// Opens a searchable currency sheet. Resolves to the chosen ISO code, or null
/// when dismissed without a choice.
Future<String?> pickCurrency(BuildContext context, {required String selected}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _CurrencyPicker(selected: selected),
  );
}

class _CurrencyPicker extends StatefulWidget {
  const _CurrencyPicker({required this.selected});
  final String selected;

  @override
  State<_CurrencyPicker> createState() => _CurrencyPickerState();
}

/// Section label aligned with the list tiles' 16px inset.
class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SectionLabel(text),
      );
}

class _CurrencyPickerState extends State<_CurrencyPicker> {
  String q = '';

  bool _matches(Currency c, String query) =>
      c.name.toLowerCase().contains(query) ||
      c.code.toLowerCase().contains(query) ||
      c.symbol.toLowerCase().contains(query);

  Widget _tile(BuildContext context, Currency c) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = c.code == widget.selected;
    return ListTile(
      selected: isSelected,
      leading: Text(c.flag, style: const TextStyle(fontSize: 24)),
      title: Text(c.name),
      subtitle: Text('${c.code} · ${c.symbol}'),
      trailing: isSelected ? Icon(Icons.check, color: scheme.primary) : null,
      onTap: () => Navigator.pop(context, c.code),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final query = q.trim().toLowerCase();
    final searching = query.isNotEmpty;

    final all = [...currencies]..sort((a, b) => a.name.compareTo(b.name));
    final filtered = all.where((c) => _matches(c, query)).toList();
    final common = [for (final code in commonCurrencyCodes) currencyFor(code)];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(l10n.currency, style: t.titleLarge),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: l10n.searchCurrency,
              ),
              onChanged: (v) => setState(() => q = v),
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (searching) ...[
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(l10n.noCurrency,
                          textAlign: TextAlign.center,
                          style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
                    )
                  else
                    for (final c in filtered) _tile(context, c),
                ] else ...[
                  _Heading(l10n.commonCurrencies),
                  for (final c in common) _tile(context, c),
                  _Heading(l10n.allCurrencies),
                  for (final c in all) _tile(context, c),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
