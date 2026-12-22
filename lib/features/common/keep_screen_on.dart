import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps the phone's screen on while anyone holds it.
abstract final class ScreenOn {
  static const _phone = MethodChannel('remembrew/screen');
  static int _holders = 0;

  static void hold() {
    if (++_holders == 1) unawaited(_set(true));
  }

  static void release() {
    if (--_holders == 0) unawaited(_set(false));
  }

  static Future<void> _set(bool on) async {
    try {
      await _phone.invokeMethod<void>('keepOn', on);
    } on MissingPluginException {
      // Not on Android.
    }
  }
}

/// Keeps the screen on while [child]'s page is the one on top.
class KeepScreenOn extends StatefulWidget {
  const KeepScreenOn({super.key, required this.child});
  final Widget child;

  @override
  State<KeepScreenOn> createState() => _KeepScreenOnState();
}

class _KeepScreenOnState extends State<KeepScreenOn> {
  bool _holding = false;

  void _hold(bool on) {
    if (on == _holding) return;
    _holding = on;
    on ? ScreenOn.hold() : ScreenOn.release();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hold(ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    _hold(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
