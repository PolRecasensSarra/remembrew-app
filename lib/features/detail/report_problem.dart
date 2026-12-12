import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/api/api_client.dart';
import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../domain/account.dart';
import '../../domain/report_reason.dart';
import '../common/widgets.dart';

/// The discreet link at the end of a Coffee DB sheet that reports the coffee
/// [coffeeId]. Needs a signed-in session ([reportApiProvider]).
class ReportProblemLink extends StatelessWidget {
  const ReportProblemLink({super.key, required this.coffeeId});

  final String coffeeId;

  Future<void> _open(BuildContext context) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _ReportSheet(coffeeId: coffeeId),
    );
    if (sent == true && context.mounted) {
      showAppMessage(context, "Thanks. We'll take a look.");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
          textStyle: Theme.of(context).textTheme.bodySmall,
        ),
        onPressed: () => _open(context),
        child: const Text('Report a problem'),
      ),
    );
  }
}

/// Cuts the text where the API does: it counts UTF-16 units, while the field's
/// own limit and counter count characters (an emoji is two units or more).
class _ApiLengthLimit extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length <= CatalogLimits.reportText) return newValue;
    final kept = StringBuffer();
    for (final character in newValue.text.characters) {
      if (kept.length + character.length > CatalogLimits.reportText) break;
      kept.write(character);
    }
    final text = kept.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.coffeeId});

  final String coffeeId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _text = TextEditingController();
  ReportReason? _reason;
  String? _error;
  var _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(reportApiProvider)
          .send(coffeeId: widget.coffeeId, reason: _reason!, text: _text.text);
      if (mounted) Navigator.pop(context, true);
    } on SessionExpired {
      if (mounted) await ref.read(sessionProvider).sessionGone();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = _messageFor(e);
      });
    }
  }

  String _messageFor(ApiException error) {
    final account = ref.read(accountProvider);
    return switch (error) {
      ApiDuplicate() => 'You already reported this coffee.',
      ApiNotFound() => 'This coffee is no longer in the Coffee DB.',
      // The other 403 is a banned account.
      ApiForbidden()
          when account is SignedInAccount && !account.emailVerified =>
        'Verify your email first (Settings › Account).',
      _ => "Couldn't send it. Try again later.",
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Report a problem', style: theme.textTheme.titleLarge),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final reason in ReportReason.values)
                ChoiceChip(
                  label: Text(reason.label),
                  selected: _reason == reason,
                  showCheckmark: false,
                  onSelected: _sending
                      ? null
                      : (_) => setState(() => _reason = reason),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            enabled: !_sending,
            minLines: 3,
            maxLines: 5,
            maxLength: CatalogLimits.reportText,
            inputFormatters: [_ApiLengthLimit()],
            textCapitalization: TextCapitalization.sentences,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _reason == null || _sending ? null : _send,
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }
}
