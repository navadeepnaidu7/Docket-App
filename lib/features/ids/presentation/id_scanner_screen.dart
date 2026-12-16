import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/scanning/live_frame_reader.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/validation/document_validators.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner_capture_button.dart';
import '../application/id_media_service.dart';
import '../application/id_scanner_service.dart';
import '../domain/id_document.dart';
import '../domain/id_scan_text.dart';
import 'cards/id_card_registry.dart';
import 'id_image_editor.dart';

enum _ScanState { permission, scanning, preparing, morphing, error }

class IdScannerScreen extends StatefulWidget {
  const IdScannerScreen({super.key, required this.type});

  final IdDocumentType type;

  @override
  State<IdScannerScreen> createState() => _IdScannerScreenState();
}

class _IdScannerScreenState extends State<IdScannerScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _isCapturing = false;
  _ScanState _state = _ScanState.scanning;
  String? _capturedImagePath;
  String _errorMessage = '';
  String _qrCodeData = '';
  final _importSession = IdImportSession();

  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _alignedImage;
  double _alignedAspectRatio = 1.586;
  List<Rect> _highlightBoxes = const <Rect>[];
  String _morphStatusText = '';
  int _morphRun = 0;

  /// Preview frames are read while the camera is up and pooled here. The
  /// shutter fires by itself once the number agrees across frames (or a
  /// signed Aadhaar QR is read), and the pooled fields back up whatever the
  /// final photo misreads.
  LiveFrameReader? _reader;
  late final IdScanConsensus _votes = IdScanConsensus(widget.type);
  Rect _region = const Rect.fromLTRB(0, 0, 1, 1);
  int _frames = 0;
  bool _locked = false;

  // Preview editable controllers
  late final TextEditingController _nameCtrl;
  late final TextEditingController _numberCtrl;
  late final TextEditingController _dobCtrl;
  late final TextEditingController _fatherCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _genderCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ScanMorphShaders.warmUp());

    _nameCtrl = TextEditingController();
    _numberCtrl = TextEditingController();
    _dobCtrl = TextEditingController();
    _fatherCtrl = TextEditingController();
    _addressCtrl = TextEditingController();
    _genderCtrl = TextEditingController();

    _requestPermissionAndInit();
  }

  @override
  void dispose() {
    _importSession.close();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_reader?.stop());
    _controller?.dispose();
    _alignedImage?.dispose();
    _morphController.dispose();
    _nameCtrl.dispose();
    _numberCtrl.dispose();
    _dobCtrl.dispose();
    _fatherCtrl.dispose();
    _addressCtrl.dispose();
    _genderCtrl.dispose();
    // IdScannerService owns app-lifetime ML Kit detectors. Closing them here
    // is what made the second scan of every app run fail.
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_reader?.stop());
      controller.pausePreview();
    } else if (state == AppLifecycleState.resumed) {
      controller.resumePreview();
      if (_state == _ScanState.scanning) unawaited(_reader?.start());
    }
  }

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
      imageFormatGroup: liveFrameFormat,
    );
    _reader = LiveFrameReader(controller: _controller!, onFrame: _readFrame);
    try {
      await _controller!.initialize();
      if (!mounted) return;
      setState(() => _state = _ScanState.scanning);
      await _reader!.start();
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Camera failed to initialise: $e';
        });
      }
    }
  }

  Future<void> _readFrame(LiveFrame frame) async {
    if (_state != _ScanState.scanning || _isCapturing) return;
    // QR decoding costs as much as OCR, and a QR does not change between
    // frames, so it is tried on every third frame until one is read.
    final readQr = !_votes.hasQrData && _frames++ % 3 == 0;
    final reading = await IdScannerService.readFrame(
      frame,
      widget.type,
      _region,
      readQr: readQr,
    );
    if (!mounted || reading == null || _isCapturing) return;
    _votes.add(reading.result);
    _votes.addQr(reading.qrCodeData);
    final ready = _votes.ready;
    if (ready != _locked) setState(() => _locked = ready);
    if (ready) unawaited(_capture());
  }

  Future<void> _resumeScanning() async {
    _votes.clear();
    _frames = 0;
    _alignedImage?.dispose();
    _alignedImage = null;
    _highlightBoxes = const <Rect>[];
    _morphStatusText = '';
    setState(() {
      _state = _ScanState.scanning;
      _locked = false;
    });
    try {
      await _controller?.resumePreview();
    } catch (_) {}
    await _reader?.start();
  }

  Future<void> _capture() async {
    if (_isCapturing ||
        _controller == null ||
        !_controller!.value.isInitialized) {
      return;
    }
    _isCapturing = true;
    HapticService.impact();
    setState(() => _state = _ScanState.preparing);
    try {
      await _reader?.stop();
      final xFile = await _controller!.takePicture();
      _capturedImagePath = xFile.path;
      final bytes = await normaliseIdImage(
        await File(xFile.path).readAsBytes(),
      );
      if (!mounted) return;
      final edited = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => IdImageEditor(bytes: bytes)),
      );
      if (!mounted) return;
      if (edited == null) {
        await _resumeScanning();
        return;
      }

      // Decode the user-confirmed aligned card image and immediately start the
      // cinematic scan sweep while OCR extracts fields in parallel.
      final ui.Image decoded = await decodeImageFromList(edited);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      final Size imageSize = Size(
        decoded.width.toDouble(),
        decoded.height.toDouble(),
      );
      _alignedImage?.dispose();
      _alignedImage = decoded;
      _alignedAspectRatio = (decoded.width / decoded.height).clamp(0.55, 1.85);
      _highlightBoxes = const <Rect>[];
      _morphStatusText = 'Reading ${_docLabel(widget.type)}…';
      _morphRun++;
      setState(() => _state = _ScanState.morphing);

      final working = await _importSession.workingImage(edited);
      final extraction = await IdScannerService.processImageWithHighlights(
        working.path,
        widget.type,
        imageSize: imageSize,
      );
      if (!mounted) return;
      final still = extraction.result;
      final live = _votes.result;
      // Settled frame votes outrank one photo; the photo fills the rest.
      final merged = still == null ? live : preferIdFields(live, still);
      final result = merged.isEmpty
          ? null
          : IdScannerService.finish(merged, merged.qrCodeData);
      if (result != null) {
        _qrCodeData = result.qrCodeData;
        _populateControllers(result);
        setState(() {
          _highlightBoxes = extraction.highlightBoxes;
          _morphStatusText = 'Securing details…';
        });
        _morphController.markExtractionReady();
      } else {
        setState(() {
          _state = _ScanState.error;
          _errorMessage =
              'Could not detect ${_docLabel(widget.type)} data.\nEnsure the card is flat, well-lit, and fully visible.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Capture failed. Please try again.';
        });
      }
    } finally {
      _isCapturing = false;
    }
  }

  void _populateControllers(IdScanResult r) {
    _nameCtrl.text = r.holderName;
    _numberCtrl.text = r.documentNumber;
    _dobCtrl.text = r.dateOfBirth;
    _fatherCtrl.text = r.fatherName;
    _addressCtrl.text = r.address;
    _genderCtrl.text = r.gender;
  }

  IdScanResult _buildResultFromControllers() => IdScanResult(
    type: widget.type,
    holderName: _nameCtrl.text,
    documentNumber: _numberCtrl.text,
    dateOfBirth: _dobCtrl.text,
    fatherName: _fatherCtrl.text,
    address: _addressCtrl.text,
    gender: _genderCtrl.text,
    capturedImagePath: _capturedImagePath ?? '',
    qrCodeData: _qrCodeData,
  );

  IdDocument _draftPreviewDocument() => IdDocument(
    id: 'scan_preview',
    type: widget.type,
    holderName: _nameCtrl.text.trim(),
    documentNumber: _numberCtrl.text.trim(),
    dateOfBirth: _dobCtrl.text.trim(),
    fatherName: _fatherCtrl.text.trim(),
    address: _addressCtrl.text.trim(),
    gender: _genderCtrl.text.trim(),
    qrImageBase64: _qrCodeData,
  );

  void _retake() {
    _capturedImagePath = null;
    _errorMessage = '';
    _qrCodeData = '';
    unawaited(_resumeScanning());
  }

  String _docLabel(IdDocumentType t) =>
      t == IdDocumentType.pan ? 'PAN Card' : 'Aadhaar Card';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: switch (_state) {
        _ScanState.permission => _buildPermissionDenied(),
        _ScanState.scanning => _buildScanning(),
        _ScanState.preparing => _buildPreparing(),
        _ScanState.morphing => _buildMorphAndReview(context),
        _ScanState.error => _buildError(),
      },
    );
  }

  Widget _buildScanning() {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    _region = cardGuideRegion(MediaQuery.sizeOf(context));
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        CameraPreview(_controller!),
        CustomPaint(
          painter: ScannerAlignmentScrim(
            aspectRatio: 1.586,
            locked: _locked,
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ScannerTopBar(
            title: 'Scan ${_docLabel(widget.type)}',
            onBack: () => Navigator.of(context).pop(),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ScannerStatusPill(
                    text: _locked
                        ? 'Card locked · Hold still'
                        : 'Align ${_docLabel(widget.type)} inside the window',
                    locked: _locked,
                  ),
                  const SizedBox(height: 26),
                  ScannerCaptureButton(onTap: _capture),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreparing() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 2,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Preparing image…',
            style: AppFonts.ui(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMorphAndReview(BuildContext context) {
    final Brightness destBrightness = Theme.of(context).brightness;
    final ui.Image? image = _alignedImage;
    return ScanMorphStage(
      key: ValueKey<int>(_morphRun),
      controller: _morphController,
      startImmediately: true,
      waitForExternalReady: true,
      sourceImage: image,
      documentAspectRatio: _alignedAspectRatio,
      documentWidthFactor: _alignedAspectRatio >= 1.1 ? 0.88 : 0.72,
      documentCornerRadius: 14,
      highlightBoxes: _highlightBoxes,
      scanningStatusText: _morphStatusText,
      destinationBrightness: destBrightness,
      sourceDocument: image == null
          ? const ColoredBox(color: Colors.black)
          : RawImage(image: image, fit: BoxFit.cover),
      destinationBuilder: (BuildContext context, double settleProgress) {
        return _buildReviewSurface(context, settleProgress);
      },
    );
  }

  Widget _buildReviewSurface(BuildContext context, double settleProgress) {
    final Brightness b = Theme.of(context).brightness;
    final bool isDark = b == Brightness.dark;
    final Color bg = AppTheme.background(b);
    final Color ink = AppTheme.ink(b);
    final Color primary = AppTheme.primaryOf(b);
    final Color onPrimary = isDark ? const Color(0xFF111113) : Colors.white;
    final Color ctaBg = Color.lerp(
      ink.withValues(alpha: isDark ? 0.14 : 0.10),
      primary,
      settleProgress,
    )!;
    final Color ctaFg = Color.lerp(
      ink.withValues(alpha: 0.44),
      onPrimary,
      settleProgress,
    )!;
    final bool isPan = widget.type == IdDocumentType.pan;

    return ColoredBox(
      color: bg,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: <Widget>[
                  ScannerGlassButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(),
                    dark: !isDark,
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: _retake,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: isDark ? 0.12 : 0.08),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                      ),
                      child: Text(
                        'Retake',
                        style: AppFonts.ui(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: <Widget>[
                  Text(
                    isPan ? 'Review PAN card' : 'Review Aadhaar card',
                    style: AppFonts.ui(
                      color: ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                  AspectRatio(
                    aspectRatio: 1.586,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                      child: IdCardRegistry.buildFront(_draftPreviewDocument()),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ScannerPreviewField(
                    label: 'Full Name',
                    controller: _nameCtrl,
                    icon: Icons.person_rounded,
                    onChanged: (_) => setState(() {}),
                  ),
                  ScannerPreviewField(
                    label: isPan ? 'PAN Number' : 'Aadhaar Number',
                    controller: _numberCtrl,
                    icon: Icons.badge_rounded,
                    onChanged: (_) => setState(() {}),
                  ),
                  ScannerPreviewField(
                    label: 'Date of Birth',
                    controller: _dobCtrl,
                    icon: Icons.cake_rounded,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (isPan)
                    ScannerPreviewField(
                      label: "Father's Name",
                      controller: _fatherCtrl,
                      icon: Icons.people_rounded,
                      onChanged: (_) => setState(() {}),
                    ),
                  if (!isPan) ...<Widget>[
                    ScannerPreviewField(
                      label: 'Gender',
                      controller: _genderCtrl,
                      icon: Icons.person_outline_rounded,
                      onChanged: (_) => setState(() {}),
                    ),
                    ScannerPreviewField(
                      label: 'Address',
                      controller: _addressCtrl,
                      icon: Icons.location_on_rounded,
                      maxLines: 3,
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: GestureDetector(
                onTap: _confirmAndUse,
                child: Container(
                  height: AppTheme.controlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ctaBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusButton),
                  ),
                  child: Text(
                    'Confirm & use',
                    style: AppFonts.ui(
                      color: ctaFg,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmAndUse() {
    final result = _buildResultFromControllers();
    final typeForVal = widget.type == IdDocumentType.pan
        ? IdDocumentTypeForValidation.pan
        : IdDocumentTypeForValidation.aadhaar;

    final err = DocumentValidators.validateIdForSave(
      dateOfBirth: result.dateOfBirth,
      documentNumber: result.documentNumber,
      type: typeForVal,
    );
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: <Widget>[
              const Icon(Icons.warning_rounded, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(child: Text(err)),
            ],
          ),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusInput),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }
    Navigator.of(context).pop(result);
  }

  Widget _buildError() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: Icons.close_rounded,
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
              'Could not read card',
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
              label: 'Enter manually',
              onTap: () => Navigator.of(context).pop(),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionDenied() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: Icons.close_rounded,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const Spacer(),
            Icon(
              Icons.camera_alt_outlined,
              color: Colors.white.withValues(alpha: 0.56),
              size: 56,
            ),
            const SizedBox(height: 22),
            Text(
              'Camera access needed',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Allow camera access to scan your ${_docLabel(widget.type)}.',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 15,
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
              label: 'Enter manually',
              onTap: () => Navigator.of(context).pop(),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}
