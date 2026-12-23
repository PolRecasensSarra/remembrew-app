import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/coffee_filter.dart';
import '../domain/freshness.dart';
import '../domain/models.dart';
import '../domain/stats.dart';
import '../domain/wrapped.dart';
import 'coffee_repository.dart';

/// Optional freshness reminders (local notifications, Android only).
///
/// At most two per bag, at 10:00: when it has rested and is ready to brew,
/// and when it enters its last week at its best. Everything is recomputed
/// from the library each time data or settings change.
class FreshnessNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'freshness',
      'Freshness reminders',
      channelDescription: 'When a bag is ready to brew and when to use it soon',
    ),
  );

  static const _wrappedDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'wrapped',
      'Your year in coffee',
      channelDescription: 'Once a year, when your year in coffee is ready',
    ),
  );

  /// What the notification of the year in coffee carries.
  static const _wrappedPayload = 'wrapped';

  static final _tapped = StreamController<String>.broadcast();
  static bool _launchRead = false;

  static final _coffeePayload = RegExp(r'^coffee/[0-9]{1,15}$');

  /// The route a notification with [payload] opens, or null when it only opens
  /// the app. Nothing else ever reaches the router.
  @visibleForTesting
  static String? routeOf(String? payload) {
    if (payload == null) return null;
    if (payload == _wrappedPayload) return '/wrapped';
    return _coffeePayload.hasMatch(payload) ? '/$payload' : null;
  }

  /// The routes asked for by tapping a notification, the one that opened the
  /// app first and only once.
  static Stream<String> openedRoutes() {
    StreamSubscription<String>? taps;
    late final StreamController<String> routes;
    routes = StreamController(
      onListen: () async {
        taps = _tapped.stream.listen(routes.add);
        if (_launchRead) return;
        _launchRead = true;
        try {
          final launch = await _plugin.getNotificationAppLaunchDetails();
          final route = routeOf(launch?.notificationResponse?.payload);
          if (launch != null && launch.didNotificationLaunchApp && route != null) {
            if (!routes.isClosed) routes.add(route);
          }
        } catch (e) {
          debugPrint('Opening notification not read: $e');
        }
      },
      onCancel: () => taps?.cancel(),
    );
    return routes.stream;
  }

  static Future<void> init() async {
    if (!supported || _ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (routeOf(response.payload) case final route?) _tapped.add(route);
      },
    );
    _ready = true;
  }

  /// Asks for the Android 13+ notification permission. True when allowed.
  static Future<bool> requestPermission() async {
    if (!supported) return false;
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Never throws: a reminder problem must not break the app.
  static Future<void> reschedule(CoffeeRepository repo, {required bool enabled}) async {
    if (!supported) return;
    try {
      await _reschedule(repo, enabled: enabled);
    } catch (e) {
      debugPrint('Freshness reminders not scheduled: $e');
    }
  }

  static Future<void> _reschedule(CoffeeRepository repo, {required bool enabled}) async {
    await init();
    await _plugin.cancelAll();
    if (!enabled) return;

    final atHome = await repo.search(const CoffeeFilter(shelf: ShelfView.atHome));
    for (final r in planReminders(atHome, DateTime.now())) {
      await _schedule(r, _details);
    }
    final wrapped = planWrapped(await repo.statsData(), DateTime.now());
    if (wrapped != null) await _schedule(wrapped, _wrappedDetails);
  }

  static Future<void> _schedule(PlannedReminder r, NotificationDetails details) =>
      _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: r.payload,
      );

  /// The day the year in coffee comes out: 1 December at 10:00. Null once it
  /// has passed, or when there will not be enough to show. Pure, like
  /// [planReminders].
  @visibleForTesting
  static PlannedReminder? planWrapped(StatsData data, DateTime now) {
    final when = DateTime(now.year, DateTime.december, 1, 10);
    if (!when.isAfter(now) || computeWrapped(data, today: when) == null) return null;
    return PlannedReminder(
      // The ones about a bag end in 1–4 and start at 11.
      id: 5,
      when: when,
      title: 'Your ${now.year} in coffee',
      body: "It's ready to open.",
      payload: _wrappedPayload,
    );
  }

  /// The reminders to schedule for [items] (the At home ones: open and
  /// unopened bags, a coffee possibly in both), given the current time [now].
  /// Pure, so it can be tested without the plugin.
  @visibleForTesting
  static List<PlannedReminder> planReminders(List<CoffeeListItem> items, DateTime now) {
    final out = <PlannedReminder>[];
    for (final item in items) {
      final c = item.coffee;
      if (!item.state.atHome) continue;
      final f = Freshness.of(c,
          form: item.bagForm,
          roastDate: item.roastDate,
          openedDate: item.openedDate,
          now: now);
      if (f == null || c.id == null) continue;
      // Slots 1–2 for the open bag, 3–4 for the unopened ones.
      final base = item.state == BagState.open ? 0 : 2;
      void at(int slot, DateTime day, String title, String body) {
        final when = DateTime(day.year, day.month, day.day, 10);
        if (!when.isAfter(now)) return;
        out.add(PlannedReminder(
            id: c.id! * 10 + base + slot, when: when, title: title, body: body,
            payload: 'coffee/${c.id}'));
      }

      if (f.readyOn.isAfter(f.roastDate)) {
        at(1, f.readyOn, '${c.name} is ready to brew',
            'It has rested since roasting and is entering its best days.');
      }
      at(2, f.useSoonFrom, 'Use ${c.name} soon', 'It has about a week left at its best.');
    }
    return out;
  }
}

/// One local notification to schedule.
class PlannedReminder {
  const PlannedReminder(
      {required this.id,
      required this.when,
      required this.title,
      required this.body,
      this.payload});
  final int id;
  final DateTime when;
  final String title;
  final String body;

  /// Says what to open when it is tapped; null only opens the app.
  final String? payload;
}
