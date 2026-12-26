import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/domain/equipment.dart';
import 'package:brewari/features/common/param_values_editor.dart';

void main() {
  late Map<String, Object?> values;
  late List<bool> validity;

  Future<void> pump(WidgetTester tester, List<EquipmentParam> params,
      [Map<String, Object?>? initial]) async {
    values = initial ?? {};
    validity = [];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ParamValuesEditor(
            params: params,
            values: values,
            onChanged: validity.add,
          ),
        ),
      ),
    ));
  }

  final dose = EquipmentParam(key: 'dose', label: 'Dose', kind: ParamKind.number, unit: 'g');

  testWidgets('numbers accept a decimal comma', (tester) async {
    await pump(tester, [dose]);
    await tester.enterText(find.byType(TextField), '15,5');
    expect(values['dose'], 15.5);
    expect(validity.last, isTrue);
  });

  testWidgets('text that is not a number is flagged and not stored', (tester) async {
    await pump(tester, [dose], {'dose': 18});
    expect(find.text('18'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pump();
    expect(values.containsKey('dose'), isFalse);
    expect(validity.last, isFalse);
    expect(find.text('Not a number'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(values.containsKey('dose'), isFalse);
    expect(validity.last, isTrue);
    expect(find.text('Not a number'), findsNothing);
  });

  testWidgets('text settings are trimmed', (tester) async {
    await pump(tester, [EquipmentParam(key: 'pour', label: 'Pours', kind: ParamKind.text)]);
    await tester.enterText(find.byType(TextField), '  3 pours  ');
    expect(values['pour'], '3 pours');
  });

  testWidgets('levels: tap a segment, Clear removes it', (tester) async {
    await pump(tester, [EquipmentParam(key: 't', label: 'Temperature', kind: ParamKind.level, max: 3)]);
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(values['t'], 2);
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(values.containsKey('t'), isFalse);
  });

  testWidgets('grind: +/- move by its step and stay in range', (tester) async {
    final grind = EquipmentParam(
        key: 'grind', label: 'Grind', kind: ParamKind.grind, min: 1, max: 3, step: 0.5);
    await pump(tester, [grind], {'grind': 2.5});
    await tester.tap(find.byTooltip('Raise grind'));
    await tester.pump();
    expect(values['grind'], 3);
    expect(values['grind'], isA<int>());
    await tester.tap(find.byTooltip('Raise grind'));
    await tester.pump();
    expect(values['grind'], 3);
    await tester.tap(find.byTooltip('Lower grind'));
    await tester.pump();
    expect(values['grind'], 2.5);
  });

  testWidgets('choices pick one of the options', (tester) async {
    await pump(tester, [
      EquipmentParam(key: 'milk', label: 'Milk', kind: ParamKind.choice, options: ['Whole', 'Oat']),
    ]);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oat').last);
    await tester.pumpAndSettle();
    expect(values['milk'], 'Oat');
  });
}
