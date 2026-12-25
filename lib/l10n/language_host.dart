import 'package:flutter/widgets.dart';

import 'l10n.dart';

/// Puts the texts of everything under it in [language], also when the phone
/// changes its own.
class LanguageHost extends StatefulWidget {
  const LanguageHost({super.key, required this.language, this.onChanged, required this.builder});
  final AppLanguage language;

  /// Called after the language changes, for what is outside of the screens.
  final VoidCallback? onChanged;
  final Widget Function(BuildContext context, Locale locale) builder;

  @override
  State<LanguageHost> createState() => _LanguageHostState();
}

class _LanguageHostState extends State<LanguageHost> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    useLanguage(widget.language.resolved);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(LanguageHost old) {
    super.didUpdateWidget(old);
    _update(chosen: old.language != widget.language);
  }

  @override
  void didChangeLocales(List<Locale>? locales) => setState(_update);

  /// [chosen]: the choice is another one, maybe with the same texts.
  void _update({bool chosen = false}) {
    final code = widget.language.resolved;
    final changed = code != l10n.localeName;
    if (changed || chosen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onChanged?.call());
    }
    if (!changed) return;
    useLanguage(code);
    // The texts are not tied to a context, so nothing else tells the widgets
    // that they are out of date.
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    (context as Element).visitChildren(redraw);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, Locale(l10n.localeName));
}
