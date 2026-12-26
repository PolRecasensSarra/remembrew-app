import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/domain/enums.dart';
import 'package:brewari/domain/equipment.dart';
import 'package:brewari/features/edit/tile_pickers.dart';

void main() {
  test('every brew target uses an icon of the own font', () {
    for (final t in BrewTarget.values) {
      expect(brewTargetIcon(t).fontFamily, 'BrewariIcons', reason: t.name);
    }
    expect(BrewTarget.values, hasLength(8));
  });

  test('every equipment type but "other" uses an icon of the own font', () {
    for (final t in EquipmentType.values) {
      if (t == EquipmentType.other) {
        expect(t.icon.fontFamily, isNot('BrewariIcons'));
      } else {
        expect(t.icon.fontFamily, 'BrewariIcons', reason: t.name);
      }
    }
  });
}
