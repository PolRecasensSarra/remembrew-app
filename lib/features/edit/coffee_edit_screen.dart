import 'dart:io';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/providers.dart';
import '../../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import '../../data/photo_storage.dart';
import '../../data/remote/lookup_result.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../common/form_scaffold.dart';
import '../common/widgets.dart';
import 'form_widgets.dart';
import 'format_fields.dart';
import 'origin_fields.dart';
import 'tile_pickers.dart';

/// Create (optionally prefilled from a lookup) or edit a coffee.
class CoffeeEditScreen extends ConsumerStatefulWidget {
  const CoffeeEditScreen({super.key, this.coffeeId, this.prefill});
  final int? coffeeId;
  final LookupResult? prefill;

  @override
  ConsumerState<CoffeeEditScreen> createState() => _CoffeeEditScreenState();
}

class _CoffeeEditScreenState extends ConsumerState<CoffeeEditScreen> {
  Coffee? _c;
  bool _saving = false;
  final _formKey = GlobalKey<FormState>();

  // Text fields
  final _name = TextEditingController();
  final _roaster = TextEditingController();
  final _edition = TextEditingController();
  final _weight = TextEditingController();
  final _barcode = TextEditingController();
  final _importer = TextEditingController();
  final _description = TextEditingController();
  final _productUrl = TextEditingController();
  final _sca = TextEditingController();
  final _arabica = TextEditingController();
  final _aromaNotes = TextEditingController();
  final _flavorNotes = TextEditingController();
  final _personal = TextEditingController();

  /// Fields of each origin, parallel to the coffee's origins.
  final List<OriginControllers> _parts = [];

  /// Farm/altitude/variety while the coffee has no country yet. They move to
  /// the first origin when one is added, and are saved as a component without
  /// a country if none is.
  OriginControllers _loose = OriginControllers();

  String? _originalPhoto;

  /// Photos copied into app storage while this form is open. Any that do
  /// not end up on the saved coffee are deleted.
  final List<String> _sessionPhotos = [];
  bool _saved = false;

