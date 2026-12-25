import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/l10n.dart';
import '../catalog/catalog_photos.dart';
import '../coffee_repository.dart';
import 'widget_data.dart';
import 'widget_links.dart';

/// Keeps the home screen widgets (Android only) up to date with the library.
/// Everything is written even when there is no widget yet, so a new one starts
/// full. Never throws: a widget problem must not break the app.
class WidgetUpdater {
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Always the whole name: the `dev` app has another package.
  static const _package = 'com.polrecasens.remembrew.widget';
  static const _widgets = ['OpenBagWidget', 'AtHomeWidget', 'OriginsMapWidget'];

  static final _writer = WidgetWriter((json) async {
    await HomeWidget.saveWidgetData<String>('widgets', json);
    for (final name in _widgets) {
      await HomeWidget.updateWidget(qualifiedAndroidName: '$_package.$name');
    }
  }, language: () async => AppLanguage.read(await SharedPreferences.getInstance()).code);

  static Future<void> update(CoffeeRepository repo, CatalogPhotos? photos) =>
      _guard(() => _writer.update(repo, photos));

  /// Empties the widgets: nobody is signed in.
  static Future<void> clear() => _guard(_writer.clear);

  /// The routes asked for by tapping a widget, the one that opened the app
  /// included. Null where there are no widgets.
  static Stream<String>? get routes => supported ? HomeWidget.launches(widgetRoute) : null;

  static Future<void> _guard(Future<void> Function() action) async {
    if (!supported) return;
    try {
      await action();
    } catch (e) {
      debugPrint('Home screen widgets not updated: $e');
    }
  }
}
