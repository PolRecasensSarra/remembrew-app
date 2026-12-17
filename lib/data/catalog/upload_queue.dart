import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/catalog_merge.dart';
import '../../domain/catalog_submission.dart';
import '../../domain/duplicate_keys.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../api/api_client.dart';
import '../api/coffee_api.dart';
import '../coffee_repository.dart';
import '../db/catalog_database.dart';
import 'library_reconciler.dart' show EditingCoffees;
import 'photo_encoder.dart';

/// Why [UploadQueue.request] is called.
enum UploadTrigger { opened, resumed, network, saved, edited }

/// Sends the coffees of one library that are `waitingUpload` to the Coffee DB,
/// oldest first and one at a time, and then what the user changed of the
/// coffees that are already there. Nothing is shown: what cannot be sent now
/// is tried again later.
///
/// The queue is the library itself, so only the open account's coffees go.
class UploadQueue {
  UploadQueue({
    required this.repository,
    required this.api,
    required this.encoder,
    required this.prefs,
    required this.settingsPrefix,
    required this.editing,
    required this.appVersion,
    required this.emailVerified,
    this.catalog,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleeper,
  })  : _now = now ?? DateTime.now,
        _sleep = sleeper ?? Future<void>.delayed {
    editing.addListener(_edited);
  }

  /// Account settings: the coffees the user said this one is not, and the
  /// coffees the server refused (by coffee uuid).
  static const dismissedSetting = 'uploadDismissed';
  static const invalidSetting = 'uploadInvalid';

  /// Account settings: the last changes sent of each coffee (by coffee uuid).
  static const suggestedSetting = 'uploadSuggested';

  /// What the server asks between two submissions.
  static const spacing = Duration(seconds: 30);

  /// How long after a failure that is not about the coffee nothing is tried.
  static const pause = Duration(minutes: 15);

  static const _tooLarge = 'large:';

  final CoffeeRepository repository;
  final CatalogDatabase? catalog;
  final CoffeeApi api;
  final PhotoEncoder encoder;
  final SharedPreferences prefs;

  /// The account's prefix of its settings keys.
  final String settingsPrefix;
  final EditingCoffees editing;
  final String appVersion;
  final bool Function() emailVerified;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  Future<void>? _running;
  bool _again = false;
  bool _unpause = false;
  bool _allowAgain = false;
  bool _disposed = false;

  /// The account cannot send now: until the app is opened again.
  bool _forbidden = false;
  DateTime? _pausedUntil;
  DateTime? _lastSent;

  /// Coffees given a new id in this session, after theirs was taken.
  final _renamed = <String>{};

  /// The similar coffees the user said [uuid] is not: they go with it.
  Future<void> dismiss(String uuid, List<String> ids) => _put(dismissedSetting, uuid, ids);

  void _edited() => unawaited(request(UploadTrigger.edited));

  void dispose() {
    _disposed = true;
    editing.removeListener(_edited);
  }

  /// Completes when this pass is over. Never throws.
  Future<void> request(UploadTrigger trigger) {
    if (_disposed) return Future.value();
    switch (trigger) {
      case UploadTrigger.opened || UploadTrigger.resumed:
        _allowAgain = true;
      case UploadTrigger.network || UploadTrigger.saved:
        _unpause = true;
      case UploadTrigger.edited:
        break;
    }
    _again = true;
    return _running ??= _loop();
  }

  Future<void> _loop() async {
    // So that [_running] is set before it can be cleared.
    await Future<void>.value();
    while (_again && !_disposed) {
      _again = false;
      if (_allowAgain) _forbidden = false;
      if (_unpause) _pausedUntil = null;
      _allowAgain = _unpause = false;
      final until = _pausedUntil;
      if (_forbidden || (until != null && _now().isBefore(until))) continue;
      try {
        await _pass();
      } catch (e) {
        debugPrint('Coffees not sent: $e');
        _pausedUntil = _now().add(pause);
      }
    }
    _running = null;
  }

