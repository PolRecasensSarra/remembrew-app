import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// Asks how [coffee] was, with the stars only. A tap on them saves with
/// [onRated] and closes; swiping the sheet down leaves it unrated.
Future<void> showRateSheet(
  BuildContext context,
  Coffee coffee, {
  required Future<void> Function(double? rating) onRated,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _RateSheet(coffee: coffee, onRated: onRated),
);

class _RateSheet extends StatefulWidget {
  const _RateSheet({required this.coffee, required this.onRated});
  final Coffee coffee;
  final Future<void> Function(double? rating) onRated;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  double? _rating;
  bool _closing = false;

  Future<void> _rate(double? rating) async {
    if (_closing) return;
    // A screen reader goes up half a star at a time: it closes the sheet itself.
    _closing = !MediaQuery.accessibleNavigationOf(context);
    setState(() => _rating = rating);
    await widget.onRated(rating);
    if (_closing && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              CoffeeThumb(coffee: widget.coffee, size: 96, radius: 16),
              const SizedBox(height: 16),
              Text(
                l10n.howDidYouFindIt,
                textAlign: TextAlign.center,
                style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                widget.coffee.name,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              RatingInput(value: _rating, size: 40, showValue: false, onChanged: _rate),
            ],
          ),
        ),
      ),
    );
  }
}
