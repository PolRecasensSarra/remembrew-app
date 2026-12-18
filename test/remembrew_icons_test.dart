import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/features/edit/tile_pickers.dart';

void main() {
  test('every brew target uses an icon of the own font', () {
    for (final t in BrewTarget.values) {
      expect(brewTargetIcon(t).fontFamily, 'RemembrewIcons', reason: t.name);
    }
    expect(BrewTarget.values, hasLength(8));
  });

  test('every equipment type but "other" uses an icon of the own font', () {
    for (final t in EquipmentType.values) {
      if (t == EquipmentType.other) {
        expect(t.icon.fontFamily, isNot('RemembrewIcons'));
      } else {
        expect(t.icon.fontFamily, 'RemembrewIcons', reason: t.name);
      }
    }
  });
}