  Future<void> _pass() async {
    final waiting = await repository.coffeesWhere(
      repository.db,
      'catalog_status = ?',
      [CatalogStatus.waitingUpload.name],
    )
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final queued in waiting) {
      // The server refuses an unverified email: not worth a call.
      if (_disposed || !emailVerified()) return;
      if (_refused(queued.uuid) || editing.contains(queued.id!)) continue;
      final last = _lastSent;
      if (last != null) {
        final wait = last.add(spacing).difference(_now());
        if (wait > Duration.zero) await _sleep(wait);
      }
      if (_disposed) return;
      // It may have been edited or deleted meanwhile.
      final coffee = await repository.getCoffee(queued.id!);
      if (coffee == null ||
          coffee.catalogStatus != CatalogStatus.waitingUpload ||
          coffee.catalogId == null ||
          coffee.name.trim().isEmpty ||
          (coffee.roaster ?? '').trim().isEmpty ||
          editing.contains(coffee.id!)) {
        continue;
      }
      if (!await _send(coffee)) return;
    }
    await _passChanges();
  }

  Future<void> _passChanges() async {
    final linked = await repository.coffeesWhere(
      repository.db,
      'catalog_status IN (?, ?) AND catalog_id IS NOT NULL',
      [CatalogStatus.verified.name, CatalogStatus.unverified.name],
    )
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    for (final listed in linked) {
      if (_disposed || !emailVerified()) return;
      if (editing.contains(listed.id!) || _changesToSend(listed) == null) continue;
      final last = _lastSent;
      if (last != null) {
        final wait = last.add(spacing).difference(_now());
        if (wait > Duration.zero) await _sleep(wait);
      }
      if (_disposed) return;
      // It may have been edited or deleted meanwhile.
      final coffee = await repository.getCoffee(listed.id!);
      if (coffee == null || editing.contains(coffee.id!)) continue;
      final changes = _changesToSend(coffee);
      if (changes == null) continue;
      if (!await _sendChanges(coffee, changes)) return;
    }
  }

  /// What to propose of [coffee], or null when the user has nothing new to say
  /// since the last time.
  Map<String, Object?>? _changesToSend(Coffee coffee) {
    final status = coffee.catalogStatus;
    final id = coffee.catalogId;
    if (id == null ||
        (status != CatalogStatus.verified && status != CatalogStatus.unverified)) {
      return null;
    }
    final record = _read(suggestedSetting)[coffee.uuid];
    final sent = record is Map && record['id'] == id ? record : null;
    final before = sent?['changes'] is Map ? sent!['changes'] as Map : const {};
    final changes = catalogChangesOf(coffee);
    // Refused by the server: another version of the app may send it well.
    final refused = sent?['refused'];
    if (refused != null && refused != appVersion) return changes;

    final mine = submissionOf(coffee);
    String slice(Map<Object?, Object?> body, List<String> unit) =>
        jsonEncode([for (final key in unit) body[key]]);
    var news = false;
    final reverted = <List<String>>[];
    for (final unit in catalogChangeUnits) {
      if (unit.any(changes.containsKey)) {
        news |= slice(changes, unit) != slice(before, unit);
      } else if (unit.any(before.containsKey) && slice(mine, unit) != slice(before, unit)) {
        // The user went back on it. (One the catalog now has is still as sent.)
        news = true;
        reverted.add(unit);
      }
    }
    if (!news) return null;
    // The user's own coffee, not reviewed yet, has already taken what was sent:
    // going back has to be said with the value.
    if (status == CatalogStatus.unverified) {
      for (final unit in reverted) {
        if (!hasCatalogUnit(coffee, unit)) continue;
        for (final key in unit) {
          if (mine.containsKey(key)) changes[key] = mine[key];
        }
      }
    }
    return changes;
  }

  /// Sends [changes] of [coffee]; false to stop the pass.
  Future<bool> _sendChanges(Coffee coffee, Map<String, Object?> changes) async {
    final id = coffee.catalogId!;
    Future<bool> attempt({bool fresh = false}) =>
        api.suggest(id, changes, freshIdToken: fresh);
    Future<void> remember([String? refused]) => changes.isEmpty
        ? _forget(suggestedSetting, coffee.uuid)
        : _put(suggestedSetting, coffee.uuid,
            {'id': id, 'changes': changes, 'refused': ?refused});
    try {
      bool created;
      try {
        created = await attempt();
      } on ApiForbidden {
        // The email may have been verified after the token was made.
        created = await attempt(fresh: true);
      }
      // Only a change taken counts for the server's limit.
      if (created) _lastSent = _now();
      await remember();
    } on ApiForbidden {
      _forbidden = true;
      return false;
    } on ApiInvalid catch (e) {
      debugPrint('Changes refused: $e');
      await remember(appVersion);
    } on ApiNotFound {
      // Not in the catalog any more.
      await remember();
    } on ApiException catch (e) {
      debugPrint('Changes not sent: $e');
      _pausedUntil = _now().add(pause);
      return false;
    }
    return true;
  }

  /// Refused by the server, and this version of the app would send the same.
  bool _refused(String uuid) {
    final mark = _read(invalidSetting)[uuid];
    return mark == appVersion || mark == '$_tooLarge$appVersion';
  }

  /// Sends [coffee]; false to stop the pass.
  Future<bool> _send(Coffee coffee) async {
    final uuid = coffee.uuid;
    final dismissed = _read(dismissedSetting)[uuid];
    final body = submissionOf(
      coffee,
      roasterId: await _roasterId(coffee.roaster!),
      dismissed: dismissed is List ? dismissed.whereType<String>().toList() : const [],
    );
    // Kept before sending: if the answer is lost, the retry does not say what
    // the server took.
    if (coffee.catalogSnapshot == null) {
      await _change(coffee, (c) => c..catalogSnapshot = snapshotOfSubmission(body, coffee.roaster));
    }
    final mark = _read(invalidSetting)[uuid];
    final photo = coffee.photoPath;
    final front = photo == null || (mark is String && mark.startsWith(_tooLarge))
        ? null
        : await encoder.encode(photo);
    if (_disposed) return false;
    try {
      final result = await _submit(body, front);
      await _sent(coffee, body, result);
      await _forget(dismissedSetting, uuid);
      await _forget(invalidSetting, uuid);
    } on ApiDuplicate catch (e) {
      await _duplicate(coffee, e.existing);
    } on ApiForbidden {
      _forbidden = true;
      return false;
    } on ApiInvalid catch (e) {
      debugPrint('Coffee refused: $e');
      await _put(invalidSetting, uuid, appVersion);
    } on ApiTooLarge catch (e) {
      debugPrint('Coffee refused: $e');
      await _put(invalidSetting, uuid, '$_tooLarge$appVersion');
    } on ApiException catch (e) {
      debugPrint('Coffees not sent: $e');
      _pausedUntil = _now().add(pause);
      return false;
    }
    return true;
  }

  Future<SubmitResult> _submit(Map<String, Object?> body, List<int>? front) async {
    Future<SubmitResult> attempt({bool fresh = false}) async {
      final result =
          await api.submit(body, front: front, freshIdToken: fresh, cancelled: () => _disposed);
      // Only a coffee taken counts for the server's limit.
      if (result.created) _lastSent = _now();
      return result;
    }

    try {
      return await attempt();
    } on ApiForbidden {
      // The email may have been verified after the token was made.
      return await attempt(fresh: true);
    }
  }

  /// The catalog's roaster with that name, when there is exactly one.
  Future<String?> _roasterId(String name) async {
    final database = catalog;
    if (database == null) return null;
    final key = roasterNameKey(name);
    final same = [
      for (final r in await database.roasters())
        if (roasterNameKey(r.name) == key) r.id,
    ];
    return key.isNotEmpty && same.length == 1 ? same.single : null;
  }

  Future<void> _sent(Coffee sent, Map<String, Object?> body, SubmitResult result) =>
      _change(sent, (c) {
        switch (result.status) {
          case 'rejected' || 'deleted':
            return _unlink(c);
          case 'merged':
            return c
              ..catalogId = result.mergedInto
              ..catalogSnapshot = null
              ..catalogStatus = CatalogStatus.unverified;
        }
        // 201: the server has exactly this. A retry keeps the first snapshot.
        if (result.created) c.catalogSnapshot = snapshotOfSubmission(body, sent.roaster);
        return c
          ..catalogStatus = result.status == 'approved'
              ? CatalogStatus.verified
              : CatalogStatus.unverified;
      });

  /// Someone else added it first: the coffee is linked to theirs.
  Future<void> _duplicate(Coffee sent, Map<String, Object?>? existing) async {
    final id = existing?['id'];
    if (id is! String || id.isEmpty) {
      // The id belongs to someone else: a new one, once.
      if (_renamed.add(sent.uuid)) {
        await _change(sent, (c) => c
          ..catalogId = newUuidV7()
          ..catalogSnapshot = null);
      } else {
        await _put(invalidSetting, sent.uuid, appVersion);
      }
      return;
    }
    final entry = await catalog?.coffee(id);
    await _change(sent, (c) {
      final status = existing!['status'];
      if (status == 'rejected' || status == 'deleted') return _unlink(c);
      final linked = c
        ..catalogId = id
        ..catalogSnapshot = null
        ..catalogStatus =
            status == 'approved' ? CatalogStatus.verified : CatalogStatus.unverified;
      // Without a snapshot only the empty fields are filled.
      return entry == null ? linked : mergeFromCatalog(linked, entry);
    });
    await _forget(dismissedSetting, sent.uuid);
  }

  static Coffee _unlink(Coffee c) => c
    ..catalogId = null
    ..catalogSnapshot = null
    ..catalogUpdatedAt = null
    ..catalogStatus = CatalogStatus.personal;

  /// Writes what [change] makes of the coffee [sent], if it is still there.
  Future<void> _change(Coffee sent, Coffee Function(Coffee current) change) async {
    if (_disposed) return;
    await repository.update((txn) async {
      final found = await repository.coffeesWhere(
        txn,
        'id = ? AND catalog_id = ?',
        [sent.id, sent.catalogId],
      );
      if (found.isEmpty) return false;
      final next = change(found.single)..updatedAt = _now();
      await repository.writeCoffee(txn, next);
      return true;
    });
  }

  Map<String, Object?> _read(String setting) {
    try {
      final value = jsonDecode(prefs.getString('$settingsPrefix$setting') ?? '{}');
      return value is Map<String, Object?> ? value : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> _put(String setting, String uuid, Object value) =>
      prefs.setString('$settingsPrefix$setting', jsonEncode(_read(setting)..[uuid] = value));

  Future<void> _forget(String setting, String uuid) async {
    final map = _read(setting);
    if (map.remove(uuid) == null) return;
    await prefs.setString('$settingsPrefix$setting', jsonEncode(map));
  }
}
