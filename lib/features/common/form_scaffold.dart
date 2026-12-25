import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

/// Full-screen form layout used by every editor in the app:
///
///   ✕   Title                       [Save]
///
/// ✕ (or the system back gesture) cancels. When [isDirty] reports unsaved
/// changes the user is asked before they are discarded.
class FormScaffold extends StatelessWidget {
  const FormScaffold({
    super.key,
    required this.title,
    required this.body,
    required this.onSave,
    required this.isDirty,
    this.saving = false,
    this.saveLabel,
    this.actions = const [],
    this.bottomSave = false,
  });

  final String title;
  final Widget body;
  final VoidCallback? onSave;
  final bool Function() isDirty;
  final bool saving;

  /// "Save" without it; "Done" for sub-forms whose parent saves later.
  final String? saveLabel;

  /// Extra app-bar buttons shown before Save.
  final List<Widget> actions;

  /// Show Save as a full-width button pinned to the bottom (above the
  /// keyboard) instead of in the app bar.
  final bool bottomSave;

  @override
  Widget build(BuildContext context) {
    final saveChild = saving
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(saveLabel ?? l10n.save);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!isDirty() || await confirmDiscard(context)) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.cancel,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(title),
          actions: [
            ...actions,
            if (!bottomSave)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(onPressed: saving ? null : onSave, child: saveChild),
              ),
            if (bottomSave) const SizedBox(width: 4),
          ],
        ),
        body: body,
        bottomNavigationBar: bottomSave
            ? SafeArea(
                child: Padding(
                  // Rides on top of the keyboard while a field is focused.
                  padding: EdgeInsets.fromLTRB(
                      20, 8, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      textStyle: Theme.of(context).textTheme.titleMedium,
                    ),
                    onPressed: saving ? null : onSave,
                    child: saveChild,
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

Future<bool> confirmDiscard(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(l10n.discardAsk),
      content: Text(l10n.discardInfo),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.keepEditing)),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.discard)),
      ],
    ),
  );
  return ok == true;
}

/// Opens a full-screen form above everything (including the bottom tabs).
Future<T?> pushFormPage<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      MaterialPageRoute(builder: builder, fullscreenDialog: true),
    );

/// Red, clearly separated destructive action placed at the end of a form.
class DeleteButton extends StatelessWidget {
  const DeleteButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: error,
          side: BorderSide(color: error.withValues(alpha: 0.5)),
          minimumSize: const Size.fromHeight(48),
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.delete_outline),
        label: Text(label),
      ),
    );
  }
}
