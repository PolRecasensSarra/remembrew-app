import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/providers.dart';

/// The coffees of the catalog opened lately, newest first, kept on the phone.
class RecentlyViewed {
  const RecentlyViewed(this._prefs);
  final SharedPreferences _prefs;

  static const key = 'discover.recentlyViewed';
  static const max = 20;

  List<String> ids() => _prefs.getStringList(key) ?? const [];

  /// Puts [catalogId] first, once, and keeps the latest [max].
  Future<List<String>> add(String catalogId) async {
    final next = [catalogId, ...ids().where((id) => id != catalogId)].take(max).toList();
    await _prefs.setStringList(key, next);
    return next;
  }
}

class RecentlyViewedNotifier extends Notifier<List<String>> {
  @override
  List<String> build() => RecentlyViewed(ref.watch(sharedPrefsProvider)).ids();

  Future<void> add(String catalogId) async {
    state = await RecentlyViewed(ref.read(sharedPrefsProvider)).add(catalogId);
  }
}

final recentlyViewedProvider =
    NotifierProvider<RecentlyViewedNotifier, List<String>>(RecentlyViewedNotifier.new);
