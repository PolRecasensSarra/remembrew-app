// Fails (exit 1) when line coverage in coverage/lcov.info drops below the
// minimum of any folder in [rules], or below [overallMin] for all of lib/.
// Usage: dart run ci/check_coverage.dart [path/to/lcov.info]
import 'dart:io';

/// A coverage floor for every file under [folder].
///
/// [min] is what CI enforces today. [target] is the goal: while a folder is
/// below it, [min] is its measured coverage rounded down, so it can only go
/// up. Raise [min] when coverage grows; never lower it to get a PR through.
class FolderRule {
  const FolderRule(this.folder, {required this.min, required this.target});

  final String folder;
  final double min;
  final double target;
}

const rules = [
  FolderRule('lib/domain', min: 90, target: 90),
  FolderRule('lib/data', min: 90, target: 90),
  FolderRule('lib/features', min: 70, target: 80),
];

/// Everything in lib/, including folders without a rule of their own.
const overallMin = 78.0;

/// Native-only code that unit tests cannot reach.
const excluded = [
  'lib/features/scanner/scanner_screen.dart',
  'lib/features/scanner/bag_camera.dart',
  'lib/core/firebase_bootstrap.dart',
  'lib/data/sync/background_sync.dart',
  'lib/data/sync/background_sync_task.dart',
  'lib/data/auth/firebase_auth_service.dart',
  'lib/data/widgets/widget_updater.dart',
  'lib/main.dart',
];

class Coverage {
  Coverage([this.found = 0, this.hit = 0]);

  int found;
  int hit;

  double get percent => found == 0 ? 0 : hit * 100 / found;
}

/// The measured coverage of one folder (or of all of lib/) against its floor.
class Result {
  const Result(this.name, this.coverage, this.min, this.target);

  final String name;
  final Coverage coverage;
  final double min;
  final double? target;

  /// A folder with no measured lines has nothing to cover, so it passes.
  bool get passed => coverage.found == 0 || coverage.percent >= min;

  /// The floor this folder could be raised to now, if higher than [min].
  double? get raiseTo {
    final floor = coverage.percent.floorToDouble();
    final cap = target ?? floor;
    final next = floor < cap ? floor : cap;
    return coverage.found > 0 && next > min ? next : null;
  }

  String describe() {
    final c = coverage;
    final goal = target == null ? '' : ', target ${target!.toStringAsFixed(0)}%';
    final status = passed ? 'ok' : 'BELOW MINIMUM';
    final hint = raiseTo == null ? '' : ' (raise the minimum to ${raiseTo!.toStringAsFixed(0)}%)';
    return '$name: ${c.percent.toStringAsFixed(1)}% (${c.hit}/${c.found} lines), '
        'minimum ${min.toStringAsFixed(0)}%$goal: $status$hint';
  }
}

/// Line coverage per source file in an lcov report, with `\` turned into `/`.
Map<String, Coverage> parseLcov(String lcov) {
  final files = <String, Coverage>{};
  Coverage? current;
  for (final line in lcov.split('\n').map((l) => l.trim())) {
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll(r'\', '/');
      current = files.putIfAbsent(path, Coverage.new);
    } else if (current != null && line.startsWith('LF:')) {
      current.found += int.parse(line.substring(3));
    } else if (current != null && line.startsWith('LH:')) {
      current.hit += int.parse(line.substring(3));
    } else if (line == 'end_of_record') {
      current = null;
    }
  }
  return files;
}

/// Whether [path] (relative or absolute) is inside the package folder [folder].
bool isUnder(String path, String folder) =>
    path.startsWith('$folder/') || path.contains('/$folder/');

bool isExcluded(String path, List<String> excluded) =>
    excluded.any((e) => path == e || path.endsWith('/$e'));

/// One result per rule, then one for all of lib/.
List<Result> evaluate(
  String lcov, {
  List<FolderRule> rules = rules,
  double overallMin = overallMin,
  List<String> excluded = excluded,
}) {
  final files = parseLcov(lcov).entries.where((e) => !isExcluded(e.key, excluded));
  Coverage sum(bool Function(String) include) {
    final total = Coverage();
    for (final e in files.where((e) => include(e.key))) {
      total.found += e.value.found;
      total.hit += e.value.hit;
    }
    return total;
  }

  return [
    for (final r in rules) Result(r.folder, sum((p) => isUnder(p, r.folder)), r.min, r.target),
    Result('lib (all)', sum((p) => isUnder(p, 'lib')), overallMin, null),
  ];
}

void main(List<String> args) {
  final file = File(args.isEmpty ? 'coverage/lcov.info' : args.first);
  if (!file.existsSync()) {
    stderr.writeln('${file.path} not found: run `flutter test --coverage` first.');
    exit(1);
  }

  final results = evaluate(file.readAsStringSync());
  for (final r in results) {
    stdout.writeln(r.describe());
  }
  if (results.any((r) => !r.passed)) {
    stderr.writeln('Coverage is below the minimum.');
    exit(1);
  }
}
