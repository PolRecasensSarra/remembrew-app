import 'package:flutter/material.dart';

/// Pieces shared by the sign-in and reset-password screens.

/// Widest the column gets (tablets, Windows).
const authMaxWidth = 400.0;

/// The page: one centred column that scrolls with the keyboard open or big
/// text, and pushes [footer] to the bottom when there is room.
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.children,
    this.footer,
    this.topPadding = 72,
    this.appBar,
  });

  final List<Widget> children;
  final Widget? footer;
  final double topPadding;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appBar,
    body: SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: authMaxWidth),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, topPadding, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...children,
                      if (footer != null) ...[
                        const Spacer(),
                        const SizedBox(height: 24),
                        footer!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A label above a bordered field, with an optional show/hide eye.
class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.fieldKey,
    required this.controller,
    this.enabled = true,
    this.errorText,
    this.secret = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onSubmitted,
    this.onChanged,
    this.trailingLabel,
    this.labelRowHeight,
  });

  final String label;
  final Key fieldKey;
  final TextEditingController controller;
  final bool enabled;
  final String? errorText;

  /// A password: hidden until the eye is pressed.
  final bool secret;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  /// Shown at the right of the label ("Forgot password?").
  final Widget? trailingLabel;

  /// Makes the label row this tall (so two screens space their fields alike).
  final double? labelRowHeight;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  var _hidden = true;

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: color, width: width),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = Text(
      widget.label,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.labelRowHeight ?? 0),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [label, if (widget.trailingLabel != null) widget.trailingLabel!],
            ),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          enabled: widget.enabled,
          obscureText: widget.secret && _hidden,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          autocorrect: false,
          enableSuggestions: !widget.secret,
          autofillHints: widget.autofillHints,
          onSubmitted: widget.onSubmitted,
          onChanged: widget.onChanged,
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: scheme.surfaceContainerLowest,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 13,
            ),
            constraints: const BoxConstraints(minHeight: 48),
            errorText: widget.errorText,
            errorStyle: const TextStyle(fontSize: 13),
            border: _border(scheme.outline, 1),
            enabledBorder: _border(scheme.outline, 1),
            disabledBorder: _border(scheme.outlineVariant, 1),
            focusedBorder: _border(scheme.primary, 2),
            errorBorder: _border(scheme.error, 1),
            focusedErrorBorder: _border(scheme.error, 2),
            suffixIcon: widget.secret
                ? IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: widget.enabled
                        ? () => setState(() => _hidden = !_hidden)
                        : null,
                    icon: Icon(
                      _hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                      semanticLabel: _hidden
                          ? 'Show password'
                          : 'Hide password',
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

/// A notice in a box: an error (red) or something neutral.
class AuthBanner extends StatelessWidget {
  const AuthBanner.error(this.text, {super.key})
    : error = true,
      icon = Icons.error_outline;

  const AuthBanner.info(this.text, {super.key, this.icon = Icons.info_outline})
    : error = false;

  final String text;
  final bool error;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = error
        ? scheme.errorContainer
        : scheme.secondaryContainer;
    final foreground = error
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(fontSize: 14, color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «or» between two ways of signing in.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return Row(
      children: [
        Expanded(child: Divider(color: color, height: 1, thickness: 1)),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('or', style: TextStyle(fontSize: 14)),
        ),
        Expanded(child: Divider(color: color, height: 1, thickness: 1)),
      ],
    );
  }
}

/// The box at the bottom: «New to Remembrew? Create an account».
class AuthFooterBox extends StatelessWidget {
  const AuthFooterBox({
    super.key,
    required this.question,
    required this.action,
    required this.onPressed,
  });

  final String question;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: '$question $action',
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text.rich(
                  textAlign: TextAlign.center,
                  TextSpan(
                    style: const TextStyle(fontSize: 14),
                    children: [
                      TextSpan(text: '$question '),
                      TextSpan(
                        text: action,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: onPressed == null
                              ? scheme.onSurface.withValues(alpha: 0.38)
                              : scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A spinner sized for a 48 px button.
class ButtonSpinner extends StatelessWidget {
  const ButtonSpinner({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2, color: color),
  );
}

/// Full-width 48 px buttons, radius 12.
final authButtonShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
);
const authButtonSize = Size.fromHeight(48);
