import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The outlines of the world (Natural Earth 1:110m, public domain), already
/// projected: country codes to their path, and the ones without a code.
class WorldShapes {
  const WorldShapes({
    required this.width,
    required this.height,
    required this.countries,
    required this.unnamed,
  });

  final double width;
  final double height;
  final Map<String, String> countries;
  final List<String> unnamed;

  factory WorldShapes.fromJson(Map<String, dynamic> json) => WorldShapes(
    width: (json['width'] as num).toDouble(),
    height: (json['height'] as num).toDouble(),
    countries: {
      for (final e in (json['countries'] as Map<String, dynamic>).entries)
        e.key: e.value as String,
    },
    unnamed: [for (final p in json['unnamed'] as List<dynamic>) p as String],
  );
}

/// Read once, the first time a map is shown.
final worldShapesProvider = FutureProvider<WorldShapes>((ref) async {
  final text = await rootBundle.loadString('assets/stats/world_map.json');
  return WorldShapes.fromJson(jsonDecode(text) as Map<String, dynamic>);
});

/// The world with the countries in [counts] painted in the primary colour:
/// the more coffees, the stronger.
class WorldMap extends ConsumerStatefulWidget {
  const WorldMap({super.key, required this.counts});

  /// Country code to the number of coffees.
  final Map<String, int> counts;

  @override
  ConsumerState<WorldMap> createState() => _WorldMapState();
}

class _WorldMapState extends ConsumerState<WorldMap> {
  String? _svg;
  Object? _svgFor;

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  String _build(WorldShapes shapes, ColorScheme scheme) {
    final max = widget.counts.values.fold<int>(1, (a, b) => a > b ? a : b);
    final base = _hex(scheme.surfaceContainerHighest);
    final primary = _hex(scheme.primary);
    final b = StringBuffer()
      ..write(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${shapes.width} ${shapes.height}">',
      );
    for (final e in shapes.countries.entries) {
      final n = widget.counts[e.key] ?? 0;
      if (n > 0) {
        final opacity = 0.45 + 0.55 * n / max;
        b.write(
          '<path d="${e.value}" fill="$primary" fill-opacity="${opacity.toStringAsFixed(3)}"/>',
        );
      } else {
        b.write('<path d="${e.value}" fill="$base"/>');
      }
    }
    for (final d in shapes.unnamed) {
      b.write('<path d="$d" fill="$base"/>');
    }
    b.write('</svg>');
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final shapes = ref.watch(worldShapesProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final ratio = shapes == null ? 1000 / 429.9 : shapes.width / shapes.height;
    // The same space while it loads: no spinner, nothing to see.
    if (shapes == null) return AspectRatio(aspectRatio: ratio);
    final key = (
      widget.counts.entries.map((e) => '${e.key}${e.value}').join(),
      scheme.primary,
      scheme.surfaceContainerHighest,
    );
    if (_svg == null || _svgFor != key) {
      _svg = _build(shapes, scheme);
      _svgFor = key;
    }
    return AspectRatio(
      aspectRatio: ratio,
      child: SvgPicture.string(_svg!, fit: BoxFit.contain),
    );
  }
}
