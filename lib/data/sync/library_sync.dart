import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../coffee_repository.dart';
import '../freshness_notifications.dart';
import '../photo_storage.dart';
import 'library_store.dart';
import 'photo_sync.dart';
import 'library_sync_api.dart';

/// Why [LibrarySync.request] is called.
enum SyncTrigger { opened, resumed, paused, network, changed, signOut }

/// How [LibrarySync.runOnce] ended: nothing is left, worth trying again, or
/// there is no session any more.
enum SyncOutcome { done, retryLater, stop }

/// Keeps one account's library and its copy in the cloud the same. Nothing is
/// shown: what cannot be done now is tried again later.
///
/// What is left to upload is noted by the database itself (`sync_outbox`), so
/// only the open account's library goes.
class LibrarySync {
  LibrarySync({
    required this.repository,
    required this.api,
    required this.settings,
    required this.onSessionExpired,
    this.photos,
    DateTime Function()? now,
    Timer Function(Duration, void Function())? timer,
  })  : _now = now ?? DateTime.now,
        _timer = timer ?? Timer.new {
    _changes = repository.changes.listen((_) => request(SyncTrigger.changed));
  }

  /// How long after the last change it is uploaded: at once for the user, and
  /// long enough to send together what one tap writes.
  static const settle = Duration(seconds: 2);

  /// How long a pass holds the library after its last page, and how soon the
  /// app looks again while another holds it.
  static const lockTime = Duration(minutes: 2);
  static const lockRetry = Duration(seconds: 5);
  static const firstPause = Duration(minutes: 1);
  static const longestPause = Duration(minutes: 15);

  /// The most one request takes: items, bytes and characters of one item.
  static const maxItems = 500;
  static const maxBytes = 900000;
  static const maxItemChars = 32768;

  final CoffeeRepository repository;
  final LibrarySyncApi api;
  final SyncSettings settings;
  final Future<void> Function() onSessionExpired;

  /// The user's own photos (card BumxdFXf); null where they do not move.
  final PhotoSync? photos;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _timer;

  /// Who holds the lock: the app and the background task share the database.
  final String _lockId = List.generate(4, (_) => Random.secure().nextInt(1 << 32)).join('-');

  /// Running for [runOnce]: WorkManager does the waiting, not this.
  bool _once = false;
  bool _expired = false;

  late final StreamSubscription<int> _changes;
  final _settingsApplied = StreamController<void>.broadcast();

  /// The account's settings changed in the cloud.
  Stream<void> get settingsApplied => _settingsApplied.stream;

  Future<void>? _running;
  bool _again = false;
  bool _disposed = false;
  bool _ok = false;
  Timer? _settling;
  Timer? _retry;
  Duration? _pause;
  DateTime? _pausedUntil;

  /// The pause of the photos alone, after one failed (card BumxdFXf).
  Duration? _photoPause;
  DateTime? _photosAfter;
  Timer? _photoRetry;

  /// Syncs now; a change waits [settle] after the last one.
  Future<void> request(SyncTrigger trigger) {
    if (_disposed) return Future.value();
    switch (trigger) {
      case SyncTrigger.changed:
        _settling?.cancel();
        _settling = _timer(settle, _settled);
        return Future.value();
      case SyncTrigger.opened || SyncTrigger.resumed || SyncTrigger.network:
        _pause = null;
        _pausedUntil = null;
        _photoPause = null;
        _photosAfter = null;
        _photoRetry?.cancel();
      case SyncTrigger.paused || SyncTrigger.signOut:
        break;
    }
    return _run();
  }

  Future<void> _settled() async {
    if (_disposed || (_pausedUntil?.isAfter(_now()) ?? false)) return;
    try {
      // What the cloud brought is a change too, with nothing to upload.
      if ((await repository.db.query('sync_outbox', limit: 1)).isEmpty) return;
    } catch (_) {
      return;
    }
    await _run();
  }

