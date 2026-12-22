import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../domain/wrapped.dart';
import '../common/widgets.dart';
import 'wrapped_globe.dart';
import 'wrapped_label.dart';
import 'wrapped_paint.dart';
import 'wrapped_photos.dart';
import 'wrapped_player.dart';

/// The year in coffee, over the whole screen. It leaves when there is none.
class WrappedScreen extends ConsumerStatefulWidget {
  const WrappedScreen({super.key});

  @override
  ConsumerState<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends ConsumerState<WrappedScreen> {
  static const _phone = MethodChannel('remembrew/screen');

  /// Read once: it does not change while it is open.
  WrappedData? _data;
  WrappedPhotos? _photos;
  WrappedWorld? _world;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_keepOn(true));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_keepOn(false));
    _photos?.dispose();
    super.dispose();
  }

  /// It plays for more than a minute without a touch: the phone must not turn
  /// its screen off.
  Future<void> _keepOn(bool on) async {
    try {
      await _phone.invokeMethod<void>('keepOn', on);
    } on MissingPluginException {
      // Not on Android.
    }
  }

  Future<void> _load() async {
    // A provider cannot be read again, nor a screen left, while it is built.
    await Future<void>.value();
    if (!mounted) return;
    WrappedData? data;
    try {
      // Again, not as it was left: a reminder can open it on another day.
      data = await ref.refresh(wrappedProvider.future);
    } catch (e) {
      debugPrint('Wrapped not read: $e');
    }
    if (!mounted) return;
    if (data == null) return _leave();
    setState(() => _data = data);
    final (photos, world) = await (
      loadWrappedPhotos(data, ref.read(catalogPhotosProvider)),
      WrappedWorld.load(),
    ).wait;
    if (!mounted) return photos.dispose();
    setState(() {
      _photos = photos;
      _world = world;
    });
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/you');

  Future<void> _share(GlobalKey key) async {
    if (_sharing) return;
    _sharing = true;
    try {
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1080 / shareWidth);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final folder = await getTemporaryDirectory();
      final file = File(p.join(folder.path, 'remembrew-${_data!.year}.png'));
      await file.writeAsBytes(png!.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'image/png')]),
      );
    } catch (e) {
      debugPrint('Wrapped not shared: $e');
      if (mounted) {
        showAppMessage(context, "Couldn't share the image", icon: Icons.error_outline);
      }
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      backgroundColor: data == null ? wrappedOrange : Colors.black,
      resizeToAvoidBottomInset: false,
      body: data == null
          ? null
          : WrappedPlayer(
              data: data,
              photos: _photos,
              world: _world,
              onClose: _leave,
              onShare: _share,
            ),
    );
  }
}
