import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/library_files.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Cut implements Exception {}

void main() {
  late Directory root;
  late SharedPreferences prefs;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('remembrew_files_');
    addTearDown(() => root.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  String legacyDb() => p.join(root.path, AppDatabase.fileName);
  String legacyPhoto() => p.join(root.path, 'photos', 'coffee_1.jpg');

  LibraryFiles files({MigrationStep? cutAt}) => LibraryFiles(
        factory: databaseFactoryFfi,
        databasesDir: root.path,
        documentsDir: root.path,
        prefs: prefs,
        onStep: (step) {
          if (step == cutAt) throw _Cut();
        },
      );

  /// The library of before accounts: one coffee with a photo, and settings.
  Future<void> seedLegacy() async {
    Directory(p.join(root.path, 'photos')).createSync();
    File(legacyPhoto()).writeAsStringSync('photo');
    final repo = CoffeeRepository(await AppDatabase.open(databaseFactoryFfi, legacyDb()));
    await repo.saveCoffee(Coffee(name: 'Old coffee', photoPath: legacyPhoto()));
    await repo.close();
    await prefs.setString('currency', 'GBP');
    await prefs.setBool('freshnessNotifications', true);
    await prefs.setStringList('recentSearches', ['kenya']);
    await prefs.setString('themeMode', 'dark');
  }

  /// The coffees of [uid], then closed again.
  Future<List<Coffee>> coffeesOf(LibraryFiles f, String uid) async {
    final repo = CoffeeRepository(await f.open(uid));
    final list = await repo.search(const CoffeeFilter());
    await repo.close();
    return [for (final item in list) item.coffee];
  }

  Future<void> expectMigrated(String uid) async {
    final coffees = await coffeesOf(files(), uid);
    expect(coffees.single.name, 'Old coffee');
    final photo = p.join(root.path, 'photos', uid, 'coffee_1.jpg');
    expect(coffees.single.photoPath, photo);
    expect(File(photo).readAsStringSync(), 'photo');
    expect(File(legacyDb()).existsSync(), isFalse);
    expect(File(legacyPhoto()).existsSync(), isFalse);
    expect(prefs.getString(LibraryFiles.ownerKey), uid);
    expect(prefs.getString(LibraryFiles.claimKey), isNull);
    expect(prefs.getString('$uid.currency'), 'GBP');
    expect(prefs.getBool('$uid.freshnessNotifications'), isTrue);
    expect(prefs.getStringList('$uid.recentSearches'), ['kenya']);
    expect(prefs.getString('currency'), isNull);
    // The theme belongs to the phone.
    expect(prefs.getString('themeMode'), 'dark');
  }

  test('the first account takes the library and settings from before', () async {
    await seedLegacy();
    await expectMigrated('first');
  });

  test('a second account starts empty and sees none of it', () async {
    await seedLegacy();
    await expectMigrated('first');
    expect(await coffeesOf(files(), 'second'), isEmpty);
    expect(prefs.getString('second.currency'), isNull);
    await expectMigrated('first');
  });

  for (final step in MigrationStep.values) {
    test('cut at ${step.name}, it finishes the next time', () async {
      await seedLegacy();
      await expectLater(files(cutAt: step).open('first'), throwsA(isA<_Cut>()));
      await expectMigrated('first');
    });
  }

  test('a cut migration is not taken over by another account', () async {
    await seedLegacy();
    await expectLater(
        files(cutAt: MigrationStep.renamed).open('first'), throwsA(isA<_Cut>()));
    expect(await coffeesOf(files(), 'second'), isEmpty);
    await expectMigrated('first');
  });

  test('without an old library the account starts empty', () async {
    expect(await coffeesOf(files(), 'first'), isEmpty);
    expect(prefs.getString(LibraryFiles.ownerKey), 'first');
  });

  test('delete removes only that account', () async {
    await seedLegacy();
    await expectMigrated('first');
    await coffeesOf(files(), 'second');
    await prefs.setString(LibraryFiles.pendingDeleteKey, 'first');
    await files().finishPendingDelete();

    expect(File(files().databasePath('first')).existsSync(), isFalse);
    expect(files().photosDir('first').existsSync(), isFalse);
    expect(prefs.getString('first.currency'), isNull);
    expect(prefs.getString(LibraryFiles.pendingDeleteKey), isNull);
    expect(File(files().databasePath('second')).existsSync(), isTrue);
    await files().finishPendingDelete();
  });
}