  /// Downloads everything, for a phone with nothing yet. False when it could
  /// not finish.
  Future<bool> restore() async {
    await request(SyncTrigger.opened);
    return _ok;
  }

  /// One pass for the background task.
  Future<SyncOutcome> runOnce() async {
    _once = true;
    await _run();
    if (_expired) return SyncOutcome.stop;
    if (!_ok) return SyncOutcome.retryLater;
    return await hasUnsent() ? SyncOutcome.retryLater : SyncOutcome.done;
  }

  /// The background task may have changed the account's settings.
  void settingsReloaded() {
    if (!_disposed) _settingsApplied.add(null);
  }

  /// Whether something is still only on this phone.
  Future<bool> hasUnsent() async =>
      (await repository.db.query('sync_outbox', limit: 1)).isNotEmpty ||
      (await photos?.hasPending() ?? false);

  /// One pass at a time; a request made during one adds another after it.
  Future<void> _run() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _pass();
        } while (_again && _ok && !_disposed);
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _pass() async {
    _retry?.cancel();
    _ok = false;
    var locked = false;
    try {
      locked = await _lock();
      if (!locked) {
        if (!_once) _retry = _timer(lockRetry, _run);
        return;
      }
      // Items that do not fit stay noted and are not tried again in this pass.
      final tooLarge = <(String, String)>{};
      // Past the day's maximum of uploads: this pass only downloads.
      ApiRateLimited? limited;
      var more = true;
      while (more) {
        if (_disposed) return;
        final batch = limited == null ? await _batch(tooLarge) : <(SyncItem, int)>[];
        final cursor = await readMeta(repository.db, 'cursor');
        final SyncPage page;
        try {
          page = await api.sync(cursor, [for (final (item, _) in batch) item]);
        } on ApiRateLimited catch (e) {
          if (batch.isEmpty) rethrow;
          limited = e;
          continue;
        }
        if (_disposed) return;
        await _store(page, batch);
        if (_disposed) return;
        await _lock();
        final left = await repository.db.query('sync_outbox');
        more = page.more ||
            limited == null && left.any((r) => !tooLarge.contains((r['kind'], r['uuid'])));
      }
      if (photos case final photos? when !(_photosAfter?.isAfter(_now()) ?? false)) {
        final round = await photos.run(_lock);
        if (_disposed) return;
        // A photo uploaded notes its coffee: that goes up in the next round.
        final noted = (await repository.db.query('sync_outbox', limit: 1)).isNotEmpty;
        if (round == PhotoRound.failed) {
          // Its own pause: a photo must never hold back the user's changes.
          final pause = _photoPause == null ? firstPause : _photoPause! * 2;
          _photoPause = pause > longestPause ? longestPause : pause;
          _photosAfter = _now().add(_photoPause!);
          _photoRetry?.cancel();
          if (!_once) _photoRetry = _timer(_photoPause!, _run);
        } else {
          _photoPause = null;
          _photosAfter = null;
        }
        if (noted || (round == PhotoRound.more && !_once)) _again = true;
      }
      // What is unsent stays noted and is tried again after a pause.
      if (limited != null) throw limited;
      _ok = true;
      _pause = null;
      _pausedUntil = null;
    } on SessionExpired {
      _expired = true;
      await _unlock();
      locked = false;
      dispose();
      await onSessionExpired();
    } catch (e) {
      if (_disposed) return;
      debugPrint('Library not synced: $e');
      final pause = _pause == null ? firstPause : _pause! * 2;
      _pause = pause > longestPause ? longestPause : pause;
      _pausedUntil = _now().add(_pause!);
      if (!_once) _retry = _timer(_pause!, _run);
    } finally {
      if (locked) await _unlock();
    }
  }

  /// Takes the library for this pass, or keeps it. False while another has it.
  Future<bool> _lock() => repository.db.transaction((txn) async {
        final now = _now().millisecondsSinceEpoch;
        final held = (await readMeta(txn, 'lock'))?.split('|');
        if (held != null && held.first != _lockId && int.parse(held.last) > now) return false;
        await writeMeta(txn, 'lock', '$_lockId|${now + lockTime.inMilliseconds}');
        return true;
      }, exclusive: true);

  Future<void> _unlock() async {
    try {
      await repository.db.delete('sync_meta',
          where: "key = 'lock' AND value LIKE ?", whereArgs: ['$_lockId|%']);
    } catch (e) {
      // The library closed meanwhile: the lock runs out by itself.
      debugPrint('Sync lock not removed: $e');
    }
  }

  /// The next items to upload, each with the `seq` it had.
  Future<List<(SyncItem, int)>> _batch(Set<(String, String)> tooLarge) =>
      repository.db.transaction((txn) async {
        final batch = <(SyncItem, int)>[];
        var bytes = 0;
        for (final row in await txn.query('sync_outbox', orderBy: 'seq')) {
          final kind = row['kind'] as String, uuid = row['uuid'] as String;
          // A row that is gone with its coffee or equipment goes as deleted.
          final data = row['deleted'] == 1 ? null : await readItem(txn, kind, uuid, settings);
          final item = SyncItem(kind, uuid, data);
          if (data != null && jsonEncode(data).length > maxItemChars) {
            if (tooLarge.add((kind, uuid))) debugPrint('Sync: $kind $uuid is too large');
            continue;
          }
          final size = utf8.encode(jsonEncode(item.toJson())).length + 1;
          if (batch.isNotEmpty && bytes + size > maxBytes) break;
          bytes += size;
          batch.add((item, row['seq'] as int));
          if (batch.length == maxItems) break;
        }
        return batch;
      });

  /// Applies an answer and forgets what it confirms, all or nothing.
  Future<void> _store(SyncPage page, List<(SyncItem, int)> batch) async {
    final applied = Applied();
    await repository.update((txn) async {
      await setApplying(txn, true);
      if (page.resync) {
        await writeMeta(txn, 'resync', '1');
        await txn.delete('sync_seen');
      }
      final resyncing = await readMeta(txn, 'resync') == '1';

      final sent = {for (final (item, seq) in batch) (item.kind, item.id): seq};
      final pending = {
        for (final r in await txn.query('sync_outbox'))
          if (sent[(r['kind'], r['uuid'])] != r['seq'])
            (r['kind'] as String, r['uuid'] as String),
      };
      await applyChanges(txn, page.changes, pending, applied);

      for (final (item, seq) in batch) {
        final confirmed = await txn.delete('sync_outbox',
            where: 'kind = ? AND uuid = ? AND seq = ?', whereArgs: [item.kind, item.id, seq]);
        if (confirmed > 0 && item.data == null) {
          await txn.delete('sync_extra',
              where: 'kind = ? AND uuid = ?', whereArgs: [item.kind, item.id]);
        }
      }

      if (resyncing) {
        // What was just sent does not come back, but it is in the cloud.
        for (final item in [...page.changes, for (final (item, _) in batch) item]) {
          await txn.rawInsert('INSERT OR IGNORE INTO sync_seen (kind, uuid) VALUES (?, ?)',
              [item.kind, item.id]);
        }
        if (!page.more) {
          await dropUnseen(txn, applied);
          await writeMeta(txn, 'resync', null);
        }
      }
      await writeMeta(txn, 'cursor', page.cursor);
      await setApplying(txn, false);
      return applied.library;
    });

    if (applied.settings case final data?) {
      await settings.write(data);
      if (!_disposed) _settingsApplied.add(null);
    }
    for (final photo in applied.photos) {
      await PhotoStorage.delete(photo);
    }
    if (applied.purchases && !_disposed) {
      await FreshnessNotifications.reschedule(repository,
          enabled: settings.prefs.getBool('${settings.prefix}freshnessNotifications') ?? false);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _settling?.cancel();
    _retry?.cancel();
    _photoRetry?.cancel();
    unawaited(_changes.cancel());
    unawaited(_settingsApplied.close());
  }
}
