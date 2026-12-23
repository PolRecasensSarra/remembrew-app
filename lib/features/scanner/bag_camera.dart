import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// The camera of the scanner. An interface so that tests have one without a
/// phone.
abstract interface class BagCamera {
  /// Opens the camera, or throws when it cannot (no permission, no camera).
  /// From then on [onBarcode] gets each barcode it sees, many times a second.
  Future<void> start(void Function(String code) onBarcode);

  /// Lets go of the camera. Can be called at any time, also twice.
  Future<void> stop();

  /// The image stays still and barcodes are not looked for, until [resume].
  Future<void> freeze();
  Future<void> resume();

  /// The path of the photo taken, a temporary file.
  Future<String> takePhoto();

  Future<void> setTorch(bool on);

  /// What the camera sees, filling the space it is given. Only while started.
  Widget preview();
}

/// Reads all the text of a photo, on the phone.
abstract interface class LabelReader {
  Future<String> read(String path);
}

final bagCameraProvider = Provider.autoDispose<BagCamera>((ref) {
  final camera = _DeviceCamera();
  ref.onDispose(camera.stop);
  return camera;
});

final labelReaderProvider = Provider<LabelReader>((_) => const _MlKitReader());

class _DeviceCamera implements BagCamera {
  CameraController? _controller;
  BarcodeScanner? _scanner;
  bool _reading = false;
  bool _frozen = false;

  /// Grows with each start and stop, so that a slow start that is no longer
  /// wanted lets go of the camera.
  int _turn = 0;

  @override
  Future<void> start(void Function(String code) onBarcode) async {
    await stop();
    final turn = _turn;
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw CameraException('noCamera', 'This device has no camera');
    }
    final description = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final controller = CameraController(
      description,
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    final scanner = BarcodeScanner(
      formats: const [
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upca,
        BarcodeFormat.upce,
        BarcodeFormat.code128,
      ],
    );
    try {
      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);
      if (turn == _turn) {
        await controller.startImageStream((image) => _look(image, onBarcode));
      }
    } catch (_) {
      await controller.dispose();
      await scanner.close();
      rethrow;
    }
    if (turn != _turn) {
      await controller.dispose();
      await scanner.close();
      return;
    }
    _controller = controller;
    _scanner = scanner;
    _frozen = false;
  }

  /// One image at a time: those that arrive meanwhile are skipped.
  Future<void> _look(
    CameraImage image,
    void Function(String code) onBarcode,
  ) async {
    final controller = _controller;
    final scanner = _scanner;
    if (_reading || _frozen || controller == null || scanner == null) return;
    final input = _input(image, controller);
    if (input == null) return;
    _reading = true;
    try {
      for (final barcode in await scanner.processImage(input)) {
        final code = barcode.rawValue;
        if (code == null || code.isEmpty) continue;
        if (!_frozen && identical(controller, _controller)) onBarcode(code);
        break;
      }
    } catch (_) {
      // The next image is another chance.
    } finally {
      _reading = false;
    }
  }

  InputImage? _input(CameraImage image, CameraController controller) {
    if (image.planes.length != 1) return null;
    final turned = switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final sensor = controller.description.sensorOrientation;
    final front =
        controller.description.lensDirection == CameraLensDirection.front;
    final rotation = InputImageRotationValue.fromRawValue(
      (front ? sensor + turned : sensor - turned + 360) % 360,
    );
    if (rotation == null) return null;
    return InputImage.fromBytes(
      bytes: image.planes.single.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: image.planes.single.bytesPerRow,
      ),
    );
  }

  @override
  Future<void> stop() async {
    _turn++;
    final controller = _controller;
    final scanner = _scanner;
    _controller = null;
    _scanner = null;
    await controller?.dispose();
    await scanner?.close();
  }

  @override
  Future<void> freeze() async {
    _frozen = true;
    await _controller?.pausePreview();
  }

  @override
  Future<void> resume() async {
    await _controller?.resumePreview();
    _frozen = false;
  }

  @override
  Future<String> takePhoto() async {
    final controller = _controller;
    if (controller == null) {
      throw CameraException('stopped', 'The camera is not on');
    }
    return (await controller.takePicture()).path;
  }

  @override
  Future<void> setTorch(bool on) async =>
      _controller?.setFlashMode(on ? FlashMode.torch : FlashMode.off);

  @override
  Widget preview() {
    final controller = _controller;
    final size = controller?.value.previewSize;
    if (controller == null || size == null) return const SizedBox.shrink();
    // The sensor lies on its side: its width is the height of the preview.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height,
          height: size.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _MlKitReader implements LabelReader {
  const _MlKitReader();

  @override
  Future<String> read(String path) async {
    final recognizer = TextRecognizer();
    try {
      return (await recognizer.processImage(
        InputImage.fromFilePath(path),
      )).text;
    } finally {
      await recognizer.close();
    }
  }
}

/// Deletes a photo taken only to read it.
void deletePhoto(String path) =>
    unawaited(File(path).delete().then<void>((_) {}, onError: (_) {}));
