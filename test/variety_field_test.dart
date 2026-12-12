import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/catalog/catalog_schema.g.dart';
import 'package:remembrew/features/edit/variety_field.dart';

void main() {
  group('suggestVarieties', () {
    test('those that start with the text go first', () {
      expect(suggestVarieties('ca', const []), ['Castillo', 'Catimor', 'Catuai', 'Caturra']);
      expect(suggestVarieties('bourbon', const []).first, 'Bourbon');
    });
    test('ignores accents and case, and leaves out the chosen ones', () {
      expect(suggestVarieties('CATUAÍ', const []), ['Catuai']);
      expect(suggestVarieties('ca', ['caturra']), isNot(contains('Caturra')));
    });
    test('nothing for empty or unknown text', () {
      expect(suggestVarieties('  ', const []), isEmpty);
      expect(suggestVarieties('zzz', const []), isEmpty);
    });
  });

  group('VarietyField', () {
    late ValueNotifier<List<String>> chosen;
    late TextEditingController input;
    final field = find.byKey(const ValueKey('variety-input'));
    final suggestions = find.byKey(const ValueKey('variety-suggestions'));

    Future<void> pump(WidgetTester tester, [List<String> initial = const []]) async {
      chosen = ValueNotifier(initial);
      input = TextEditingController();
      addTearDown(chosen.dispose);
      addTearDown(input.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            VarietyField(chosen: chosen, input: input),
            const TextField(key: ValueKey('other')),
          ]),
        ),
      ));
    }

    testWidgets('a suggestion becomes a chip and the field keeps the focus', (tester) async {
      await pump(tester);
      await tester.tap(field);
      await tester.enterText(field, 'cas');
      await tester.pump();
      await tester.tap(find.text('Castillo'));
      await tester.pumpAndSettle();
      expect(chosen.value, ['Castillo']);
      expect(input.text, '');
      expect(suggestions, findsNothing);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });

    testWidgets('a comma makes chips, also for pasted lists', (tester) async {
      await pump(tester);
      await tester.enterText(field, 'bourbon,');
      await tester.pump();
      expect(chosen.value, ['Bourbon']);
      await tester.enterText(field, 'Caturra, BOURBON, Ombligon');
      await tester.pump();
      expect(chosen.value, ['Bourbon', 'Caturra', 'Ombligon']);
      await tester.enterText(field, ',');
      await tester.pump();
      expect(chosen.value, hasLength(3));
      expect(input.text, '');
    });

    testWidgets('Enter makes a chip and stays; on an empty field it leaves', (tester) async {
      await pump(tester);
      await tester.enterText(field, 'gesha');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(chosen.value, ['Gesha']);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    });

    testWidgets('leaving the field makes a chip', (tester) async {
      await pump(tester);
      await tester.enterText(field, 'Ombligon');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pumpAndSettle();
      expect(chosen.value, ['Ombligon']);
    });

    testWidgets('an unknown variety can be added; a known one shows no Add row', (tester) async {
      await pump(tester);
      await tester.enterText(field, 'castillo');
      await tester.pump();
      expect(find.textContaining('Add "'), findsNothing);
      await tester.enterText(field, 'Ombligon');
      await tester.pump();
      await tester.tap(find.text('Add "Ombligon"'));
      await tester.pump();
      expect(chosen.value, ['Ombligon']);
    });

    testWidgets('the suggestions stay above the keyboard', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      chosen = ValueNotifier(const []);
      input = TextEditingController();
      addTearDown(chosen.dispose);
      addTearDown(input.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [
              const SizedBox(height: 700),
              VarietyField(chosen: chosen, input: input),
              const SizedBox(height: 700),
            ]),
          ),
        ),
      ));
      await tester.tap(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'ca');
      await tester.pumpAndSettle();
      expect(tester.getRect(suggestions).bottom, lessThanOrEqualTo(844 - 300));
    });

    testWidgets('× removes only its variety', (tester) async {
      await pump(tester, ['Caturra', 'Bourbon']);
      await tester.tap(find.byTooltip('Remove Caturra'));
      await tester.pump();
      expect(chosen.value, ['Bourbon']);
    });

    testWidgets('no field once the limit is reached', (tester) async {
      await pump(tester, [for (var i = 0; i < CatalogLimits.varieties; i++) 'V$i']);
      expect(field, findsNothing);
      expect(find.text('At most ${CatalogLimits.varieties} varieties'), findsOneWidget);
    });
  });
}
