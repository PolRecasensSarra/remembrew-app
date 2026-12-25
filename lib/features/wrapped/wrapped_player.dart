import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../domain/wrapped.dart';
import '../../l10n/l10n.dart';
import 'wrapped_globe.dart';
import 'wrapped_paint.dart';
import 'wrapped_photos.dart';
import 'wrapped_slides.dart';
import 'wrapped_text.dart';

/// A screen on show, with its own clock.
class _Page {
  _Page(this.index, SlideView Function(ValueListenable<double> clock) make) {
    view = make(clock);
  }
  final int index;
  final clock = ValueNotifier(0.0);
  late final SlideView view;

  void dispose() {
    view.dispose();
    clock.dispose();
  }
}

/// The screen that leaves, while the next one arrives.
class _Leaving {
  _Leaving(this.page, {required this.tears});
  final _Page page;

  /// Whether it is the bag, that tears open; the others go under a curtain.
  final bool tears;
  final time = ValueNotifier(0.0);

  double get length => tears ? .95 : .55;

  /// Whether the clock of the next screen runs already.
  bool get nextRuns => !tears || time.value > .35;
}

/// Plays the screens one after another, like stories: a tap goes on or back, a
/// finger held stops everything.
class WrappedPlayer extends StatefulWidget {
  const WrappedPlayer({
    super.key,
    required this.data,
    required this.photos,
    required this.world,
    required this.onClose,
    required this.onShare,
  });

  final WrappedData data;

  /// Null while they load: the first screen waits, stopped.
  final WrappedPhotos? photos;
  final WrappedWorld? world;
  final VoidCallback onClose;

  /// Shares the image painted under [GlobalKey].
  final void Function(GlobalKey image) onShare;

  @override
  State<WrappedPlayer> createState() => WrappedPlayerState();
}

