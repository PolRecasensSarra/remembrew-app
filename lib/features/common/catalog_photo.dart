import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// A photo of the Coffee DB, asked for when it first comes on screen. Until it
/// is here, or when it cannot be had, [fallback] is shown.
class CatalogPhotoImage extends ConsumerStatefulWidget {
  const CatalogPhotoImage({
    super.key,
    required this.path,
    required this.fallback,
    this.cacheWidth,
    this.filter,
    this.builder,
  });

  /// The published path (see `CatalogPhoto`).
  final String path;
  final Widget fallback;
  final int? cacheWidth;

  /// Goes over the photo only, never over [fallback].
  final ColorFilter? filter;

  /// Draws the photo in its own way, from its file; [cacheWidth] and [filter]
  /// are then not used.
  final Widget Function(File file)? builder;

  @override
  ConsumerState<CatalogPhotoImage> createState() => _CatalogPhotoImageState();
}

class _CatalogPhotoImageState extends ConsumerState<CatalogPhotoImage> {
  /// What failed on each screen, not to ask for it again there.
  static final _failed = Expando<Set<String>>();

  String? _asked;
  File? _file;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(CatalogPhotoImage old) {
    super.didUpdateWidget(old);
    _load();
  }

  void _load() {
    final path = widget.path;
    if (_asked == path) return;
    _asked = path;
    final photos = ref.read(catalogPhotosProvider);
    _file = photos?.cached(path);
    if (photos == null || _file != null) return;
    final route = ModalRoute.of(context);
    final failed = route == null ? <String>{} : _failed[route] ??= {};
    if (failed.contains(path)) return;
    photos.fetch(path).then((file) {
      if (file == null) {
        failed.add(path);
      } else if (mounted && widget.path == path) {
        setState(() => _file = file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return widget.fallback;
    final builder = widget.builder;
    if (builder != null) return builder(file);
    final filter = widget.filter;
    return Image.file(
      file,
      fit: BoxFit.cover,
      cacheWidth: widget.cacheWidth,
      frameBuilder: filter == null
          ? null
          : (_, child, _, _) => ColorFiltered(colorFilter: filter, child: child),
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}
