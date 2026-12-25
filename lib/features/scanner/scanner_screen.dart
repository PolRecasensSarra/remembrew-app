import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/providers.dart';
import '../../data/catalog/upload_queue.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/label_match.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import 'bag_camera.dart';
import 'barcode_dialog.dart';
import 'barcode_lookup.dart';
import 'label_sheet.dart';
import 'owned_card.dart';

/// Finds a coffee from the barcode of its bag, or from a photo of its label
/// (see [BarcodeLookup] and [matchLabel]).
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

enum _Mode { looking, searching, result }

List<CatalogEntry> _match((String, List<CatalogEntry>) a) =>
    matchLabel(a.$1, a.$2);

class _ScannerScreenState extends ConsumerState<ScannerScreen>
    with WidgetsBindingObserver {
  late final BagCamera _camera;
  _Mode _mode = _Mode.looking;

  /// The camera is opening: black, with the buttons already there.
  bool _opening = true;

  /// The camera could not be opened.
  bool _noCamera = false;

  /// The camera is off (it is turned on again when looking).
  bool _stopped = true;
  bool _torch = false;

  /// The last barcode that was not found.
  String? _missing;

  /// The photo shown still, and whether this screen took it (and deletes it).
  String? _photo;
  bool _ownPhoto = false;

  /// The coffees of the panel, kept to show it again when coming back.
  List<CatalogEntry>? _panel;

  /// A sheet or a screen is open over the scanner.
  bool _away = false;
  bool _picking = false;
  bool _typing = false;

  /// Grows each time what is going on is cancelled or replaced.
  int _job = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = ref.read(bagCameraProvider);
    unawaited(_startCamera());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Back from what was opened over the scanner. The future of the push cannot
    // say when, as a sheet that replaces itself never completes it.
    final onTop = ModalRoute.isCurrentOf(context) ?? false;
    if (onTop && _away) {
      _away = false;
      if (_panel != null) {
        setState(() => _mode = _Mode.result);
        unawaited(_showPanel());
      } else {
        _look();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_stopCamera());
    } else if (state == AppLifecycleState.resumed) {
      final onTop = ModalRoute.isCurrentOf(context) ?? false;
      if (_mode == _Mode.looking && onTop && !_away && !_picking && _stopped) {
        unawaited(_startCamera());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _job++;
    _clearPhoto();
    unawaited(_camera.stop());
    super.dispose();
  }

  // The camera.

  Future<void> _startCamera() async {
    _stopped = false;
    if (mounted) setState(() => _opening = true);
    try {
      await _camera.start(_onBarcode);
    } catch (_) {
      _stopped = true;
      if (mounted) {
        setState(() {
          _noCamera = true;
          _opening = false;
        });
      }
      return;
    }
    if (!mounted || _mode != _Mode.looking || _away) {
      if (!_stopped) unawaited(_stopCamera());
      return;
    }
    setState(() {
      _noCamera = false;
      _opening = false;
      _torch = false;
    });
  }

  Future<void> _stopCamera() async {
    _stopped = true;
    await _camera.stop();
  }

  /// Back to looking: the photo and the panel go, the camera is on.
  void _look() {
    _job++;
    _clearPhoto();
    _panel = null;
    setState(() => _mode = _Mode.looking);
    if (_stopped) {
      unawaited(_startCamera());
    } else {
      unawaited(_camera.resume());
    }
  }

  void _clearPhoto() {
    final photo = _photo;
    if (photo != null && _ownPhoto) deletePhoto(photo);
    _photo = null;
    _ownPhoto = false;
  }

  // Barcodes.

  void _onBarcode(String code) {
    if (!mounted ||
        _mode != _Mode.looking ||
        _picking ||
        _typing ||
        code == _missing) {
      return;
    }
    unawaited(_lookUp(code));
  }

  Future<void> _lookUp(String code) async {
    final job = ++_job;
    setState(() => _mode = _Mode.searching);
    unawaited(_camera.freeze());

    final repo = ref.read(repositoryProvider);
    final result = await BarcodeLookup(
      libraryByBarcode: repo.findByBarcode,
      libraryByCatalogId: (id) async {
        final coffeeId = await repo.libraryCoffeeFor(id);
        return coffeeId == null ? null : repo.getCoffee(coffeeId);
      },
      catalog: ref.read(catalogSyncProvider),
      api: ref.read(barcodeApiProvider),
    ).lookUp(code);
    if (!mounted || job != _job) return;

    switch (result) {
      case BarcodeNotInCatalog() || BarcodeOffline() || BarcodeCheckFailed():
        _missing = code;
        _look();
        return;
      default:
        _missing = null;
    }
    switch (result) {
      case BarcodeInLibrary(:final coffee):
        await _alreadyOwned(coffee);
      case BarcodeInCatalog(:final entry):
        await _openAway('/catalog/${entry.id}');
      case BarcodeJustAdded():
        final go = await showBarcodeDialog(context, result);
        if (!mounted) return;
        if (go) {
          context.pushReplacement('/add', extra: result.manualCoffee);
        } else {
          _look();
        }
      default:
        _look();
    }
  }

  Future<void> _alreadyOwned(Coffee c) async {
    final action = await showOwnedCard(context, ref, c);
    if (!mounted) return;
    switch (action) {
      case 'open':
        context.pushReplacement('/coffee/${c.id}');
      case 'buy':
        context.pushReplacement('/coffee/${c.id}?purchase=1');
      default:
        _look();
    }
  }

  /// Opens a screen over the scanner, with the camera off.
  Future<void> _openAway(String location) async {
    _away = true;
    await _stopCamera();
    if (!mounted) return;
    unawaited(context.push(location));
  }

  Future<void> _typeBarcode() async {
    final ctrl = TextEditingController();
    _typing = true;
    final code = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l10n.enterBarcode),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: l10n.barcodeDigits),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, ctrl.text),
            child: Text(l10n.lookUp),
          ),
        ],
      ),
    );
    _typing = false;
    if (mounted && code != null && code.trim().isNotEmpty) {
      await _lookUp(code.trim());
    }
  }

  // The photo of the label.

  Future<void> _takePhoto() async {
    if (_mode != _Mode.looking || _opening || _noCamera) return;
    final job = ++_job;
    setState(() => _mode = _Mode.searching);
    final String path;
    try {
      path = await _camera.takePhoto();
    } catch (_) {
      if (mounted && job == _job) _look();
      return;
    }
    if (!mounted || job != _job) {
      deletePhoto(path);
      return;
    }
    await _read(path, own: true, job: job);
  }

  Future<void> _choosePhoto() async {
    if (_mode != _Mode.looking || _picking) return;
    _picking = true;
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
      );
    } catch (_) {
      _picking = false;
      if (mounted && _stopped && _mode == _Mode.looking) {
        unawaited(_startCamera());
      }
      return;
    }
    _picking = false;
    if (!mounted) return;
    if (file == null) {
      if (_stopped && _mode == _Mode.looking) unawaited(_startCamera());
      return;
    }
    final job = ++_job;
    setState(() => _mode = _Mode.searching);
    await _read(file.path, own: false, job: job);
  }

  Future<void> _read(String path, {required bool own, required int job}) async {
    setState(() {
      _photo = path;
      _ownPhoto = own;
    });
    await _stopCamera();
    var found = const <CatalogEntry>[];
    try {
      final reader = ref.read(labelReaderProvider);
      final catalog =
          await ref.read(catalogDatabaseProvider)?.everyCoffee() ??
          const <CatalogEntry>[];
      if (catalog.isNotEmpty) {
        await for (final text in reader.read(path)) {
          if (!mounted || job != _job) return;
          found = await compute(_match, (text, catalog));
          if (found.isNotEmpty) break;
        }
      }
    } catch (_) {
      found = const [];
    }
    if (!mounted || job != _job) return;
    if (found.isEmpty) {
      _searchByName();
      return;
    }
    setState(() {
      _panel = found;
      _mode = _Mode.result;
    });
    await _showPanel();
  }

  Future<void> _showPanel() async {
    final found = _panel;
    if (found == null) return;
    final job = _job;
    final inLibrary = await ref.read(repositoryProvider).libraryCatalogIds();
    if (!mounted || job != _job) return;
    final choice = await showLabelSheet(
      context,
      found: found,
      inLibrary: inLibrary,
    );
    if (!mounted || job != _job) return;
    if (choice is CatalogEntry) {
      await _chosen(choice);
    } else if (choice == labelSearchByName) {
      _searchByName();
    } else {
      _look();
    }
  }

  Future<void> _chosen(CatalogEntry entry) async {
    final repo = ref.read(repositoryProvider);
    final coffeeId = await repo.libraryCoffeeFor(entry.id);
    final coffee = coffeeId == null ? null : await repo.getCoffee(coffeeId);
    if (!mounted) return;
    final missing = _missing;
    if (coffee == null) {
      final barcode = missing == null
          ? ''
          : '?barcode=${Uri.encodeQueryComponent(missing)}';
      await _openAway('/catalog/${entry.id}$barcode');
      return;
    }
    final action = await showOwnedCard(context, ref, coffee);
    if (!mounted) return;
    if (action != 'open' && action != 'buy') {
      await _showPanel();
      return;
    }
    if (missing != null) {
      await repo.addBarcode(coffee.id!, missing);
      unawaited(ref.read(uploadQueueProvider)?.request(UploadTrigger.edited));
      if (!mounted) return;
    }
    context.pushReplacement(
      '/coffee/${coffee.id}${action == 'buy' ? '?purchase=1' : ''}',
    );
  }

  void _searchByName() {
    final missing = _missing;
    context.pushReplacement(
      missing == null
          ? '/lookup'
          : '/lookup?barcode=${Uri.encodeQueryComponent(missing)}',
    );
  }

  void _close() {
    if (_mode == _Mode.looking) {
      context.pop();
    } else {
      _look();
    }
  }

  // The screen.

  @override
  Widget build(BuildContext context) {
    ref.watch(bagCameraProvider);
    if (_noCamera && _mode == _Mode.looking) return _unavailable(context);
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final looking = _mode == _Mode.looking;
    final missing = _missing != null;
    final photo = _photo;
    return PopScope(
      canPop: looking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _look();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null)
                Image.file(
                  File(photo),
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                )
              else if (!_opening && !_stopped)
                _camera.preview(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 0.18, 0.7, 1],
                    colors: [
                      Color(0x99000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xB3000000),
                    ],
                  ),
                ),
              ),
              if (!looking) const ColoredBox(color: Color(0x59000000)),
              Positioned(
                top: padding.top + 4,
                left: 12,
                right: 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Round(
                      icon: Icons.close,
                      tooltip: l10n.close,
                      onPressed: _close,
                    ),
                    if (looking)
                      _Round(
                        icon: Icons.flash_on,
                        tooltip: l10n.torch,
                        onPressed: () {
                          if (_opening) return;
                          setState(() => _torch = !_torch);
                          unawaited(_camera.setTorch(_torch));
                        },
                      ),
                  ],
                ),
              ),
              if (looking) ...[
                Positioned(
                  left: 40,
                  right: 40,
                  top: padding.top + 100,
                  bottom: 220 + padding.bottom,
                  child: const IgnorePointer(
                    child: CustomPaint(painter: _Brackets()),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: (missing ? 148 : 156) + padding.bottom,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Semantics(
                          liveRegion: missing,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (missing)
                                Text(
                                  l10n.barcodeNotFound,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              Text(
                                missing
                                    ? l10n.photoOfLabel
                                    : l10n.barcodeOrLabel,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 40,
                  right: 40,
                  bottom: 52 + padding.bottom,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _Round(
                        icon: Icons.photo_library_outlined,
                        tooltip: l10n.choosePhoto,
                        onPressed: _choosePhoto,
                      ),
                      _Shutter(onPressed: _takePhoto),
                      missing
                          ? _Round(
                              icon: Icons.search,
                              tooltip: l10n.searchByName,
                              onPressed: _searchByName,
                            )
                          : _Round(
                              icon: Icons.keyboard,
                              tooltip: l10n.typeBarcode,
                              onPressed: _typeBarcode,
                            ),
                    ],
                  ),
                ),
              ] else if (_mode == _Mode.searching)
                const Center(
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 4,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _unavailable(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          EmptyState(
            icon: Icons.no_photography_outlined,
            title: l10n.cameraUnavailable,
            message: l10n.cameraUnavailableInfo,
            action: FilledButton(
              onPressed: _typeBarcode,
              child: Text(l10n.typeBarcode),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: IconButton(
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close),
                  onPressed: () => context.pop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A round button over the camera.
class _Round extends StatelessWidget {
  const _Round({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    padding: EdgeInsets.zero,
    iconSize: 24,
    style: IconButton.styleFrom(
      fixedSize: const Size(48, 48),
      minimumSize: const Size(48, 48),
      backgroundColor: Colors.black.withValues(alpha: 0.45),
      foregroundColor: Colors.white,
    ),
    icon: Icon(icon),
  );
}

/// The button that takes the photo.
class _Shutter extends StatelessWidget {
  const _Shutter({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: l10n.takePhotoButton,
    child: Semantics(
      button: true,
      label: l10n.takePhotoButton,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 76,
          height: 76,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The four white corners of the frame.
class _Brackets extends CustomPainter {
  const _Brackets();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const r = 20.0, l = 34.0;
    for (final (sx, sy) in [
      (1.0, 1.0),
      (-1.0, 1.0),
      (1.0, -1.0),
      (-1.0, -1.0),
    ]) {
      canvas.save();
      canvas.translate(sx < 0 ? size.width : 0, sy < 0 ? size.height : 0);
      canvas.scale(sx, sy);
      canvas.drawPath(
        Path()
          ..moveTo(0, l)
          ..lineTo(0, r)
          ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
          ..lineTo(l, 0),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_) => false;
}
