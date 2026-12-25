import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/haptics/haptic_service.dart';

/// What a document scanner is showing.
enum ScanPhase { permission, scanning, morphing, error }

/// Camera permission, start-up, lifecycle and torch for the document scanners.
///
/// Each screen decides how it reads through [startReading] and [stopReading]:
/// live frames for cards and IDs, a timer for the passport strip.
mixin ScannerCamera<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  CameraController? camera;
  ScanPhase phase = ScanPhase.scanning;
  String errorMessage = '';
  bool capturing = false;
  bool pickingMedia = false;
  bool torchOn = false;
  bool torchSupported = true;

  /// The preview stream format, or null to leave it to the plugin.
  ImageFormatGroup? get frameFormat => null;

  /// Called with each new camera before it starts.
  void onCameraCreated(CameraController camera) {}

  Future<void> startReading();
  Future<void> stopReading();

  String cameraFailureMessage(Object error) =>
      'Camera failed to initialise: $error';

  bool get cameraReady => camera?.value.isInitialized ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(setTorch(false));
    unawaited(stopReading());
    camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!cameraReady) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(setTorch(false));
      unawaited(stopReading());
      camera!.pausePreview();
    } else if (state == AppLifecycleState.resumed) {
      camera!.resumePreview();
      if (phase == ScanPhase.scanning && !capturing && !pickingMedia) {
        unawaited(startReading());
      }
    }
  }

  Future<void> requestPermissionAndInit() async {
    final PermissionStatus status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      await initCamera();
    } else {
      setState(() => phase = ScanPhase.permission);
    }
  }

  Future<void> initCamera() async {
    final List<CameraDescription> cameras = await availableCameras();
    if (!mounted) return;
    if (cameras.isEmpty) {
      failScan('No camera found on this device.');
      return;
    }
    final CameraController controller = CameraController(
      cameras.firstWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      ),
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: frameFormat,
    );
    camera = controller;
    onCameraCreated(controller);
    try {
      await controller.initialize();
      if (!mounted) return;
      setState(() => phase = ScanPhase.scanning);
      await startReading();
    } catch (e) {
      if (mounted) failScan(cameraFailureMessage(e));
    }
  }

  /// Swaps the viewfinder for the error view.
  void failScan(String message) => setState(() {
    phase = ScanPhase.error;
    errorMessage = message;
  });

  Future<void> setTorch(bool on) async {
    if (!cameraReady) return;
    if (!torchSupported && on) return;
    try {
      await camera!.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      if (mounted && torchOn != on) {
        setState(() => torchOn = on);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          torchOn = false;
          if (on) torchSupported = false;
        });
      }
    }
  }

  Future<void> toggleTorch() async {
    HapticService.select();
    await setTorch(!torchOn);
  }
}

Future<ui.Image> decodeScanFile(String path) async =>
    decodeImageFromList(await File(path).readAsBytes());

/// Deletes a scanner's temporary file, ignoring one that is already gone.
Future<void> deleteScanFile(String? path) async {
  if (path == null) return;
  try {
    final File file = File(path);
    if (await file.exists()) await file.delete();
  } catch (_) {}
}
