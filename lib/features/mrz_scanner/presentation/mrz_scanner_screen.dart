import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_card_bloom.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner/scanner_cropper.dart';
import '../application/mrz_scanner_service.dart';
import '../domain/mrz_result.dart';

/// The screen returns a raw [MrzResult]; confirming it is the flow's job,
/// so there is no review state here any more.
enum _ScanState { permission, scanning, morphing, error }

class MrzScannerScreen extends StatefulWidget {
  const MrzScannerScreen({super.key});

  @override
  State<MrzScannerScreen> createState() => _MrzScannerScreenState();
}

class _MrzScannerScreenState extends State<MrzScannerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _controller;
  bool _isCapturing = false;
  bool _pickingMedia = false;
  bool _torchOn = false;
  bool _torchSupported = true;

  /// Drives the automatic capture loop alongside the manual shutter.
  Timer? _autoScan;
  int _attempts = 0;
  _ScanState _state = _ScanState.scanning;
  String? _capturedImagePath;
  String _errorMessage = '';
  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _capturedImage;
  double _capturedAspect = 1.42;
  MrzResult? _verifiedResult;

  late final AnimationController _bloomCtrl;
  ui.Image? _bloomCardImage;
  double _liveAura = 0.0;

  static const double _passportAspect = 1.42;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bloomCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    unawaited(ScanMorphShaders.warmUp());
    _requestPermissionAndInit();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopAutoScan();
    unawaited(_setTorch(false));
    _controller?.dispose();
    _bloomCardImage?.dispose();
    _bloomCtrl.dispose();
    _capturedImage?.dispose();
    _morphController.dispose();
    // MrzScannerService owns an app-lifetime recogniser; nothing to close.
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopAutoScan();
      unawaited(_setTorch(false));
      controller.pausePreview();
    } else if (state == AppLifecycleState.resumed) {
      controller.resumePreview();
      if (_state == _ScanState.scanning && !_isCapturing && !_pickingMedia) {
        _startAutoScan();
      }
    }
  }

  // ── Permission & Camera ────────────────────────────────────────────────────

  Future<void> _requestPermissionAndInit() async {
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      await _initCamera();
    } else {
      setState(() => _state = _ScanState.permission);
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    if (!mounted) return;
    if (cameras.isEmpty) {
      setState(() {
        _state = _ScanState.error;
        _errorMessage = 'No camera found on this device.';
      });
      return;
    }
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    _controller = CameraController(
      back,
      ResolutionPreset.high,
      enableAudio: false,
    );
    try {
      await _controller!.initialize();
      if (mounted) {
        setState(() => _state = _ScanState.scanning);
        _startAutoScan();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Camera failed to initialise: $e';
        });
      }
    }
  }

  Future<void> _setTorch(bool on) async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (!_torchSupported && on) return;
    try {
      await controller.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      if (mounted && _torchOn != on) {
        setState(() => _torchOn = on);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _torchOn = false;
          if (on) _torchSupported = false;
        });
      }
    }
  }

  Future<void> _toggleTorch() async {
    HapticService.select();
    await _setTorch(!_torchOn);
  }

  // ── Capture & Media Pick ───────────────────────────────────────────────────

  void _startAutoScan() {
    _autoScan?.cancel();
    _attempts = 0;
    _autoScan = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (!mounted ||
          _state != _ScanState.scanning ||
          _isCapturing ||
          _pickingMedia) {
        return;
      }
      _capture(auto: true);
    });
  }

  void _stopAutoScan() {
    _autoScan?.cancel();
    _autoScan = null;
  }

  void _resetBloom() {
    _bloomCtrl.stop();
    _bloomCtrl.value = 0.0;
    _bloomCardImage?.dispose();
    _bloomCardImage = null;
  }

  Future<void> _deleteQuiet(String? path) async {
    if (path == null) return;
    try {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> _capture({bool auto = false}) async {
    if (_isCapturing ||
        _pickingMedia ||
        _controller == null ||
        !_controller!.value.isInitialized) {
      return;
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    _isCapturing = true;
    if (!auto) {
      HapticService.impact();
      setState(() => _liveAura = 0.85);
    }

    String? rawShotPath;
    String? croppedPath;
    ui.Image? croppedImage;
    try {
      final xFile = await _controller!.takePicture();
      rawShotPath = xFile.path;

      // Isolate strictly the aligned passport photo page so Pass 2's bottom
      // 22% crop hits the actual MRZ lines instead of background clutter.
      final CroppedCardCapture? cropped = await cropCardFromCameraPhoto(
        sourcePath: rawShotPath,
        screenSize: screenSize,
        aspectRatio: _passportAspect,
        bleedFraction: 0.03,
        writeTempFile: true,
        tempPrefix: 'mrz_page',
      );
      if (!mounted) {
        cropped?.image.dispose();
        await _deleteQuiet(cropped?.tempPath);
        await _deleteQuiet(rawShotPath);
        return;
      }

      late final String readPath;
      if (cropped != null && cropped.tempPath != null) {
        croppedPath = cropped.tempPath;
        croppedImage = cropped.image;
        readPath = croppedPath!;
        unawaited(_deleteQuiet(rawShotPath));
        rawShotPath = null;
      } else {
        cropped?.image.dispose();
        readPath = rawShotPath;
        rawShotPath = null;
      }

      final result = await MrzScannerService.processImage(readPath);
      if (!mounted) {
        croppedImage?.dispose();
        await _deleteQuiet(croppedPath);
        return;
      }
      if (result != null) {
        _stopAutoScan();
        _capturedImagePath = readPath;
        await _finishWithMatch(
          result: result,
          imagePath: readPath,
          bloomImage: croppedImage,
          reduceMotion: reduceMotion,
        );
        croppedImage = null;
        croppedPath = null;
      } else if (auto) {
        croppedImage?.dispose();
        await _deleteQuiet(croppedPath);
        _attempts++;
        if (_attempts >= 8) {
          _stopAutoScan();
          setState(() {
            _state = _ScanState.error;
            _errorMessage =
                'Could not read the passport.\nLay it flat in good light, '
                'with the two lines of code at the bottom inside the frame.';
            _liveAura = 0.0;
          });
        }
      } else {
        croppedImage?.dispose();
        await _deleteQuiet(croppedPath);
        setState(() {
          _state = _ScanState.error;
          _errorMessage =
              'Could not detect passport data.\nEnsure the passport is flat, well-lit, and fully visible.';
          _liveAura = 0.0;
        });
      }
    } catch (_) {
      croppedImage?.dispose();
      await _deleteQuiet(rawShotPath);
      await _deleteQuiet(croppedPath);
      if (mounted && !auto) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Capture failed. Please try again.';
          _liveAura = 0.0;
        });
      }
    } finally {
      _isCapturing = false;
      if (mounted && _state == _ScanState.scanning && !auto) {
        setState(() => _liveAura = 0.0);
      }
    }
  }

  Future<void> _pickFromGallery() async {
    if (_isCapturing || _pickingMedia) return;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    _pickingMedia = true;
    setState(() {});

    String? tempCopy;
    try {
      _stopAutoScan();
      await _setTorch(false);
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (!mounted) return;
      if (picked == null) {
        if (_state == _ScanState.scanning) _startAutoScan();
        return;
      }

      _isCapturing = true;
      HapticService.impact();
      tempCopy = await copyPickedImageToTemp(picked.path, prefix: 'mrz_pick');
      final result = await MrzScannerService.processImage(tempCopy);
      if (!mounted) {
        await _deleteQuiet(tempCopy);
        return;
      }
      if (result != null) {
        _capturedImagePath = tempCopy;
        final Uint8List bytes = await File(tempCopy).readAsBytes();
        final ui.Image decoded = await decodeImageFromList(bytes);
        if (!mounted) {
          decoded.dispose();
          return;
        }
        await _finishWithMatch(
          result: result,
          imagePath: tempCopy,
          bloomImage: decoded,
          reduceMotion: reduceMotion,
        );
        tempCopy = null;
      } else {
        await _deleteQuiet(tempCopy);
        setState(() {
          _state = _ScanState.error;
          _errorMessage =
              'Could not find the passport code in that photo.\nMake sure both bottom lines are crisp and unobstructed.';
          _liveAura = 0.0;
        });
      }
    } catch (_) {
      await _deleteQuiet(tempCopy);
      if (mounted) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Could not read that photo. Try another one.';
          _liveAura = 0.0;
        });
      }
    } finally {
      _isCapturing = false;
      _pickingMedia = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _finishWithMatch({
    required MrzResult result,
    required String imagePath,
    required ui.Image? bloomImage,
    required bool reduceMotion,
  }) async {
    HapticService.success();
    await _setTorch(false);
    final MrzResult resolved = result.copyWith(
      capturedImagePath: _capturedImagePath ?? imagePath,
    );
    if (reduceMotion) {
      bloomImage?.dispose();
      if (mounted) Navigator.of(context).pop(resolved);
      return;
    }

    try {
      // Split-second prismatic recognition bloom right inside the passport window.
      if (bloomImage != null) {
        _bloomCardImage?.dispose();
        setState(() {
          _bloomCardImage = bloomImage;
          _liveAura = 1.0;
        });
        _bloomCtrl.value = 0.0;
        await _bloomCtrl.animateTo(
          0.48,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        );
        if (!mounted) return;
      }

      final bytes = await File(imagePath).readAsBytes();
      final ui.Image decoded = await decodeImageFromList(bytes);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      _resetBloom();
      _capturedImage?.dispose();
      _capturedImage = decoded;
      _capturedAspect = (decoded.width / decoded.height).clamp(0.65, 1.85);
      _verifiedResult = resolved;
      setState(() => _state = _ScanState.morphing);
    } catch (_) {
      _resetBloom();
      if (mounted) Navigator.of(context).pop(resolved);
    }
  }

  void _retake() {
    _resetBloom();
    setState(() {
      _state = _ScanState.scanning;
      _capturedImagePath = null;
      _errorMessage = '';
      _liveAura = 0.0;
    });
    if (_controller == null || !_controller!.value.isInitialized) {
      unawaited(_initCamera());
    } else {
      _startAutoScan();
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyleFor(brightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: switch (_state) {
          _ScanState.permission => _buildPermissionDenied(),
          _ScanState.scanning => _buildScanning(),
          _ScanState.morphing => _buildMorphing(context),
          _ScanState.error => _buildError(),
        },
      ),
    );
  }

  Widget _buildMorphing(BuildContext context) {
    final ui.Image? image = _capturedImage;
    final MrzResult? result = _verifiedResult;
    if (image == null || result == null) {
      return const ColoredBox(color: Colors.black);
    }
    final Brightness b = Theme.of(context).brightness;
    final Color bg = AppTheme.background(b);
    final Color ink = AppTheme.ink(b);
    final Color muted = ink.withValues(alpha: 0.56);

    return ScanMorphStage(
      controller: _morphController,
      startImmediately: true,
      sourceImage: image,
      documentAspectRatio: _capturedAspect,
      documentWidthFactor: _capturedAspect >= 1.1 ? 0.88 : 0.72,
      documentCornerRadius: 16,
      highlightBoxes: const <Rect>[Rect.fromLTRB(0.05, 0.74, 0.95, 0.92)],
      scanningStatusText: 'Securing passport details…',
      destinationBrightness: b,
      sourceDocument: RawImage(image: image, fit: BoxFit.cover),
      onSettled: () {
        if (mounted) Navigator.of(context).pop(result);
      },
      destinationBuilder: (BuildContext context, double _) {
        return ColoredBox(
          color: bg,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: AppTheme.success,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Passport details read',
                  style: AppFonts.ui(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Opening confirmation…',
                  style: AppFonts.ui(fontSize: 14, color: muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── SCANNING STATE ─────────────────────────────────────────────────────────

  Widget _buildScanning() {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final double safeTop = MediaQuery.paddingOf(context).top;
    final Rect pageRect = scannerGuideRect(
      screenSize,
      aspectRatio: _passportAspect,
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ScannerCameraView(controller: controller),
        const CustomPaint(
          painter: ScannerAlignmentScrim(aspectRatio: _passportAspect),
        ),
        AnimatedBuilder(
          animation: _bloomCtrl,
          builder: (BuildContext context, Widget? _) {
            return ScannerCardBloomOverlay(
              cardRect: pageRect,
              cornerRadius: 18.0,
              liveAura: _liveAura,
              bloomProgress: _bloomCtrl.value,
              cardImage: _bloomCardImage,
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ScannerTopBar(onBack: () => Navigator.of(context).pop()),
        ),
        Positioned(
          top: safeTop + 56,
          left: 28,
          right: 28,
          bottom: screenSize.height - pageRect.top + 22,
          child: const Align(
            alignment: Alignment.bottomCenter,
            child: ScannerInstructionHeader(
              title: 'Scan passport',
              subtitle: 'Position the photo page inside the frame.',
            ),
          ),
        ),
        Positioned(
          top: pageRect.bottom + 20,
          left: 28,
          right: 28,
          child: ScannerStatusPill(
            text: _isCapturing
                ? 'Reading passport…'
                : 'Looking for the MRZ strip',
            locked: _liveAura > 0.5,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ScannerActionDock(
            onCapture: () => _capture(auto: false),
            onPickMedia: _pickFromGallery,
            onToggleFlash: _toggleTorch,
            flashOn: _torchOn,
            flashAvailable: _torchSupported,
            busy: _isCapturing || _pickingMedia,
            secondaryLabel: 'Enter manually',
            onSecondaryTap: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }

  // ── ERROR STATE ────────────────────────────────────────────────────────────

  Widget _buildError() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: CupertinoIcons.xmark,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const Spacer(),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.danger.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                color: AppTheme.danger,
                size: 38,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Could not read passport',
              style: AppFonts.ui(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _errorMessage,
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 15,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 28),
            ScannerOutlineButton(
              label: 'Try again',
              primary: true,
              onTap: _retake,
            ),
            const SizedBox(height: 12),
            ScannerOutlineButton(
              label: 'Choose from Photos',
              onTap: _pickFromGallery,
            ),
            const SizedBox(height: 12),
            CupertinoButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Enter manually',
                style: AppFonts.ui(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.84),
                ),
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  // ── PERMISSION DENIED STATE ────────────────────────────────────────────────

  Widget _buildPermissionDenied() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: CupertinoIcons.xmark,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const Spacer(),
            Icon(
              CupertinoIcons.camera,
              color: Colors.white.withValues(alpha: 0.56),
              size: 56,
            ),
            const SizedBox(height: 22),
            Text(
              'Camera access needed',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Allow camera access to scan your passport, or pick a photo from your library.',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white.withValues(alpha: 0.64),
                fontSize: 15,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            ScannerOutlineButton(
              label: 'Open settings',
              primary: true,
              onTap: openAppSettings,
            ),
            const SizedBox(height: 12),
            ScannerOutlineButton(
              label: 'Choose from Photos',
              onTap: _pickFromGallery,
            ),
            const SizedBox(height: 12),
            CupertinoButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Enter manually',
                style: AppFonts.ui(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.84),
                ),
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}
