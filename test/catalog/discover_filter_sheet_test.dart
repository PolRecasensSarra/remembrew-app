import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/features/discover/discover_filter_sheet.dart';
import 'package:remembrew/features/lookup/lookup_screen.dart';

import 'discover_harness.dart';

final _coffees = [
  filterCoffee(
    'k1',
    'Kenya Washed',
    varieties: ['SL28'],
    altitudeMin: 1700,
    altitudeMax: 1900,
    notes: ['berry'],
    sca: 88,
  ),
  filterCoffee(
    'k2',
    'Kenya Natural',
    process: 'natural',
    varieties: ['SL28', 'Batian'],
    altitudeMin: 1500,
    altitudeMax: 1600,
  ),
  filterCoffee(
    'e1',
    'Ethiopia Honey',
    country: 'ET',
    process: 'honey',
    varieties: ['Heirloom'],
    altitudeMin: 2000,
    altitudeMax: 2100,
    sca: 85,
  ),
  filterCoffee(
    'b1',
    'Brazil Natural',
    country: 'BR',
    process: 'natural',
    varieties: ['Bourbon'],
    altitudeMin: 800,
    altitudeMax: 1000,
  ),
  filterCoffee(
    'b2',
    'Brazil Blend',
    country: 'BR',
    process: 'natural',
    varieties: ['Bourbon', 'Caturra'],
    altitudeMin: 800,
    altitudeMax: 1000,
    blend: true,
    decaf: true,
    specialty: false,
  ),
  filterCoffee(
    'co1',
    'Colombia Washed',
    country: 'CO',
    varieties: ['Caturra', 'Pacamara'],
    altitudeMin: 1800,
    altitudeMax: 1800,
  ),
  filterCoffee('u', 'Unknown Kenya', verified: false),
];

Finder _key(String key) => find.byKey(ValueKey(key));
Finder get _filtersButton => _key('discover-filters');

/// The pills that are on in Discover, by key.
List<String> _pills(WidgetTester tester) => [
  for (final e
      in find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('active-'),
          )
          .evaluate())
    (e.widget.key! as ValueKey<String>).value,
];

Future<void> _open(WidgetTester tester) async {
  await tapAndSettle(tester, _filtersButton);
  expect(find.text('Filters'), findsOneWidget);
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = _key(key);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await settle(tester);
}

bool _selected(WidgetTester tester, String key) => tester.widget<FilterPill>(_key(key)).selected;

/// True when the option has the opacity of the ones that are off.
bool _off(String key) => find
    .descendant(
      of: _key(key),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.38),
    )
    .evaluate()
    .isNotEmpty;

String _button(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byType(FilledButton).last, matching: find.byType(Text)))
    .data!;

