import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/edit/origin_fields.dart';

void main() {
  OriginControllers controllers() {
    final f = OriginControllers();
    addTearDown(f.dispose);
    return f;
  }

  group('OriginControllers', () {
    test('load an origin and write it back unchanged', () {
      final o = Origin(
        countryCode: 'CO',
        region: 'Huila',
        producer: 'El Paraíso',
        altitudeMin: 1700,
        altitudeMax: 1900,
        varieties: ['Caturra', 'Bourbon'],
        harvest: '2024/25',
        process: ProcessMethod.washed,
        percent: 60,
      );
      final f = OriginControllers.fromOrigin(o);
      addTearDown(f.dispose);
      final back = Origin(countryCode: 'CO');
      f.writeTo(back);
      expect(back.toRow(1, 0), o.toRow(1, 0));
    });

    test('empty or blank fields are saved as nothing', () {
      final f = controllers()
        ..region.text = '  '
        ..producer.text = '';
      final o = Origin(countryCode: 'CO', region: 'Old', producer: 'Old');
      f.writeTo(o);
      expect([o.region, o.producer, o.altitudeMin, o.harvest, o.process, o.percent],
          everyElement(isNull));
      expect(o.varieties, isEmpty);
    });

    test('text is trimmed', () {
      final f = controllers()..producer.text = '  Veloso ';
      final o = Origin(countryCode: 'BR');
      f.writeTo(o);
      expect(o.producer, 'Veloso');
    });

    test('a single altitude fills both ends of the range', () {
      final from = controllers()..altMin.text = '1800';
      final to = controllers()..altMax.text = '2000';
      final a = Origin(countryCode: 'CO'), b = Origin(countryCode: 'CO');
      from.writeTo(a);
      to.writeTo(b);
      expect([a.altitudeMin, a.altitudeMax], [1800, 1800]);
      expect([b.altitudeMin, b.altitudeMax], [2000, 2000]);
    });

    test('the share is kept only between 1 and 100', () {
      final f = controllers();
      for (final (text, value) in [
        ('', null),
        ('0', null),
        ('1', 1),
        ('60', 60),
        ('100', 100),
        ('101', null),
        ('abc', null),
      ]) {
        f.percent.text = text;
        expect(f.percentValue, value, reason: text);
      }
    });

    test('varieties: the chips plus the text still being typed are saved', () {
      final f = controllers()
        ..varieties.value = ['Typica']
        ..varietyInput.text = 'bourbon / Caturra y typica';
      final o = Origin();
      f.writeTo(o);
      expect(o.varieties, ['Typica', 'Bourbon', 'Caturra']);
      final back = OriginControllers.fromOrigin(o);
      addTearDown(back.dispose);
      expect(back.varieties.value, ['Typica', 'Bourbon', 'Caturra']);
      expect(back.varietyInput.text, '');
      final before = back.snapshot.join('|');
      back.varieties.value = ['Typica'];
      expect(back.snapshot.join('|'), isNot(before));
      expect((controllers()..varieties.value = ['Typica']).hasContent, isTrue);
    });

    test('hasContent: anything but the share counts', () {
      final f = controllers();
      expect(f.hasContent, isFalse);
      f.percent.text = '50';
      expect(f.hasContent, isFalse);
      f.producer.text = 'Coop';
      expect(f.hasContent, isTrue);
      final g = controllers()..process.value = ProcessMethod.honey;
      expect(g.hasContent, isTrue);
    });

    test('details without a country are written to a component without one', () {
      final f = controllers()
        ..producer.text = 'Coop'
        ..altMin.text = '1500'
        ..harvest.text = '2025'
        ..process.value = ProcessMethod.natural;
      final o = Origin();
      f.writeTo(o);
      expect(o.countryCode, isNull);
      expect([o.producer, o.altitudeMin, o.altitudeMax, o.harvest, o.process],
          ['Coop', 1500, 1500, '2025', ProcessMethod.natural]);
    });

    test('the snapshot changes with any field, process included', () {
      final f = controllers();
      final before = f.snapshot;
      f.process.value = ProcessMethod.honey;
      expect(f.snapshot, isNot(before));
      final withProcess = f.snapshot;
      f.harvest.text = '2025';
      expect(f.snapshot, isNot(withProcess));
    });
  });

  test('countryLabel shows the flag and the name', () {
    expect(countryLabel('CO'), contains('Colombia'));
    expect(countryLabel('CO'), startsWith('🇨🇴'));
    expect(countryLabel(null), 'Unknown country');
  });
}
