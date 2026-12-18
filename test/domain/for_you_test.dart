import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/for_you.dart';
import 'package:remembrew/domain/models.dart';

import '../catalog/fake_content.dart';

Coffee _mine(
  String name, {
  String roaster = 'Mine',
  String? country,
  ProcessMethod? process,
  List<String> notes = const [],
  bool favorite = false,
  double? rating,
  bool? again,
}) => Coffee(
  name: name,
  roaster: roaster,
  isFavorite: favorite,
  rating: rating,
  wouldBuyAgain: again,
  roasterNotes: notes,
  origins: [Origin(countryCode: country, process: process)],
);

CatalogEntry _candidate(
  String id, {
  String? country,
  String? process,
  List<String> notes = const [],
  String roaster = 'Other',
}) => CatalogEntry(
  CatalogCoffee.fromJson(
    coffeeJson(
      id,
      extra: {
        'origins': [
          {'countryCode': country, 'process': process, 'varieties': <String>[]},
        ],
        'roasterNotes': notes,
      },
    ),
  )!,
  roasterName: roaster,
);

List<String> _ids(List<CatalogEntry> list) => [for (final e in list) e.id];

void main() {
  test('country +3, process +2, shared notes +1 up to 3, same roaster +1', () {
    final library = [
      _mine(
        'A',
        roaster: 'Nomad',
        country: 'KE',
        process: ProcessMethod.washed,
        notes: ['Berry', ' citrus ', 'floral', 'honey'],
      ),
    ];
    final result = forYou(
      library: library,
      candidates: [
        _candidate('roaster', roaster: 'nomad'), // 1
        _candidate('process', process: 'washed'), // 2
        _candidate('country', country: 'KE'), // 3
        _candidate('notes', notes: ['berry', 'citrus', 'floral', 'honey']), // 3 (capped)
        _candidate('all', country: 'KE', process: 'washed', notes: ['berry'], roaster: 'Nomad'), // 3+2+1+1
        _candidate('nothing', country: 'BR'),
      ],
    );
    // 'country' and 'notes' tie on 3: the greater id first.
    expect(_ids(result), ['all', 'notes', 'country', 'process', 'roaster']);
  });

  test('a favourite counts triple, buying again and a rating of 4 or more add one', () {
    final library = [
      _mine('fav', country: 'ET', favorite: true), // 3
      _mine('plain', country: 'KE'), // 1
      _mine('good', country: 'BR', again: true, rating: 4), // 3
      _mine('both', country: 'CO', favorite: true, again: true, rating: 5), // 5
    ];
    final result = forYou(
      library: library,
      candidates: [
        _candidate('a-plain', country: 'KE'),
        _candidate('b-fav', country: 'ET'),
        _candidate('c-good', country: 'BR'),
        _candidate('d-both', country: 'CO'),
      ],
    );
    // Each candidate shares a country only (+3) with one coffee: 3, 9, 9, 15.
    expect(_ids(result), ['d-both', 'c-good', 'b-fav', 'a-plain']);
  });

  test('a coffee you would not buy again, or rated 2 or less, says nothing', () {
    final library = [
      _mine('no', country: 'KE', again: false, favorite: true),
      _mine('low', country: 'ET', rating: 2),
      _mine('ok', country: 'BR', rating: 3),
    ];
    expect(
      forYou(
        library: library,
        candidates: [
          _candidate('a', country: 'KE'),
          _candidate('b', country: 'ET'),
          _candidate('c', country: 'BR'),
          _candidate('d', country: 'BR'),
          _candidate('e', country: 'BR'),
        ],
      ).map((e) => e.id),
      ['e', 'd', 'c'],
    );
  });

  test('fewer than 3 coffees with points: nothing', () {
    final library = [_mine('A', country: 'KE')];
    expect(
      forYou(
        library: library,
        candidates: [_candidate('a', country: 'KE'), _candidate('b', country: 'KE')],
      ),
      isEmpty,
    );
    expect(forYou(library: const [], candidates: [_candidate('a', country: 'KE')]), isEmpty);
  });

  test('at most 10, by points and then by id', () {
    final library = [_mine('A', country: 'KE')];
    final result = forYou(
      library: library,
      candidates: [for (var i = 0; i < 12; i++) _candidate('c${i.toString().padLeft(2, '0')}', country: 'KE')],
    );
    expect(_ids(result), [for (var i = 11; i > 1; i--) 'c${i.toString().padLeft(2, '0')}']);
  });
}