  bool get _isNew => widget.coffeeId == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      _load(widget.prefill?.coffee.copy() ?? Coffee());
    } else {
      ref.read(repositoryProvider).getCoffee(widget.coffeeId!).then((c) {
        if (mounted && c != null) setState(() => _load(c.copy()));
      });
    }
  }

  void _load(Coffee c) {
    _c = c;
    _originalPhoto = c.photoPath;
    String s(Object? v) => v?.toString() ?? '';
    _name.text = c.name;
    _roaster.text = s(c.roaster);
    _edition.text = s(c.edition);
    _importer.text = s(c.importer);
    _description.text = s(c.description);
    _productUrl.text = s(c.productUrl);
    _loadInline();
    _sca.text = c.scaScore == null ? '' : c.scaScore!.toString();
    _arabica.text = s(c.arabicaPercent);
    _aromaNotes.text = s(c.aromaNotes);
    _flavorNotes.text = s(c.flavorNotes);
    _personal.text = s(c.personalNotes);
    for (final p in _parts) {
      p.dispose();
    }
    _parts
      ..clear()
      ..addAll(c.origins.map(OriginControllers.fromOrigin));
    _loose.dispose();
    _loose = OriginControllers();
    _initial = _snapshot();
  }

  String? _initial;

  /// With one format its weight and barcode are edited in line; they are
  /// written to the format when it matters ([_syncInline]).
  void _loadInline() {
    final p = _c!.packages.first;
    _weight.text = p.weightG?.toString() ?? '';
    _barcode.text = p.barcode ?? '';
  }

  void _syncInline() {
    final c = _c!;
    if (c.packages.length != 1) return;
    c.packages.first
      ..weightG = weightFrom(_weight)
      ..barcode = _text(_barcode);
  }

  /// Everything the user can change, to detect unsaved edits.
  String _snapshot() {
    final c = _c;
    if (c == null) return '';
    final row = c.toRow()
      ..remove('created_at')
      ..remove('updated_at');
    return jsonEncode([
      row,
      [for (final p in c.packages) p.toRow(0, 0)],
      [for (final o in c.origins) o.countryCode],
      for (final p in [..._parts, _loose]) p.snapshot,
      for (final t in [
        _name, _roaster, _edition, _weight, _barcode, _importer, _description, _productUrl,
        _sca, _arabica, _aromaNotes, _flavorNotes, _personal,
      ])
        t.text,
    ]);
  }

  @override
  void dispose() {
    for (final c in [
      _name, _roaster, _edition, _weight, _barcode, _importer, _description, _productUrl,
      _sca, _arabica, _aromaNotes, _flavorNotes, _personal,
    ]) {
      c.dispose();
    }
    for (final p in [..._parts, _loose]) {
      p.dispose();
    }
    if (!_saved) {
      for (final p in _sessionPhotos) {
        PhotoStorage.delete(p);
      }
    }
    super.dispose();
  }

  String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
  int? _int(TextEditingController c) => int.tryParse(c.text.trim());
  double? _double(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource?>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(s, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(s, ImageSource.gallery),
          ),
          if (_c!.photoPath != null)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove photo'),
              onTap: () {
                setState(() => _c!.photoPath = null);
                Navigator.pop(s);
              },
            ),
        ]),
      ),
    );
    if (source == null) return;
    final file = await ImagePicker()
        .pickImage(source: source, maxWidth: 1600, imageQuality: 85);
    if (file == null) return;
    final stored = await PhotoStorage.importFile(file.path);
    _sessionPhotos.add(stored);
    if (!mounted) {
      await PhotoStorage.delete(stored);
      return;
    }
    setState(() => _c!.photoPath = stored);
  }

  Future<void> _delete() async {
    final c = _c!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete coffee?'),
        content: Text('"${c.name}" will be permanently deleted with its purchases and '
            'recipes. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final router = GoRouter.of(context);
    final photo = _originalPhoto;
    _saved = true; // nothing to clean up: the coffee is going away
    // Leave the form and the coffee sheet first, so nothing flashes
    // "Coffee not found" while the data disappears.
    router.go('/');
    await repo.deleteCoffee(c.id!);
    await PhotoStorage.delete(photo);
    for (final p in _sessionPhotos) {
      await PhotoStorage.delete(p);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final c = _c!;
    setState(() => _saving = true);
    final repo = ref.read(repositoryProvider);

    c
      ..name = _name.text.trim()
      ..roaster = _text(_roaster)
      ..edition = _text(_edition)
      ..importer = _text(_importer)
      ..description = _text(_description)
      ..productUrl = _text(_productUrl)
      ..scaScore = _double(_sca)
      ..arabicaPercent = _int(_arabica)
      ..aromaNotes = _text(_aromaNotes)
      ..flavorNotes = _text(_flavorNotes)
      ..personalNotes = _text(_personal);
    _syncInline();
    if (!c.isDecaf) c.decafMethod = null;
    if (c.origins.isEmpty) {
      // Details without a country are kept on a component without one.
      if (_loose.hasContent) {
        final origin = Origin();
        _loose.writeTo(origin);
        origin.percent = null;
        c.origins.add(origin);
        _parts.add(_loose);
        _loose = OriginControllers();
      }
    } else {
      for (var i = 0; i < c.origins.length; i++) {
        _parts[i].writeTo(c.origins[i]);
      }
      // A single origin is the whole coffee: no share to keep. A blend with
      // only one known component keeps its share.
      if (c.composition == Composition.singleOrigin && c.origins.length == 1) {
        c.origins.single.percent = null;
      }
      // A single component without a country and without details is nothing.
      if (c.composition == Composition.singleOrigin &&
          c.origins.length == 1 &&
          c.origins.single.countryCode == null &&
          !c.origins.single.hasDetails) {
        c.origins.clear();
        _loose.dispose();
        _loose = _parts.removeLast();
      }
    }
    if (c.origins.length > 1) c.composition = Composition.blend;
    // 80+ SCA points is specialty by definition.
    if (c.scaScore != null && c.scaScore! >= 80) c.isSpecialty = true;

    // Download the public photo once, when the user did not pick one.
    final remote = widget.prefill?.imageUrl;
    if (_isNew && c.photoPath == null && remote != null) {
      c.photoPath = await PhotoStorage.download(remote);
      // Like a picked photo: removed if the coffee is never saved.
      if (c.photoPath != null) _sessionPhotos.add(c.photoPath!);
    }

    final int id;
    try {
      id = await repo.saveCoffee(c);
    } catch (e) {
      // Keep the form as it is, ready to try again.
      if (mounted) {
        setState(() => _saving = false);
        showAppMessage(context, 'Could not save the coffee: $e', icon: Icons.error_outline);
      }
      return;
    }
    _saved = true;
    if (!_isNew && _originalPhoto != null && _originalPhoto != c.photoPath) {
      await PhotoStorage.delete(_originalPhoto);
    }
    for (final p in _sessionPhotos) {
      if (p != c.photoPath) await PhotoStorage.delete(p);
    }
    if (!mounted) return;
    if (_isNew) {
      context.pushReplacement('/coffee/$id?created=1');
    } else {
      context.pop();
    }
  }

  /// Adds an origin. In a blend the new component opens straight away so
  /// its details can be filled in.
  Future<void> _addOrigin(Coffee c) async {
    final code = await pickCountry(context);
    if (code == null || !mounted) return;
    final origin = Origin(countryCode: code);
    setState(() {
      c.origins.add(origin);
      if (_parts.isEmpty) {
        // The farm/altitude typed so far belong to this first origin.
        _parts.add(_loose);
        _loose = OriginControllers();
      } else {
        _parts.add(OriginControllers());
      }
    });
    if (c.composition == Composition.blend) await _editComponent(c, c.origins.length - 1);
  }

  void _removeOrigin(Coffee c, int i) {
    setState(() {
      c.origins.removeAt(i);
      final removed = _parts.removeAt(i);
      if (_parts.isEmpty) {
        // Keep what was typed: it stays on the coffee.
        _loose.dispose();
        _loose = removed;
      } else {
        removed.dispose();
      }
    });
  }

  Future<String?> _changeCountry(Coffee c, int i) async {
    final code = await pickCountry(context);
    if (code != null && mounted) setState(() => c.origins[i].countryCode = code);
    return code;
  }

  Future<void> _editComponent(Coffee c, int i) async {
    final origin = c.origins[i];
    final result = await showOriginComponentSheet(
      context,
      origin: origin,
      controllers: _parts[i],
      onChangeCountry: () => _changeCountry(c, c.origins.indexOf(origin)),
    );
    if (!mounted) return;
    final index = c.origins.indexOf(origin);
    if (result == ComponentSheetResult.remove && index >= 0) {
      _removeOrigin(c, index);
    } else {
      setState(() {}); // the row shows what was typed in the sheet
    }
  }

  /// Edits [c].packages[i] in the format sheet and applies what it asks.
  Future<void> _editFormat(Coffee c, int i) async {
    final package = c.packages[i];
    final result = await showFormatSheet(context,
        package: package, canRemove: c.packages.length > 1);
    if (!mounted) return;
    if (result == FormatSheetResult.remove) {
      setState(() {
        c.packages.remove(package);
        if (c.packages.length == 1) _loadInline();
      });
    } else {
      setState(() {});
    }
  }

  /// Adds a blank format and opens its sheet; closing the sheet without
  /// "Done" drops it again.
  Future<void> _addFormat(Coffee c) async {
    _syncInline();
    final package = CoffeePackage();
    setState(() => c.packages.add(package));
    final result = await showFormatSheet(context, package: package, canRemove: true);
    if (!mounted) return;
    setState(() {
      if (result != FormatSheetResult.done) {
        c.packages.remove(package);
        if (c.packages.length == 1) _loadInline();
      }
    });
  }

  /// One format in line, or a row for each when there are several.
  List<Widget> _formatFields(Coffee c) {
    final many = c.packages.length > 1;
    final full = c.packages.length >= CatalogLimits.packages;
    if (!many) {
      return [
        FormatFields(
          form: c.packages.first.form,
          onFormChanged: (f) => setState(() => c.packages.first.form = f),
          weight: _weight,
          barcode: _barcode,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextButton.icon(
              onPressed: () => _addFormat(c),
              icon: const Icon(Icons.add),
              label: const Text('Add another format'),
            ),
          ),
        ),
      ];
    }
    return [
      const FieldTitle('Formats'),
      for (var i = 0; i < c.packages.length; i++)
        FormatRow(
          key: ObjectKey(c.packages[i]),
          package: c.packages[i],
          onTap: () => _editFormat(c, i),
        ),
      if (!full)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: OutlinedButton.icon(
            onPressed: () => _addFormat(c),
            icon: const Icon(Icons.add),
            label: const Text('Add format'),
          ),
        ),
    ];
  }

  List<Widget> _compositionFields(Coffee c, TextTheme t, ColorScheme scheme) {
    final n = c.origins.length;
    final blend = c.composition == Composition.blend;
    return [
      Labeled(
        label: 'Type',
        child: SegmentedButton<Composition>(
          segments: [
            for (final v in Composition.values)
              ButtonSegment(
                value: v,
                label: Text(v.label),
                // Several components can only be a blend.
                enabled: !(v == Composition.singleOrigin && n > 1),
              ),
          ],
          selected: {c.composition},
          onSelectionChanged: (s) => setState(() => c.composition = s.first),
        ),
      ),
      if (!blend && n == 0) ...[
        Labeled(
          label: 'Country',
          child: PickerField(placeholder: 'Choose a country', onTap: () => _addOrigin(c)),
        ),
        OriginDetailFields(controllers: _loose, showRegion: false),
      ] else if (!blend && c.origins.single.countryCode == null) ...[
        // A component without a country: the details are kept; the country
        // can be chosen later.
        Labeled(
          label: 'Country',
          child: PickerField(placeholder: 'Choose a country', onTap: () => _changeCountry(c, 0)),
        ),
        OriginDetailFields(controllers: _parts.single, showRegion: false),
      ] else if (!blend) ...[
        Labeled(
          label: 'Country',
          trailing: InkWell(
            onTap: () => _removeOrigin(c, 0),
            child: Text('Remove', style: t.labelLarge?.copyWith(color: scheme.error)),
          ),
          child: PickerField(
            value: countryLabel(c.origins.single.countryCode),
            onTap: () => _changeCountry(c, 0),
          ),
        ),
        OriginDetailFields(controllers: _parts.single),
      ] else ...[
        if (n == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('No components yet.',
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        for (var i = 0; i < n; i++)
          OriginComponentRow(
            key: ObjectKey(_parts[i]),
            origin: c.origins[i],
            controllers: _parts[i],
            onTap: () => _editComponent(c, i),
          ),
        Builder(builder: (context) {
          final shares = _parts.map((p) => p.percentValue).whereType<int>();
          final total = shares.fold(0, (a, b) => a + b);
          if (shares.isEmpty || total == 100) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Shares add up to $total% (not 100%).',
                style: t.bodySmall?.copyWith(color: scheme.error)),
          );
        }),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: OutlinedButton.icon(
            onPressed: () => _addOrigin(c),
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Add component'),
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final roasters = ref.watch(roastersProvider).value ?? const [];
    final sca = _double(_sca);
    final scoredSpecialty = sca != null && sca >= 80;

    return FormScaffold(
      title: _isNew ? 'New coffee' : 'Edit coffee',
      onSave: _save,
      saving: _saving,
      // A new coffee prefilled from a lookup counts as "changed": leaving
      // would lose the imported data.
      isDirty: () =>
          (_isNew && widget.prefill != null && widget.prefill!.source != LookupSource.manual) ||
          _snapshot() != _initial,
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          children: [
            if (widget.prefill != null && widget.prefill!.source != LookupSource.manual)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  color: scheme.secondaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: Text('Prefilled from ${widget.prefill!.source.label}'),
                    subtitle: const Text('Review and complete the details'),
                  ),
                ),
              ),
            // ------------------------------------------------------- photo
            Center(
              child: GestureDetector(
                onTap: _pickPhoto,
                child: Stack(
                  children: [
                    c.photoPath != null && File(c.photoPath!).existsSync()
                        ? CoffeeThumb(coffee: c, size: 120, radius: 20)
                        : widget.prefill?.imageUrl != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Image.network(widget.prefill!.imageUrl!,
                                    width: 120,
                                    height: 120,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        CoffeeThumb(coffee: c, size: 120, radius: 20)),
                              )
                            : CoffeeThumb(coffee: c, size: 120, radius: 20),
                    const Positioned(
                      right: 6,
                      bottom: 6,
                      child: CircleAvatar(radius: 16, child: Icon(Icons.photo_camera, size: 16)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ------------------------------------------------------ basics
            FormSection(title: 'Basics', icon: Icons.coffee_outlined, children: [
              Labeled(
                label: 'Name *',
                child: TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ),
              Labeled(
                label: 'Roaster / brand',
                child: SuggestField(controller: _roaster, suggestions: roasters, label: ''),
              ),
              Labeled(
                label: 'Edition',
                child: TextField(
                  controller: _edition,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.edition)],
                  decoration: const InputDecoration(hintText: 'Lot 23, Christmas 2026'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  FilterChip(
                    showCheckmark: false,
                    avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: const Text('Limited edition'),
                    selected: c.limitedEdition,
                    onSelected: (v) => setState(() => c.limitedEdition = v),
                  ),
                  FilterChip(
                    showCheckmark: false,
                    avatar: const Icon(Icons.block, size: 18),
                    label: const Text('No longer sold'),
                    selected: c.discontinued,
                    onSelected: (v) => setState(() => c.discontinued = v),
                  ),
                ]),
              ),
              ..._formatFields(c),
            ]),

            // ------------------------------------------------- in the cup
            // What the roaster gives for the whole bag, blend or not.
            FormSection(title: 'In the cup', icon: Icons.local_cafe_outlined, children: [
              Labeled(
                label: "Roaster's tasting notes",
                child: TagEditor(
                  tags: c.roasterNotes,
                  title: "Roaster's notes",
                  onChanged: (v) => setState(() => c.roasterNotes = v),
                ),
              ),
              Labeled(
                label: 'SCA score',
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      controller: _sca,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}([.,]\d{0,2})?')),
                      ],
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final d = double.tryParse(v.replaceAll(',', '.'));
                        if (d == null || d < 0 || d > 100) return 'Between 0 and 100';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Tooltip(
                      message: scoredSpecialty
                          ? '80+ points is specialty by definition'
                          : 'Specialty without a published score',
                      child: FilterChip(
                        // No check mark: the chip keeps the same width when
                        // toggled, so the score field never resizes.
                        showCheckmark: false,
                        avatar: Icon(
                          (scoredSpecialty || c.isSpecialty)
                              ? Icons.workspace_premium
                              : Icons.workspace_premium_outlined,
                          size: 18,
                        ),
                        label: const Text('Specialty'),
                        selected: scoredSpecialty || c.isSpecialty,
                        // Stays visibly selected (not greyed out) when the score
                        // makes it specialty; tapping then just explains why.
                        onSelected: (v) => scoredSpecialty
                            ? showAppMessage(context, 'A score of 80 or more is always specialty', icon: Icons.info_outline)
                            : setState(() => c.isSpecialty = v),
                      ),
                    ),
                  ),
                ]),
              ),
              Labeled(
                label: 'Species',
                child: SpeciesSegments(
                  selected: c.species,
                  onChanged: (s) => setState(() => c.species = s),
                ),
              ),
              if (c.species == Species.arabicaRobusta)
                Labeled(
                  label: 'Arabica %',
                  child: TextField(
                    controller: _arabica,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(suffixText: '%'),
                  ),
                ),
              Labeled(
                label: 'Decaf',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Switch(
                    value: c.isDecaf,
                    onChanged: (v) => setState(() => c.isDecaf = v),
                  ),
                ),
              ),
              if (c.isDecaf)
                Labeled(
                  label: 'Decaf method',
                  child: ChipChoices<DecafMethod>(
                    values: DecafMethod.values,
                    selected: c.decafMethod,
                    labelOf: (m) => m.label,
                    onChanged: (m) => setState(() => c.decafMethod = m),
                  ),
                ),
            ]),

            // ------------------------------------------------- composition
            // Where it comes from: one origin, or each component of a blend.
            FormSection(title: 'Composition', icon: Icons.public, children: [
              ..._compositionFields(c, t, scheme),
              Labeled(
                label: 'Importer',
                child: TextField(
                  controller: _importer,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.importer)],
                  decoration: const InputDecoration(hintText: 'Covoya, Nordic Approach…'),
                ),
              ),
            ]),

            // ------------------------------------------------------- roast
            // Same order as the coffee sheet: what it is good for, then the
            // roast level.
            FormSection(title: 'Use & roast', icon: Icons.local_fire_department_outlined, children: [
              Labeled(
                label: 'Recommended for',
                child: BrewTargetTiles(
                  selected: c.bestFor,
                  onChanged: (v) => setState(() => c.bestFor = v),
                ),
              ),
              Labeled(
                label: 'Roast level',
                child: RoastTiles(
                  selected: c.roastLevel,
                  onChanged: (r) => setState(() => c.roastLevel = r),
                ),
              ),
            ]),

            // ------------------------------------------------ from the roaster
            FormSection(title: 'From the roaster', icon: Icons.storefront_outlined, children: [
              Labeled(
                label: 'Description',
                child: TextField(
                  controller: _description,
                  minLines: 4,
                  maxLines: 10,
                  maxLength: CatalogLimits.description,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                      Text('$currentLength / $maxLength'),
                  decoration: const InputDecoration(
                      hintText: "Text from the roaster's bag or website."),
                ),
              ),
              Labeled(
                label: 'Product link',
                child: TextFormField(
                  controller: _productUrl,
                  keyboardType: TextInputType.url,
                  inputFormatters: [LengthLimitingTextInputFormatter(CatalogLimits.url)],
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.link), hintText: 'https://…'),
                  validator: (v) {
                    final link = v?.trim() ?? '';
                    if (link.isEmpty) return null;
                    return link.toLowerCase().startsWith('https://') && link.length > 8
                        ? null
                        : 'Use an https:// link';
                  },
                ),
              ),
              Labeled(
                label: 'Certifications',
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final cert in Certification.values)
                    FilterChip(
                      label: Text(cert.label),
                      selected: c.certifications.contains(cert),
                      onSelected: (on) => setState(() {
                        on ? c.certifications.add(cert) : c.certifications.remove(cert);
                      }),
                    ),
                ]),
              ),
            ]),

            if (_isNew)
              Text(
                'After saving, log your bag, rate it and add how you brew it from the coffee sheet.',
                style: t.bodySmall,
              ),
            if (!_isNew) DeleteButton(label: 'Delete coffee', onPressed: _delete),
          ],
        ),
      ),
    );
  }
}
