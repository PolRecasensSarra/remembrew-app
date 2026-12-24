import 'dart:convert';
import 'dart:io';

import '../../core/theme.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/enums.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../catalog/catalog_photos.dart';
import '../coffee_repository.dart';

/// The photo of a coffee on the widgets; [own] when the user took it.
typedef WidgetPhoto = ({String path, bool own});

/// The most bags of the At home widget.
const maxAtHome = 30;

/// What the home screen widgets read (see `WidgetData.kt`). The dates are worked
/// out here, with the rules of [Freshness]; the widgets only compare them with
/// the day they are drawn. [origins]: country code to its number of coffees.
/// [language]: the one chosen in the app; null to follow the phone.
Map<String, Object?> widgetData({
  required List<({Coffee coffee, Purchase bag})> openBags,
  required List<CoffeeListItem> atHome,
  required Map<String, int> origins,
  required WidgetPhoto? Function(Coffee coffee) photoOf,
  String? language,
}) {
  Map<String, Object?> bag(
      Coffee c, CoffeeForm? form, DateTime? roastDate, DateTime? openedDate) {
    final f = Freshness.of(c, form: form, roastDate: roastDate, openedDate: openedDate);
    final photo = photoOf(c);
    final roaster = c.roaster?.trim() ?? '';
    return {
      'coffeeId': c.id,
      'name': c.name,
      'roaster': roaster.isEmpty ? null : roaster,
      'photo': photo?.path,
      'ownPhoto': photo?.own ?? false,
      'roastColor': switch (c.roastLevel) {
        final level? => _hex(AppTheme.roastColor(level).toARGB32()),
        null => null,
      },
      'ground': (form ?? c.form) == CoffeeForm.ground,
      'roast': _day(f?.roastDate),
      'ready': _day(f?.readyOn),
      'useSoon': _day(f?.useSoonFrom),
      'best': _day(f?.bestUntil),
    };
  }

  return {
    'v': 1,
    'language': ?language,
    'openBags': [
      for (final o in openBags) bag(o.coffee, o.bag.form, o.bag.roastDate, o.bag.openedDate),
    ],
    'atHome': [
      for (final i in atHomeOrder(atHome))
        {'open': i.state == BagState.open, ...bag(i.coffee, i.bagForm, i.roastDate, i.openedDate)},
    ],
    'origins': origins,
  };
}

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

String? _day(DateTime? d) => d == null
    ? null
    : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

/// The bags of the At home widget: the open ones first, the last opened on top;
/// then the unopened ones, the oldest roast first and those without a date last.
List<CoffeeListItem> atHomeOrder(List<CoffeeListItem> items) {
  int name(CoffeeListItem a, CoffeeListItem b) =>
      a.coffee.name.toLowerCase().compareTo(b.coffee.name.toLowerCase());
  int order(CoffeeListItem a, CoffeeListItem b) {
    final open = a.state == BagState.open;
    if (open != (b.state == BagState.open)) return open ? -1 : 1;
    final x = open ? b.openedDate : a.roastDate;
    final y = open ? a.openedDate : b.roastDate;
    final byDate = x == null || y == null
        ? (x == null ? 1 : 0) - (y == null ? 1 : 0)
        : x.compareTo(y);
    return byDate != 0 ? byDate : name(a, b);
  }

  return ([...items]..sort(order)).take(maxAtHome).toList();
}

/// The same choice as `CoffeeThumb`: the user's own photo, else the one of the
/// catalog ([cached] finds those on this phone), else none.
WidgetPhoto? widgetPhoto(Coffee coffee, File? Function(String path) cached) {
  final own = coffee.photoPath;
  if (own != null && File(own).existsSync()) return (path: own, own: true);
  final published = CatalogPhoto.ofSnapshot(coffee.catalogSnapshot);
  if (published == null) return null;
  final file = cached(published.front) ?? cached(published.thumb);
  return file == null ? null : (path: file.path, own: false);
}

/// Writes the library for the widgets with [write], once at a time: what is
/// asked for meanwhile runs once more at the end, and what has not changed is
/// not written again.
class WidgetWriter {
  WidgetWriter(this.write, {this.language});

  /// Stores the JSON (null: nobody is signed in) and tells the widgets.
  final Future<void> Function(String? json) write;

  /// The language chosen in the app; null when it follows the phone.
  final Future<String?> Function()? language;

  String? _last;
  bool _written = false;
  int _generation = 0;
  Future<void>? _running;
  ({CoffeeRepository repo, CatalogPhotos? photos})? _next;

  Future<void> update(CoffeeRepository repo, CatalogPhotos? photos) {
    _next = (repo: repo, photos: photos);
    return _running ??= _run().whenComplete(() => _running = null);
  }

  /// Empties the widgets; an update on its way writes nothing more.
  Future<void> clear() async {
    _generation++;
    _next = null;
    await _write(null);
  }

  Future<void> _run() async {
    while (_next != null) {
      final (:repo, :photos) = _next!;
      _next = null;
      final generation = _generation;
      try {
        await _update(repo, photos, () => generation != _generation);
      } catch (_) {
        // A library closed on the way out is not an error.
        if (generation == _generation) rethrow;
      }
    }
  }

  Future<void> _update(
      CoffeeRepository repo, CatalogPhotos? photos, bool Function() cancelled) async {
    final openBags = await repo.openBags();
    final atHome = await repo.search(const CoffeeFilter(shelf: ShelfView.atHome));
    // The same as Origins on You. The currency does not matter: only the
    // countries are used.
    final origins = computeStats(await repo.statsData(), StatsPeriod.all,
            currency: 'EUR', now: DateTime.now())
        .countries;
    final language = await this.language?.call();
    if (cancelled()) return;
    String json() => jsonEncode(widgetData(
          openBags: openBags,
          atHome: atHome,
          origins: {for (final (code, coffees) in origins) code: coffees},
          photoOf: (c) => widgetPhoto(c, (path) => photos?.cached(path)),
          language: language,
        ));
    // First with what is here, so the widgets do not wait for the network.
    await _write(json());
    if (photos == null || cancelled()) return;
    final coffees = {
      for (final o in openBags) o.coffee.id: o.coffee,
      for (final i in atHomeOrder(atHome)) i.coffee.id: i.coffee,
    };
    await Future.wait([
      for (final c in coffees.values)
        if (!(widgetPhoto(c, (_) => null)?.own ?? false))
          if (CatalogPhoto.ofSnapshot(c.catalogSnapshot) case final p?)
            _fetch(photos, p),
    ]);
    if (cancelled()) return;
    await _write(json());
  }

  /// The front photo, or the small one when it is not there.
  static Future<void> _fetch(CatalogPhotos photos, CatalogPhoto photo) async {
    if (await photos.fetch(photo.front) == null) await photos.fetch(photo.thumb);
  }

  Future<void> _write(String? json) async {
    if (_written && json == _last) return;
    _written = true;
    _last = json;
    try {
      await write(json);
    } catch (_) {
      _written = false;
      rethrow;
    }
  }
}
