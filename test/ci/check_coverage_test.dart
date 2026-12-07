import 'package:flutter_test/flutter_test.dart';

import '../../ci/check_coverage.dart' as cov;

String record(String path, int found, int hit) => 'SF:$path\nDA:1,1\nLF:$found\nLH:$hit\nend_of_record\n';

const testRules = [
  cov.FolderRule('lib/domain', min: 90, target: 90),
  cov.FolderRule('lib/features', min: 60, target: 80),
];

List<cov.Result> run(String lcov, {double overallMin = 50, List<String> excluded = const []}) =>
    cov.evaluate(lcov, rules: testRules, overallMin: overallMin, excluded: excluded);

void main() {
  group('parseLcov', () {
    test('reads lines found and hit per file, with Windows paths turned into /', () {
      final files = cov.parseLcov('${record(r'lib\domain\a.dart', 10, 7)}${record('lib/data/b.dart', 4, 4)}');
      expect(files.keys, ['lib/domain/a.dart', 'lib/data/b.dart']);
      expect(files['lib/domain/a.dart']!.found, 10);
      expect(files['lib/domain/a.dart']!.hit, 7);
      expect(files['lib/data/b.dart']!.percent, 100);
    });

    test('adds up a file that appears twice and accepts CRLF line endings', () {
      final lcov = (record('lib/a.dart', 4, 1) + record('lib/a.dart', 6, 4)).replaceAll('\n', '\r\n');
      final a = cov.parseLcov(lcov)['lib/a.dart']!;
      expect(a.found, 10);
      expect(a.hit, 5);
    });

    test('a file with no lines counts as 0 % instead of dividing by zero', () {
      expect(cov.Coverage().percent, 0);
    });
  });

  group('isUnder', () {
    test('matches relative and absolute paths inside the folder', () {
      expect(cov.isUnder('lib/data/x.dart', 'lib/data'), isTrue);
      expect(cov.isUnder('/home/ci/app/lib/data/db/x.dart', 'lib/data'), isTrue);
    });

    test('does not match a folder that only shares the prefix', () {
      expect(cov.isUnder('lib/database/x.dart', 'lib/data'), isFalse);
      expect(cov.isUnder('test/data/x.dart', 'lib/data'), isFalse);
    });
  });

  group('evaluate', () {
    test('sums each folder and all of lib, skipping excluded files', () {
      final lcov = record('lib/domain/a.dart', 10, 10) +
          record('lib/features/b.dart', 10, 7) +
          record('lib/features/scanner/scanner_screen.dart', 50, 0) +
          record('lib/core/c.dart', 10, 5);
      final results = run(lcov, excluded: ['lib/features/scanner/scanner_screen.dart']);

      expect(results.map((r) => r.name), ['lib/domain', 'lib/features', 'lib (all)']);
      expect(results[0].coverage.percent, 100);
      expect(results[1].coverage.found, 10);
      expect(results[1].coverage.hit, 7);
      expect(results[2].coverage.found, 30);
      expect(results[2].coverage.hit, 22);
      expect(results.every((r) => r.passed), isTrue);
    });

    test('fails the folder that drops below its minimum, even if the total is fine', () {
      final lcov = record('lib/domain/a.dart', 100, 89) + record('lib/core/c.dart', 900, 900);
      final results = run(lcov);
      expect(results[0].passed, isFalse);
      expect(results[0].describe(), contains('BELOW MINIMUM'));
      expect(results[2].passed, isTrue);
    });

    test('fails the total when it drops below the overall minimum', () {
      final results = run(record('lib/core/c.dart', 10, 4), overallMin: 50);
      expect(results.last.passed, isFalse);
    });

    test('exactly at the minimum passes', () {
      final results = run(record('lib/features/b.dart', 100, 60));
      expect(results[1].passed, isTrue);
    });

    test('a folder with no measured lines passes', () {
      final results = run(record('lib/domain/a.dart', 10, 10));
      expect(results[1].coverage.found, 0);
      expect(results[1].passed, isTrue);
      expect(results[1].raiseTo, isNull);
    });
  });

  group('raiseTo', () {
    test('suggests the rounded-down coverage while below the target', () {
      final r = run(record('lib/features/b.dart', 1000, 734))[1];
      expect(r.raiseTo, 73);
      expect(r.describe(), contains('raise the minimum to 73%'));
    });

    test('never suggests more than the target', () {
      expect(run(record('lib/features/b.dart', 10, 10))[1].raiseTo, 80);
    });

    test('suggests nothing when the minimum is already as high as it can go', () {
      final r = run(record('lib/domain/a.dart', 10, 10))[0];
      expect(r.raiseTo, isNull);
      expect(r.describe(), isNot(contains('raise')));
    });
  });

  test('the real rules never set a minimum above their target', () {
    for (final r in cov.rules) {
      expect(r.min, lessThanOrEqualTo(r.target), reason: r.folder);
    }
    expect(cov.rules.map((r) => r.folder), containsAll(['lib/domain', 'lib/data', 'lib/features']));
  });
}
