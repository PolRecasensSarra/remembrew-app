import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A fresh repository, closed automatically after the test.
///
/// Every in-memory open shares one database (sqflite keeps a single instance
/// per path), so a test that needs a second, separate library must pass
/// [separate]: it then lives in its own temp file.
Future<CoffeeRepository> openTestRepo({bool separate = false}) async {
  sqfliteFfiInit();
  final path = separate ? tempDbPath('repo') : inMemoryDatabasePath;
  final repo = CoffeeRepository(await AppDatabase.open(databaseFactoryFfi, path));
  addTearDown(() async {
    if (repo.db.isOpen) await repo.close();
  });
  return repo;
}

/// A database file in a temp folder of its own, deleted after the test (even
/// when it fails). The folder keeps it apart from the other test files, which
/// run at the same time: a name made from the clock can repeat.
String tempDbPath(String name) {
  final folder = Directory.systemTemp.createTempSync('remembrew_${name}_');
  addTearDown(() => folder.deleteSync(recursive: true));
  return '${folder.path}/$name.db';
}

/// Waits for real file or database work to reach [done]. A fixed pause is too
/// short on a slow machine; this one fails only after ten seconds.
Future<void> waitUntil(bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 10)) fail('Still waiting after 10 s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
