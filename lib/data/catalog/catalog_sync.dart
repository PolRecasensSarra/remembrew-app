import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../domain/catalog_coffee.dart';
import '../../domain/catalog_files.dart';
import '../api/api_client.dart';
import '../api/content_client.dart';
import '../db/catalog_database.dart';

/// Why the last check for a newer catalog failed.
enum CatalogSyncFailure { offline, other }

/// Where the copy of the catalog stands.
enum CatalogSyncPhase {
  /// No copy yet and nothing is running.
  noCopy,

  /// No copy yet and the first one is being downloaded.
  downloading,

  /// There is a copy and the last check, if any, worked.
  upToDate,

  /// The last check failed; [CatalogSyncState.hasCopy] says whether there is
  /// still something to search.
  failed,
}

class CatalogSyncState {
  const CatalogSyncState({
    this.hasCopy = false,
    this.syncing = false,
    this.failure,
    this.checkedAt,
    this.revision = 0,
  });

  final bool hasCopy;
  final bool syncing;

  /// Null when the last check worked (or there was none).
  final CatalogSyncFailure? failure;

  /// The last check that worked.
  final DateTime? checkedAt;

  /// Grows each time the content of the copy changes: read it again then.
  final int revision;

  CatalogSyncPhase get phase {
    if (syncing && !hasCopy) return CatalogSyncPhase.downloading;
    if (failure != null) return CatalogSyncPhase.failed;
    return hasCopy ? CatalogSyncPhase.upToDate : CatalogSyncPhase.noCopy;
  }
}

/// Keeps [database] as the published catalog: with the patches when there is a
/// chain of them, else with the whole catalog. Only one check runs at a time,
/// and it never throws: [state] says how it went.
class CatalogSync extends ChangeNotifier {
  CatalogSync({required this.database, required this.content, DateTime Function()? now})
    : _now = now ?? DateTime.now {
    database.onReset = () {
      _set(hasCopy: false, checkedAt: null, changed: true);
      unawaited(sync());
    };
  }

  /// A check that worked is good for this long.
  static const freshFor = Duration(hours: 6);

  /// After a failed check, [syncIfStale] waits this long.
  static const retryAfter = Duration(minutes: 15);

  final CatalogDatabase database;
  final ContentClient content;
  final DateTime Function() _now;

  CatalogSyncState get state => _state;
  CatalogSyncState _state = const CatalogSyncState();

  DateTime? _failedAt;
  Future<void>? _running;

  /// Reads what the copy already has into [state]. No network.
  Future<void> load() async {
    try {
      final meta = await database.meta();
      _set(hasCopy: meta.version != null, checkedAt: meta.checkedAt);
    } catch (_) {
      // The next check says what is wrong.
    }
  }

  /// Checks only when the last good check is older than [freshFor] and the
  /// last failure older than [retryAfter]. For opening the library, coming
  /// back to the app and opening the search.
  Future<void> syncIfStale() async {
    await load();
    if (_recent(_failedAt, retryAfter)) return;
    if (_state.hasCopy && _recent(_state.checkedAt, freshFor)) return;
    await sync();
  }

  /// Checks now (pull to refresh, "Try again", a scanned code the server knows
  /// and the copy does not). Joins the check already running, if any.
  Future<void> sync() => _running ??= _sync().whenComplete(() {
    _running = null;
  });

  /// The phone lost or got back its network. Losing it needs no request to be
  /// known; getting it back repeats a check that failed.
  Future<void> networkChanged({required bool online}) async {
    if (!online) {
      _failedAt = _now();
      _set(failure: CatalogSyncFailure.offline);
      return;
    }
    // A check still running may fail for the network that was missing.
    await _running;
    if (_state.failure != null) await sync();
  }

  /// Whether [at] is less than [span] ago. A time in the future (the clock was
  /// changed) does not count.
  bool _recent(DateTime? at, Duration span) {
    if (at == null) return false;
    final since = _now().difference(at);
    return !since.isNegative && since < span;
  }

  Future<void> _sync() async {
    await load();
    _set(syncing: true);
    CatalogSyncFailure? failure;
    try {
      await _update();
      _failedAt = null;
    } catch (e) {
      _failedAt = _now();
      failure = e is ApiOffline ? CatalogSyncFailure.offline : CatalogSyncFailure.other;
    }
    await load();
    _set(syncing: false, failure: failure);
  }

  Future<void> _update() async {
    final local = (await database.meta()).version;
    final remote = CatalogVersion.fromJson(await content.versionFile());
    if (remote == null) throw const BadResponse();
    // Popular rides on version.json, so it can change with no new version.
    final popularChanged = await database.setPopular(remote.popular ?? const []);
    if (local == remote.version) {
      await database.setCheckedAt(_now());
      if (popularChanged) _set(changed: true);
      return;
    }
    final chain = local == null ? null : remote.chainFrom(local);
    if (chain != null) {
      try {
        await _applyPatches(chain);
        _set(changed: true);
        return;
      } on ApiOffline {
        rethrow;
      } catch (_) {
        // The whole catalog puts it right.
      }
    }
    await _downloadAll(remote);
    _set(changed: true);
  }

  Future<void> _applyPatches(List<CatalogPatchRef> chain) async {
    final patches = <CatalogPatch>[];
    for (final ref in chain) {
      final patch = CatalogPatch.fromJson(
        ContentClient.unzipJson(await content.dataFile(ref.file)),
      );
      if (patch == null || patch.from != ref.from || patch.to != ref.to) {
        throw const BadResponse();
      }
      patches.add(patch);
    }
    await database.applyPatches(patches, checkedAt: _now());
  }

  Future<void> _downloadAll(CatalogVersion remote) async {
    final coffees = [
      for (final c in await _download(remote.full, remote.version, 'coffees'))
        ?CatalogCoffee.fromJson(c),
    ];
    if (coffees.isEmpty) throw const BadResponse();
    final roasters = [
      for (final r in await _download(remote.roasters, remote.version, 'roasters'))
        ?CatalogRoaster.fromJson(r),
    ];
    await database.replaceAll(
      version: remote.version,
      coffees: coffees,
      roasters: roasters,
      checkedAt: _now(),
    );
  }

  /// The list under [key] of a data file, once its size and hash are right.
  Future<List<Object?>> _download(CatalogDataFile file, int version, String key) async {
    final bytes = await content.dataFile(file.file);
    if (bytes.length != file.bytes || sha256.convert(bytes).toString() != file.sha256) {
      throw const BadResponse();
    }
    final json = ContentClient.unzipJson(bytes);
    final list = json[key];
    if (json['version'] != version || list is! List<Object?>) throw const BadResponse();
    return list;
  }

  static const _keep = Object();

  /// Changes what is given of [state] and tells the listeners.
  void _set({
    bool? hasCopy,
    bool? syncing,
    Object? failure = _keep,
    Object? checkedAt = _keep,
    bool changed = false,
  }) {
    final old = _state;
    final next = CatalogSyncState(
      hasCopy: hasCopy ?? old.hasCopy,
      syncing: syncing ?? old.syncing,
      failure: identical(failure, _keep) ? old.failure : failure as CatalogSyncFailure?,
      checkedAt: identical(checkedAt, _keep) ? old.checkedAt : checkedAt as DateTime?,
      revision: old.revision + (changed ? 1 : 0),
    );
    if (next.hasCopy == old.hasCopy &&
        next.syncing == old.syncing &&
        next.failure == old.failure &&
        next.checkedAt == old.checkedAt &&
        next.revision == old.revision) {
      return;
    }
    _state = next;
    notifyListeners();
  }
}