class WrappedPlayerState extends State<WrappedPlayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  final _image = GlobalKey();
  WrappedFrame? _frame;
  _Page? _page;
  _Leaving? _leaving;

  /// No movement: every screen comes finished and waits for a tap.
  bool _quiet = false;
  bool _away = false;
  bool _held = false;

  /// The finger on the screen: where and when it went down.
  int? _pointer;
  Offset _down = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _moved = false;

  bool get _ready => widget.photos != null && widget.world != null;
  List<WrappedSlide> get _slides => widget.data.slides;

  // For the tests.
  @visibleForTesting
  WrappedSlide get slide => _slides[_page!.index];
  @visibleForTesting
  double get seconds => _page!.clock.value;
  @visibleForTesting
  bool get changing => _leaving != null;
  @visibleForTesting
  Beans? get beans => _page!.view.beans;

  /// Puts screen [index] on show, with the change to it when [change].
  @visibleForTesting
  void show(int index, {bool change = false}) =>
      change ? _go(index) : setState(() => _replace(index));

  /// Moves the screen on show to [t] seconds, and the change to it to [change].
  @visibleForTesting
  void seek(double t, {double? change}) {
    _page!.clock.value = t;
    if (change != null) _leaving!.time.value = change;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quiet =
        MediaQuery.disableAnimationsOf(context) || MediaQuery.accessibleNavigationOf(context);
    if (quiet != _quiet) {
      _quiet = quiet;
      _settle();
    }
    _start();
  }

  @override
  void didUpdateWidget(WrappedPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photos != widget.photos || oldWidget.world != widget.world) {
      // The first screen has no photos; it is made again with everything.
      _replace(_page?.index ?? 0);
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _away = switch (state) {
      AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached => true,
      _ => false,
    };
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _leaving?.page.dispose();
    _leaving?.time.dispose();
    _page?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------- clock

  void _start() {
    if (_ready && !_quiet && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (_quiet && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (_held || _away || _page == null) return;
    final dt = math.min(.05, passed), page = _page!;
    if (_leaving case final leaving?) {
      leaving.time.value += dt;
      if (leaving.time.value > leaving.length) _finish();
    }
    if (_leaving?.nextRuns ?? true) page.clock.value += dt;
    if (page.clock.value >= page.view.seconds && _leaving == null) _go(page.index + 1);
  }

  // ----------------------------------------------------------------- screens

  _Page _make(int index) => _Page(
    index,
    (clock) => SlideBuilder(
      data: widget.data,
      photos: widget.photos ?? WrappedPhotos(const {}),
      world: widget.world,
      frame: _frame!,
      clock: clock,
      shareKey: _image,
    ).build(_slides[index]),
  );

  /// A finished screen, when nothing moves.
  void _settle() {
    final page = _page;
    if (!_quiet || page == null) return;
    _finish();
    page.clock.value = math.min(page.view.seconds - .1, 9);
  }

  /// Makes screen [index] in place of the one on show, without any change.
  void _replace(int index, {double at = 0}) {
    if (_frame == null) return;
    _finish();
    final old = _page;
    _page = _make(index)..clock.value = at;
    // Still in the tree until the next frame.
    if (old != null) _disposeLater(old.dispose);
    _settle();
  }

  void _disposeLater(VoidCallback dispose) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => dispose());

  /// To screen [index]; forwards there is a change to see.
  void _go(int index) {
    final page = _page;
    if (!_ready || page == null || index >= _slides.length) return;
    final target = math.max(0, index);
    setState(() {
      if (target <= page.index || _quiet) return _replace(target);
      _finish();
      _leaving = _Leaving(page, tears: _slides[page.index] == WrappedSlide.open);
      _page = _make(target);
    });
  }

  void _finish() {
    final leaving = _leaving;
    if (leaving == null) return;
    setState(() => _leaving = null);
    _disposeLater(() {
      leaving.page.dispose();
      leaving.time.dispose();
    });
  }

  // ---------------------------------------------------------------- gestures

  /// [at], from the top of the content.
  Offset _inContent(Offset at) => at.translate(0, -_frame!.top);

  void _pointerDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _down = e.localPosition;
    _downAt = e.timeStamp;
    _moved = false;
    final at = _inContent(e.localPosition), beans = _page?.view.beans;
    if (beans != null && at.dy > 330) {
      beans.touch = at;
    } else {
      _held = true;
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if ((e.localPosition - _down).distance > 12) _moved = true;
    final beans = _page?.view.beans;
    if (beans?.touch != null) beans!.touch = _inContent(e.localPosition);
  }

  void _pointerUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    final tap = !_moved && e.timeStamp - _downAt < const Duration(milliseconds: 280);
    _release();
    if (tap) _go(_page!.index + (_down.dx < 110 ? -1 : 1));
  }

  void _pointerCancel(PointerCancelEvent e) {
    if (e.pointer == _pointer) _release();
  }

  void _release() {
    _pointer = null;
    _held = false;
    _page?.view.beans?.touch = null;
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final frame = WrappedFrame.of(size, MediaQuery.viewPaddingOf(context));
        if (frame != _frame) {
          _frame = frame;
          _resized();
        }
        return Center(
          child: SizedBox(
            width: canvasWidth * WrappedFrame.scaleOf(size),
            height: size.height,
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox(width: canvasWidth, height: frame.total, child: _canvas(frame)),
            ),
          ),
        );
      },
    ),
  );

  /// Everything is placed by the size of the canvas, so it is made again.
  void _resized() {
    final page = _page, leaving = _leaving;
    _leaving = null;
    _page = _make(page?.index ?? 0)..clock.value = page?.clock.value ?? 0;
    if (_quiet) _page!.clock.value = math.min(_page!.view.seconds - .1, 9);
    _disposeLater(() {
      page?.dispose();
      leaving?.page.dispose();
      leaving?.time.dispose();
    });
  }

  Widget _canvas(WrappedFrame frame) {
    final page = _page!, leaving = _leaving;
    final light = ThemeData.estimateBrightnessForColor(page.view.ink) == Brightness.light;
    final shown = KeyedSubtree(key: ValueKey(page), child: _screen(page, frame));
    final List<Widget> layers;
    if (leaving == null) {
      layers = [shown];
    } else if (leaving.tears) {
      layers = [shown, ..._tornBag(leaving, frame)];
    } else {
      layers = [
        AnimatedBuilder(
          animation: leaving.time,
          child: KeyedSubtree(key: ValueKey(leaving.page), child: _screen(leaving.page, frame)),
          builder: (_, child) => Transform.translate(
            offset: Offset(0, -90 * ease(leaving.time.value / .55)),
            child: child,
          ),
        ),
        ClipRRect(clipper: _Curtain(leaving.time), child: shown),
      ];
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (light ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: light ? Brightness.light : Brightness.dark,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              label: page.view.spoken,
              onTap: () => _go(page.index + 1),
              child: ExcludeSemantics(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _pointerDown,
                  onPointerMove: _pointerMove,
                  onPointerUp: _pointerUp,
                  onPointerCancel: _pointerCancel,
                  child: IgnorePointer(child: Stack(fit: StackFit.expand, children: layers)),
                ),
              ),
            ),
            Positioned(
              right: 6,
              top: 20 + frame.top,
              width: 44,
              height: 44,
              child: _TapBox(label: l10n.close, onTap: widget.onClose, child: const SizedBox.expand()),
            ),
            if (_slides[page.index] == WrappedSlide.bag) _actions(page, frame),
          ],
        ),
      ),
    );
  }

  /// A whole screen; [chrome] adds its bars and its X, that move with it.
  Widget _screen(_Page page, WrappedFrame frame, {bool chrome = true, bool words = true}) {
    final view = page.view, draw = view.draw;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (words) ?view.behind,
          RepaintBoundary(
            child: CustomPaint(
              painter: _ScenePainter(view, frame, view.still || draw == null ? null : page.clock, () {
                return page.clock.value;
              }),
            ),
          ),
          if (words)
            Positioned(
              left: 0,
              right: 0,
              top: frame.top,
              height: frame.height,
              child: RepaintBoundary(child: Stack(clipBehavior: Clip.none, children: view.content)),
            ),
          if (chrome)
            RepaintBoundary(
              child: CustomPaint(
                painter: _ChromePainter(
                  ink: view.ink,
                  top: frame.top,
                  index: page.index,
                  count: _slides.length,
                  seconds: view.seconds,
                  clock: page.clock,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The bag in two pieces: the sealed strip turns and flies up, the rest
  /// falls.
  List<Widget> _tornBag(_Leaving leaving, WrappedFrame frame) {
    final page = leaving.page;
    final tear = [for (final p in tearLine(canvasWidth)) p.translate(0, frame.top)];
    double open() => io(leaving.time.value / .5);
    double gone() => math.pow(clamp((leaving.time.value - .32) / .6), 3).toDouble();
    return [
      AnimatedBuilder(
        animation: leaving.time,
        child: ClipPath(
          clipper: _Torn(tear, strip: false),
          child: KeyedSubtree(
            key: ValueKey(page),
            child: _screen(page, frame, chrome: false),
          ),
        ),
        builder: (_, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(0, open() * 8 + gone() * (frame.total + 30), 0)
            ..rotateZ(-gone() * 5 * math.pi / 180),
          child: child,
        ),
      ),
      AnimatedBuilder(
        animation: leaving.time,
        child: ClipPath(
          clipper: _Torn(tear, strip: true),
          child: _screen(page, frame, chrome: false, words: false),
        ),
        builder: (_, child) => Transform(
          origin: Offset(canvasWidth, 80 + frame.top),
          transform: Matrix4.translationValues(open() * 60, -open() * 26 - gone() * 160, 0)
            ..rotateZ(open() * 9 * math.pi / 180),
          child: child,
        ),
      ),
    ];
  }

  Widget _actions(_Page page, WrappedFrame frame) => Positioned(
    left: 26,
    right: 26,
    bottom: 26 + frame.bottom,
    height: 54,
    child: Rise(
      clock: page.clock,
      delay: 1.1,
      child: Row(
        children: [
          Expanded(
            child: _TapBox(
              label: l10n.wrappedShare,
              tooltip: false,
              onTap: () => widget.onShare(_image),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: wrappedBagInk,
                  borderRadius: BorderRadius.circular(27),
                ),
                child: Center(
                  child: Line(l10n.wrappedShare, mona(17, 750, height: 1.45, color: wrappedDark)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 54,
            child: _TapBox(
              label: l10n.wrappedReplay,
              onTap: () => _go(0),
              child: const DecoratedBox(
                decoration: BoxDecoration(color: Color(0x21FFF1DC), shape: BoxShape.circle),
                child: Center(
                  child: CustomPaint(size: Size(24, 24), painter: WrappedPainter(paintReplay)),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A button without the looks of one.
class _TapBox extends StatelessWidget {
  const _TapBox({required this.label, required this.onTap, required this.child, this.tooltip = true});
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
      ),
    );
    return tooltip ? Tooltip(message: label, excludeFromSemantics: true, child: button) : button;
  }
}

/// The background of a screen and its drawing, from the status bar down.
class _ScenePainter extends CustomPainter {
  _ScenePainter(this.view, this.frame, Listenable? repaint, this.time) : super(repaint: repaint);
  final SlideView view;
  final WrappedFrame frame;
  final double Function() time;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, fillOf(view.background));
    canvas.translate(0, frame.top);
    view.draw?.call(canvas, time());
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.view != view || old.frame != frame;
}

/// The bars that say how far it is, and the X.
class _ChromePainter extends CustomPainter {
  _ChromePainter({
    required this.ink,
    required this.top,
    required this.index,
    required this.count,
    required this.seconds,
    required this.clock,
  }) : super(repaint: clock);
  final Color ink;
  final double top, seconds;
  final int index, count;
  final ValueListenable<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - 24 - 4 * (count - 1)) / count;
    for (var i = 0; i < count; i++) {
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(12 + i * (width + 4), 12 + top, width, 3),
        const Radius.circular(2),
      );
      canvas.drawRRect(bar, fillOf(ink.withValues(alpha: .28)));
      final full = i < index
          ? 1.0
          : i > index
          ? 0.0
          : seconds.isInfinite
          ? 1.0
          : clamp(clock.value / seconds);
      if (full == 0) continue;
      canvas.save();
      canvas.clipRRect(bar);
      canvas.drawRect(Rect.fromLTWH(bar.left, bar.top, width * full, 3), fillOf(ink));
      canvas.restore();
    }
    canvas.translate(size.width - 39, 31 + top);
    paintClose(canvas, ink);
  }

  @override
  bool shouldRepaint(_ChromePainter old) =>
      old.ink != ink ||
      old.top != top ||
      old.index != index ||
      old.count != count ||
      old.seconds != seconds ||
      old.clock != clock;
}

/// The next screen coming up over the last one.
class _Curtain extends CustomClipper<RRect> {
  _Curtain(this.time) : super(reclip: time);
  final ValueListenable<double> time;

  @override
  RRect getClip(Size size) {
    final left = 1 - ease(time.value / .55);
    return RRect.fromRectAndRadius(
      Rect.fromLTRB(0, left * size.height, size.width, size.height),
      Radius.circular(left * 60),
    );
  }

  @override
  bool shouldReclip(_Curtain old) => old.time != time;
}

/// One of the two pieces of the bag, on either side of the tear.
class _Torn extends CustomClipper<Path> {
  const _Torn(this.tear, {required this.strip});
  final List<Offset> tear;
  final bool strip;

  @override
  Path getClip(Size size) {
    final far = strip ? 0.0 : size.height;
    final path = Path()..moveTo(0, far);
    for (final p in tear) {
      path.lineTo(p.dx, p.dy);
    }
    return path
      ..lineTo(size.width, far)
      ..close();
  }

  @override
  bool shouldReclip(_Torn old) => old.tear != tear || old.strip != strip;
}
