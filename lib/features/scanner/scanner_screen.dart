import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/providers.dart';
import '../../data/remote/lookup_result.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';

/// Scans a bag barcode, checks the library, then Open Food Facts.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
    ],
  );
  bool _busy = false;
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final code = capture.barcodes
        .map((b) => b.rawValue)
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
    if (code == null) return;
    await _handle(code);
  }

  Future<void> _handle(String code) async {
    setState(() {
      _busy = true;
      _status = 'Looking up $code…';
    });
    await _controller.stop();

    final existing = await ref.read(repositoryProvider).findByBarcode(code);
    if (!mounted) return;
    if (existing.isNotEmpty) {
      await _alreadyOwned(existing.first);
      return;
    }

    LookupResult? result;
    String? error;
    try {
      result = await ref.read(openFoodFactsProvider).byBarcode(code);
    } on LookupException catch (e) {
      error = e.message;
    } catch (_) {
      // Anything unexpected (e.g. a Wi-Fi login page instead of JSON) must
      // not leave the scanner stuck on "Looking up…".
      error = 'Open Food Facts sent an unexpected answer. Check your connection and try again.';
    }
    if (!mounted) return;

    if (result == null) {
      final manual = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(error == null ? 'Not found' : 'Lookup failed'),
          content: Text(error ??
              'Barcode $code is not in Open Food Facts. You can enter the coffee manually (the barcode will be saved).'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Scan again')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enter manually')),
          ],
        ),
      );
      if (!mounted) return;
      if (manual == true) {
        context.pushReplacement('/add',
            extra: LookupResult(coffee: Coffee(packages: [CoffeePackage(barcode: code)]), source: LookupSource.manual));
      } else {
        _resume();
      }
      return;
    }
    context.pushReplacement('/add', extra: result);
  }

  Future<void> _alreadyOwned(Coffee c) async {
    // A coffee on the Wishlist is one you meant to buy: say so and make
    // logging the bag the main action.
    final wishlisted = await ref.read(repositoryProvider).isWishlisted(c.id!);
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        icon: Icon(wishlisted ? Icons.bookmark : Icons.inventory_2_outlined),
        title: Text(wishlisted ? 'On your Wishlist' : 'Already in your library'),
        content: Text('${c.name}\n${c.displayRoaster}'),
        actions: wishlisted
            ? [
                TextButton(onPressed: () => Navigator.pop(d, 'scan'), child: const Text('Scan again')),
                TextButton(onPressed: () => Navigator.pop(d, 'open'), child: const Text('Open')),
                FilledButton(onPressed: () => Navigator.pop(d, 'buy'), child: const Text('I bought it')),
              ]
            : [
                TextButton(onPressed: () => Navigator.pop(d, 'scan'), child: const Text('Scan again')),
                TextButton(onPressed: () => Navigator.pop(d, 'buy'), child: const Text('Log purchase')),
                FilledButton(onPressed: () => Navigator.pop(d, 'open'), child: const Text('Open')),
              ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'open':
        context.pushReplacement('/coffee/${c.id}');
      case 'buy':
        context.pushReplacement('/coffee/${c.id}?purchase=1');
      default:
        _resume();
    }
  }

  void _resume() {
    setState(() {
      _busy = false;
      _status = null;
    });
    _controller.start();
  }

  Future<void> _typeBarcode() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Enter barcode'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'EAN / UPC digits'),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, ctrl.text), child: const Text('Look up')),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) await _handle(code.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan barcode'),
        actions: [
          IconButton(
            tooltip: 'Torch',
            icon: const Icon(Icons.flash_on),
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            tooltip: 'Type barcode',
            icon: const Icon(Icons.keyboard),
            onPressed: _busy ? null : _typeBarcode,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => EmptyState(
              icon: Icons.no_photography_outlined,
              title: 'Camera unavailable',
              message: 'Allow camera access or type the barcode instead.\n(${error.errorCode.name})',
              action: FilledButton(onPressed: _typeBarcode, child: const Text('Type barcode')),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 280,
                height: 160,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (_busy)
                      const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      const Icon(Icons.qr_code_scanner),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(_status ?? 'Point the camera at the barcode on the bag'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