bool _buttonOn(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed != null;

double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dy;

void main() {
  testWidgets('eight sections in order, all open: 8 processes, 9 flavours, 7 methods, no Omni', (
    tester,
  ) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    final titles = [
      'Origin',
      'Process',
      'Flavour',
      'Brew method',
      'Type',
      'Variety',
      'Altitude',
      'SCA score',
    ];
    final tops = [for (final t in titles) _top(tester, t)];
    expect(tops, orderedEquals([...tops]..sort()));
    for (final p in ProcessMethod.values) {
      expect(_key('process-${p.name}'), findsOneWidget, reason: p.name);
    }
    expect(ProcessMethod.values, hasLength(8));
    for (final c in FlavorCategory.values) {
      expect(_key('flavour-${c.name}'), findsOneWidget, reason: c.name);
    }
    expect(FlavorCategory.values, hasLength(9));
    for (final t in [
      BrewTarget.espresso,
      BrewTarget.filter,
      BrewTarget.milk,
      BrewTarget.moka,
      BrewTarget.frenchPress,
      BrewTarget.aeroPress,
      BrewTarget.coldBrew,
    ]) {
      expect(_key('filter-method-${t.name}'), findsOneWidget, reason: t.name);
    }
    expect(find.text('Omni'), findsNothing);
    // Nothing is folded: the last section is built and so are all of its pills.
    for (final label in ['80+', '83+', '85+', '88+']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Show all'), findsOneWidget);
  });

  testWidgets('what gives no coffee is off and does not react; what is marked is never off', (
    tester,
  ) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    await _tap(tester, 'filter-origin-KE');
    expect(_button(tester), 'Show 2 coffees');
    // Kenya has no honey.
    expect(_off('process-honey'), isTrue);
    expect(_off('process-washed'), isFalse);
    await _tap(tester, 'process-honey');
    expect(_selected(tester, 'process-honey'), isFalse);
    expect(_button(tester), 'Show 2 coffees');

    // Kenya and Ethiopia, and honey: Kenya is marked and has no honey, and stays on.
    await _tap(tester, 'filter-origin-ET');
    await _tap(tester, 'process-honey');
    expect(_selected(tester, 'process-honey'), isTrue);
    expect(_button(tester), 'Show 1 coffee');
    expect(_off('filter-origin-KE'), isFalse);
    // A marked pill is never off, even when with the rest it gives nothing.
    await _tap(tester, 'process-natural');
    expect(_off('process-natural'), isFalse);
    expect(_off('process-honey'), isFalse);
  });

  testWidgets('with Natural marked Washed can be marked, and the button adds both', (tester) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    await _tap(tester, 'filter-origin-KE');
    await _tap(tester, 'process-natural');
    expect(_button(tester), 'Show 1 coffee');
    expect(_off('process-washed'), isFalse);
    await _tap(tester, 'process-washed');
    expect(_selected(tester, 'process-washed'), isTrue);
    expect(_selected(tester, 'process-natural'), isTrue);
    expect(_button(tester), 'Show 2 coffees');
  });

  testWidgets('the button: Show all, Show N, Show 1, and the number is what Discover shows', (
    tester,
  ) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    expect(_button(tester), 'Show all');
    expect(_buttonOn(tester), isTrue);
    await _tap(tester, 'filter-origin-BR');
    expect(_button(tester), 'Show 2 coffees');
    await _tap(tester, 'type-blend');
    expect(_button(tester), 'Show 1 coffee');
    await _tap(tester, 'type-blend');
    final shown = _button(tester);
    await _tapText(tester, shown);
    expect(find.text('2 coffees'), findsOneWidget);
    expect(find.byKey(const ValueKey('result-b1')), findsOneWidget);
    expect(find.byKey(const ValueKey('result-b2')), findsOneWidget);
  });

  testWidgets('Show all with nothing on goes back to the rows', (tester) async {
    await pumpDiscover(tester, _coffees);
    await tapAndSettle(tester, _filtersButton);
    await _tapText(tester, 'Show all');
    expect(find.text('Filters'), findsNothing);
    expect(find.text('NEW'), findsOneWidget);
  });

  testWidgets('no coffees: the button says so and does not work', (tester) async {
    await pumpDiscover(tester, _coffees);
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump(LookupScreen.typingPause + const Duration(milliseconds: 100));
    await settle(tester);
    await _open(tester);
    expect(_button(tester), 'No coffees');
    expect(_buttonOn(tester), isFalse);
  });

  testWidgets('Reset empties the draft without closing; closing without applying changes nothing', (
    tester,
  ) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    await _tap(tester, 'filter-origin-KE');
    await _tap(tester, 'process-natural');
    await _tapText(tester, 'Show 1 coffee');
    expect(_pills(tester), ['active-origin-KE', 'active-process-natural']);

    await _open(tester);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(find.text('Filters'), findsOneWidget);
    expect(_button(tester), 'Show all');
    expect(_selected(tester, 'process-natural'), isFalse);
    // Back closes it: the rest stays as it was.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Filters'), findsNothing);
    expect(_pills(tester), ['active-origin-KE', 'active-process-natural']);

    // Reset and apply: all gone, the rows are back.
    await _open(tester);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    await _tapText(tester, 'Show all');
    expect(_pills(tester), isEmpty);
    expect(find.text('NEW'), findsOneWidget);
  });

  testWidgets(
    'Type: one or the other; touching the marked one takes it away; Specialty is never "no"',
    (tester) async {
      await pumpDiscover(tester, _coffees);
      await _open(tester);
      await _tap(tester, 'type-single');
      expect(_selected(tester, 'type-single'), isTrue);
      await _tap(tester, 'type-blend');
      expect(_selected(tester, 'type-single'), isFalse);
      expect(_selected(tester, 'type-blend'), isTrue);
      await _tap(tester, 'type-blend');
      expect(_selected(tester, 'type-blend'), isFalse);

      await _tap(tester, 'type-decaf');
      expect(_selected(tester, 'type-decaf'), isTrue);
      await _tap(tester, 'type-no-decaf');
      expect(_selected(tester, 'type-decaf'), isFalse);
      expect(_selected(tester, 'type-no-decaf'), isTrue);
      await _tap(tester, 'type-no-decaf');
      expect(_selected(tester, 'type-no-decaf'), isFalse);

      await _tap(tester, 'type-specialty');
      expect(_selected(tester, 'type-specialty'), isTrue);
      await _tap(tester, 'type-specialty');
      expect(_selected(tester, 'type-specialty'), isFalse);
      expect(_button(tester), 'Show all');

      // Specialty marked: only "specialty = true"; the pill says Specialty.
      await _tap(tester, 'type-specialty');
      await _tap(tester, 'type-no-decaf');
      await _tapText(tester, _button(tester));
      expect(_pills(tester), ['active-specialty-specialty', 'active-decaf-no-decaf']);
    },
  );

  testWidgets('SCA: only one, touching it again takes it away', (tester) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    await _tap(tester, 'sca-85');
    expect(_selected(tester, 'sca-85'), isTrue);
    expect(_button(tester), 'Show 2 coffees');
    await _tap(tester, 'sca-88');
    expect(_selected(tester, 'sca-85'), isFalse);
    expect(_selected(tester, 'sca-88'), isTrue);
    expect(_button(tester), 'Show 1 coffee');
    await _tap(tester, 'sca-88');
    expect(_selected(tester, 'sca-88'), isFalse);
    expect(_button(tester), 'Show all');
    await _tap(tester, 'sca-83');
    await _tapText(tester, _button(tester));
    expect(_pills(tester), ['active-sca-sca']);
    expect(find.text('SCA 83+'), findsOneWidget);
  });

  group('Altitude', () {
    Future<void> move(WidgetTester tester, double start, double end) async {
      final slider = tester.widget<RangeSlider>(find.byType(RangeSlider));
      slider.onChanged!(RangeValues(start, end));
      await tester.pump();
    }

    String right(WidgetTester tester) => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .firstWhere(
          (t) =>
              t == 'Any' ||
              (t != null &&
                  t.contains('m') &&
                  (t.contains('–') || t.startsWith('From') || t.startsWith('Up to'))),
        )!;

    testWidgets(
      'the two stops, the ends are "no limit", they cannot meet, and the text on the right',
      (tester) async {
        await pumpDiscover(tester, _coffees);
        await _open(tester);
        await tester.ensureVisible(find.byType(RangeSlider));
        expect(right(tester), 'Any');
        await move(tester, 200, 1000);
        expect(right(tester), '200 – 1,000 m');
        // They cannot meet: the change is ignored.
        await move(tester, 1000, 1000);
        await move(tester, 950, 1000);
        expect(right(tester), '200 – 1,000 m');
        await move(tester, 0, 1000);
        expect(right(tester), 'Up to 1,000 m');
        await move(tester, 200, 2500);
        expect(right(tester), 'From 200 m');
        await move(tester, 0, 2500);
        expect(right(tester), 'Any');

        await move(tester, 200, 1000);
        await _tapText(tester, _button(tester));
        expect(_pills(tester), ['active-altitude-altitude']);
        expect(find.text('200 – 1,000 m'), findsOneWidget);
      },
    );

    testWidgets('the bars count the coffees of every 100 m and the chosen part is in colour', (
      tester,
    ) async {
      await pumpDiscover(tester, _coffees);
      await _open(tester);
      await tester.ensureVisible(find.byType(RangeSlider));
      double height(int k) => tester.getSize(_key('altitude-bar-$k')).height;
      // 800 to 1000 m: two coffees, the most; 1700 to 1900: one of them.
      expect(height(9), 49);
      expect(height(17), 24.5);
      expect(height(0), 0);
      Color color(int k) =>
          ((tester.widget<Container>(_key('altitude-bar-$k'))).decoration! as BoxDecoration).color!;
      final scheme = Theme.of(tester.element(find.byType(RangeSlider))).colorScheme;
      expect(color(17), scheme.primary);
      await move(tester, 800, 1000);
      expect(color(8), scheme.primary);
      expect(color(9), scheme.primary);
      expect(color(17), scheme.outlineVariant);
      expect(color(10), scheme.outlineVariant);
    });

    testWidgets('with the other filters the bars follow; with no altitude at all it is off', (tester) async {
      await pumpDiscover(tester, [
        filterCoffee('a', 'With altitude', altitudeMin: 1800, altitudeMax: 1800),
        filterCoffee('b', 'Without', country: 'ET', process: null),
      ]);
      await _open(tester);
      await tester.ensureVisible(find.byType(RangeSlider));
      double height(int k) => tester.getSize(_key('altitude-bar-$k')).height;
      expect(height(18), 49);
      Finder faded() => find.ancestor(
        of: find.byType(RangeSlider),
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.38),
      );
      expect(faded(), findsNothing);
      await _tap(tester, 'filter-origin-ET');
      expect(height(18), 0);
      expect(faded(), findsOneWidget);
      await tester.ensureVisible(find.byType(RangeSlider));
      expect(tester.widget<IgnorePointer>(find.ancestor(of: find.byType(RangeSlider), matching: find.byType(IgnorePointer)).first).ignoring, isTrue);
      await _tap(tester, 'filter-origin-ET');
      expect(faded(), findsNothing);
    });
  });

  group('See all', () {
    testWidgets('Origin: continents in order, by number inside, search, two marked, Done', (
      tester,
    ) async {
      await pumpDiscover(tester, _coffees);
      await _open(tester);
      await tester.ensureVisible(_key('open-see-all-origin'));
      await tester.pump();
      await tester.tap(_key('open-see-all-origin'));
      await settle(tester);
      expect(find.text('Origin'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);
      final order = ['South America', 'Brazil', 'Colombia', 'Africa', 'Kenya', 'Ethiopia'];
      final tops = [for (final t in order) _top(tester, t)];
      expect(tops, orderedEquals([...tops]..sort()));
      // Brazil two, Colombia one; Kenya two, Ethiopia one.
      Text number(String code) => tester.widget<Text>(
        find.descendant(of: _key('see-all-$code'), matching: find.byType(Text)).last,
      );
      expect(
        [
          for (final c in ['BR', 'CO', 'KE', 'ET']) number(c).data,
        ],
        ['2', '1', '2', '1'],
      );

      await tester.enterText(find.byType(TextField).last, 'kén');
      await tester.pump();
      expect(find.text('Kenya'), findsOneWidget);
      expect(find.text('Brazil'), findsNothing);
      expect(find.text('South America'), findsNothing);
      await tester.enterText(find.byType(TextField).last, '');
      await tester.pump();

      await tester.tap(_key('see-all-BR'));
      await tester.pump();
      await tester.tap(_key('see-all-KE'));
      await tester.pump();
      expect(_button(tester), 'Done');
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('Filters'), findsOneWidget);
      expect(_button(tester), 'Show 4 coffees');
      await _tapText(tester, 'Show 4 coffees');
      expect(_pills(tester), ['active-origin-BR', 'active-origin-KE']);
    });

    testWidgets(
      'Origin: the number follows the other filters, 0 is off unless marked, back does not close',
      (tester) async {
        await pumpDiscover(tester, _coffees);
        await _open(tester);
        await _tap(tester, 'process-natural');
        await tester.ensureVisible(_key('open-see-all-origin'));
      await tester.pump();
      await tester.tap(_key('open-see-all-origin'));
        await settle(tester);
        Text number(String code) => tester.widget<Text>(
          find.descendant(of: _key('see-all-$code'), matching: find.byType(Text)).last,
        );
        expect(
          [
            for (final c in ['BR', 'CO', 'KE', 'ET']) number(c).data,
          ],
          ['2', '0', '1', '0'],
        );
        for (final code in ['CO', 'ET']) {
          expect(
            find.ancestor(
              of: _key('see-all-$code'),
              matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.38),
            ),
            findsOneWidget,
          );
        }
        // Off does not react.
        await tester.tap(_key('see-all-CO'), warnIfMissed: false);
        await tester.pump();
        expect(_button(tester), 'Done');

        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(find.text('Filters'), findsOneWidget);
        expect(find.text('Show 3 coffees'), findsOneWidget);
      },
    );

    testWidgets(
      'Variety: by number then name, without groups; one outside the five is a marked pill',
      (tester) async {
        await pumpDiscover(tester, _coffees);
        await _open(tester);
        expect(_key('variety-Pacamara'), findsNothing);
        await tester.ensureVisible(_key('open-see-all-variety'));
        await tester.pump();
        await tester.tap(_key('open-see-all-variety'));
        await settle(tester);
        expect(find.text('Variety'), findsOneWidget);
        final order = ['Bourbon', 'Caturra', 'SL28', 'Batian', 'Heirloom', 'Pacamara'];
        final tops = [for (final t in order) _top(tester, t)];
        expect(tops, orderedEquals([...tops]..sort()));
        expect(find.text('South America'), findsNothing);
        await tester.tap(_key('see-all-Pacamara'));
        await tester.pump();
        await tester.tap(find.text('Done'));
        await settle(tester);
        expect(_key('variety-Pacamara'), findsOneWidget);
        expect(_selected(tester, 'variety-Pacamara'), isTrue);
        expect(_button(tester), 'Show 1 coffee');
      },
    );
  });

  testWidgets('touching options changes no position', (tester) async {
    await pumpDiscover(tester, _coffees);
    await _open(tester);
    final keys = [
      'filter-origin-KE',
      'filter-origin-ET',
      'process-washed',
      'process-natural',
      'process-honey',
      'flavour-fruity',
      'filter-method-espresso',
      'type-single',
      'type-blend',
      'type-decaf',
      'variety-SL28',
      'variety-Bourbon',
      'sca-80',
      'sca-88',
    ];
    // Relative to the first title, because the sheet scrolls to reach what is touched.
    Map<String, Offset> where() => {
      for (final k in keys) k: tester.getTopLeft(_key(k)) - tester.getTopLeft(find.text('Origin').first),
    };
    final before = where();
    for (final k in [
      'filter-origin-KE',
      'process-natural',
      'type-single',
      'variety-SL28',
      'sca-80',
      'process-honey',
    ]) {
      await _tap(tester, k);
    }
    expect(where(), before);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(where(), before);
  });
}
