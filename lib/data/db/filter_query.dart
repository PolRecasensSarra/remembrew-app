import 'dart:convert';

import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';

/// SQL WHERE clause plus positional arguments.
class SqlClause {
  SqlClause(this.where, this.args);
  final String where;
  final List<Object?> args;
}

String _placeholders(int n) => List.filled(n, '?').join(', ');

/// True when purchase [p] (a table alias) is still at home: not finished, and
/// not bought before a finished bag of the same coffee (bags are used in the
/// order they were bought). The same rule as `bagsAtHome` in the domain.
String atHomeBag(String p) => '($p.finished_date IS NULL AND NOT EXISTS ('
    'SELECT 1 FROM purchases q WHERE q.coffee_id = $p.coffee_id '
    'AND q.finished_date IS NOT NULL '
    'AND (q.date > $p.date OR (q.date = $p.date AND q.id > $p.id))))';

/// Translates a [CoffeeFilter] into SQL over the `coffees c` table.
SqlClause buildFilterClause(CoffeeFilter f) {
  final conds = <String>[];
  final args = <Object?>[];

  void inSet(String column, Iterable<String> values) {
    if (values.isEmpty) return;
    conds.add('$column IN (${_placeholders(values.length)})');
    args.addAll(values);
  }

  final q = f.query.trim().toLowerCase();
  if (q.isNotEmpty) {
    final like = '%$q%';
    final codes = countryCodesMatching(q);
    final textCols = [
      'c.name',
      'c.roaster',
      'c.edition',
      'c.importer',
      'c.roaster_notes',
      'c.flavor_tags',
      'c.aroma_tags',
      'c.flavor_notes',
      'c.aroma_notes',
      'c.personal_notes',
    ];
    const originTextCols = ['region', 'producer', 'washing_station', 'varieties'];
    final parts = <String>[
      for (final col in textCols) "LOWER(IFNULL($col, '')) LIKE ?",
      'EXISTS (SELECT 1 FROM coffee_packages k WHERE k.coffee_id = c.id AND k.barcode = ?)',
      'EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = c.id AND ('
          '${[for (final col in originTextCols) "LOWER(IFNULL(o.$col, '')) LIKE ?"].join(' OR ')}'
          '${codes.isEmpty ? '' : ' OR o.country_code IN (${_placeholders(codes.length)})'}))',
    ];
    args
      ..addAll(List.filled(textCols.length, like))
      ..add(f.query.trim())
      ..addAll(List.filled(originTextCols.length, like))
      ..addAll(codes);
    conds.add('(${parts.join(' OR ')})');
  }

  if (f.countries.isNotEmpty) {
    conds.add('EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = c.id '
        'AND o.country_code IN (${_placeholders(f.countries.length)}))');
    args.addAll(f.countries);
  }
  if (f.specialty != null) {
    conds.add('c.is_specialty = ?');
    args.add(f.specialty! ? 1 : 0);
  }
  inSet('c.roast_level', f.roastLevels.map((e) => e.name));
  if (f.processes.isNotEmpty) {
    // Any component with that process.
    final names = f.processes.map((e) => e.name).toList();
    conds.add('EXISTS (SELECT 1 FROM coffee_origins o '
        'WHERE o.coffee_id = c.id AND o.process IN (${_placeholders(names.length)}))');
    args.addAll(names);
  }
  if (f.varieties.isNotEmpty) {
    // Any component with that variety. The column is a JSON list.
    conds.add('EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = c.id AND '
        '(${f.varieties.map((_) => "instr(LOWER(IFNULL(o.varieties, '')), ?) > 0").join(' OR ')}))');
    args.addAll(f.varieties.map((v) => jsonEncode(v).toLowerCase()));
  }
  if (f.forms.isNotEmpty) {
    conds.add('EXISTS (SELECT 1 FROM coffee_packages k WHERE k.coffee_id = c.id '
        'AND k.form IN (${_placeholders(f.forms.length)}))');
    args.addAll(f.forms.map((e) => e.name));
  }
  inSet('c.roaster', f.roasters);
  if (f.equipmentIds.isNotEmpty) {
    conds.add('EXISTS (SELECT 1 FROM recipes r WHERE r.coffee_id = c.id '
        'AND r.equipment_id IN (${_placeholders(f.equipmentIds.length)}))');
    args.addAll(f.equipmentIds);
  }

  void range(String col, NumRange<int> r) {
    if (r.min != null) {
      conds.add('$col >= ?');
      args.add(r.min);
    }
    if (r.max != null) {
      conds.add('$col <= ?');
      args.add(r.max);
    }
  }

  range('c.acidity', f.acidity);
  range('c.body', f.body);

  if (f.bestFor.isNotEmpty) {
    // An "omni" roast is suitable for every method.
    final targets = {...f.bestFor.map((e) => e.name), BrewTarget.omni.name};
    conds.add('(${targets.map((_) => "(',' || IFNULL(c.best_for, '') || ',') LIKE ?").join(' OR ')})');
    args.addAll(targets.map((t) => '%,$t,%'));
  }
  if (f.minSca != null) {
    conds.add('c.sca_score >= ?');
    args.add(f.minSca);
  }
  if (f.minAltitude != null) {
    // Any component grown that high.
    conds.add('EXISTS (SELECT 1 FROM coffee_origins o WHERE o.coffee_id = c.id '
        'AND COALESCE(o.altitude_max, o.altitude_min) >= ?)');
    args.add(f.minAltitude);
  }
  if (f.minRating != null) {
    conds.add('c.rating >= ?');
    args.add(f.minRating);
  }
  if (f.flavorCategories.isNotEmpty) {
    final descriptors = [
      for (final c in f.flavorCategories)
        for (final d in c.descriptors) d.toLowerCase(),
    ];
    const tagsExpr = "LOWER(IFNULL(c.flavor_tags, '') || IFNULL(c.aroma_tags, '') "
        "|| IFNULL(c.roaster_notes, ''))";
    conds.add('(${descriptors.map((_) => '$tagsExpr LIKE ?').join(' OR ')})');
    args.addAll(descriptors.map((d) => '%"$d"%'));
  }
  if (f.decaf != null) {
    conds.add('c.is_decaf = ?');
    args.add(f.decaf! ? 1 : 0);
  }
  if (f.composition != null) {
    conds.add('c.composition = ?');
    args.add(f.composition!.name);
  }
  // The shelf (At home / Library) is not a condition here: the repository
  // builds a different query for each.
  if (f.favoritesOnly) conds.add('c.is_favorite = 1');
  if (f.wouldBuyAgainOnly) conds.add('c.would_buy_again = 1');

  return SqlClause(conds.isEmpty ? '1 = 1' : conds.join(' AND '), args);
}

/// ORDER BY for a sort option. [reversed] flips the main direction; coffees
/// without a value (no rating, no purchase…) always stay at the end.
String orderByFor(SortOption sort, {bool reversed = false}) {
  String dir(String natural) =>
      reversed ? (natural == 'ASC' ? 'DESC' : 'ASC') : natural;
  return switch (sort) {
    SortOption.recent => 'c.created_at ${dir('DESC')}',
    SortOption.rating =>
      'c.rating IS NULL, c.rating ${dir('DESC')}, c.name COLLATE NOCASE',
    SortOption.scaScore =>
      'c.sca_score IS NULL, c.sca_score ${dir('DESC')}, c.name COLLATE NOCASE',
    SortOption.name => 'c.name COLLATE NOCASE ${dir('ASC')}',
    SortOption.lastPurchase =>
      'last_purchase IS NULL, last_purchase ${dir('DESC')}, c.created_at DESC',
  };
}
