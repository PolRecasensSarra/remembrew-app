import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';

const _folder = 'test/fixtures/wrapped';

/// A file of `test/fixtures/wrapped`.
Object? wrappedFixture(String name) => jsonDecode(File('$_folder/$name').readAsStringSync());

DateTime? _date(Object? text) => text == null ? null : DateTime.parse(text as String);

/// The library of one of the made-up people. Their coffees are numbered from
/// 0 there and from 1 here, as in a database.
StatsData person(String who) {
  final json = (wrappedFixture('people.json')! as Map<String, dynamic>)[who] as Map<String, dynamic>;
  return StatsData(
    coffees: [
      for (final c in (json['coffees'] as List).cast<Map<String, dynamic>>())
        Coffee(
          id: (c['id'] as int) + 1,
          name: c['name'] as String,
          roaster: c['roaster'] as String?,
          rating: (c['rating'] as num?)?.toDouble(),
          flavorTags: (c['flavors'] as List).cast<String>(),
          origins: [
            for (final (i, code) in [
              ...(c['countries'] as List).cast<String?>(),
              if ((c['countries'] as List).isEmpty) null,
            ].indexed)
              Origin(countryCode: code, altitudeMin: i == 0 ? c['alt'] as int? : null),
          ],
        ),
    ],
    purchases: [
      for (final (i, b) in (json['bags'] as List).cast<Map<String, dynamic>>().indexed)
        Purchase(
          id: i + 1,
          coffeeId: (b['coffee'] as int) + 1,
          date: _date(b['date']),
          weightG: b['grams'] as int?,
          openedDate: _date(b['opened']),
          finishedDate: _date(b['finished']),
        ),
    ],
  );
}

/// The typeface of Wrapped: every size depends on its real letters.
Future<void> loadMona() async {
  final bytes = File('assets/fonts/MonaSans.ttf').readAsBytesSync();
  await (FontLoader('Mona Sans')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}
