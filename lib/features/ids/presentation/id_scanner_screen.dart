import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/scanning/live_frame_reader.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/validation/document_validators.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_camera.dart';
import '../../../shared/widgets/scanner/scanner_capture.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner/scanner_message_view.dart';
import '../application/id_media_service.dart';
import '../application/id_scanner_service.dart';
import '../domain/id_document.dart';
import '../domain/id_scan_text.dart';
import 'cards/id_card_registry.dart';
import 'id_image_editor.dart';

class IdScannerScreen extends StatefulWidget {
  const IdScannerScreen({super.key, required this.type});

  final IdDocumentType type;

  @override
  State<IdScannerScreen> createState() => _IdScannerScreenState();
}

class _IdScannerScreenState extends State<IdScannerScreen>
    with
        WidgetsBindingObserver,
        SingleTickerProviderStateMixin,
        ScannerCamera<IdScannerScreen>,
        ScannerCapture<IdScannerScreen> {
  String? _capturedImagePath;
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
  int _frames = 0;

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
    _nameCtrl = TextEditingController();
    _numberCtrl = TextEditingController();
    _dobCtrl = TextEditingController();
    _fatherCtrl = TextEditingController();
    _addressCtrl = TextEditingController();
    _genderCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _importSession.close();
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
  double get guideAspect => 1.586;

  @override
  ImageFormatGroup get frameFormat => liveFrameFormat;

  @override
  void onCameraCreated(CameraController camera) =>
      _reader = LiveFrameReader(controller: camera, onFrame: _readFrame);

  @override
  Future<void> startReading() async => _reader?.start();

  @override
  Future<void> stopReading() async => _reader?.stop();

  Future<void> _readFrame(LiveFrame frame) async {
    if (phase != ScanPhase.scanning || capturing || pickingMedia) return;
    // QR decoding costs as much as OCR, and a QR does not change between
    // frames, so it is tried on every third frame until one is read.
    final readQr = !_votes.hasQrData && _frames++ % 3 == 0;
    final reading = await IdScannerService.readFrame(
      frame,
      widget.type,
      guideRegion,
      readQr: readQr,
    );
    if (!mounted || reading == null || capturing || pickingMedia) return;
    _votes.add(reading.result);
    _votes.addQr(reading.qrCodeData);
    final bool hasSignal =
        !reading.result.isEmpty || reading.qrCodeData.isNotEmpty;
    final ready = _votes.ready;
    showReading(ready: ready, hasSignal: hasSignal);
    if (ready) unawaited(_capture());
  }

  Future<void> _resumeScanning() async {
    _votes.clear();
    _frames = 0;
    resetBloom();
    _alignedImage?.dispose();
    _alignedImage = null;
    _highlightBoxes = const <Rect>[];
    _morphStatusText = '';
    setState(() {
      phase = ScanPhase.scanning;
      locked = false;
      liveAura = 0.0;
    });
    try {
      await camera?.resumePreview();
    } catch (_) {}
    await startReading();
  }

  /// Captures from the live camera, isolates strictly the aligned card out of
  /// the full photo, plays the split-second prismatic recognition bloom right
  /// inside the card window, and hands straight into the Cinematic scan-and-
  /// portal morph.
  Future<void> _capture() async {
    if (capturing || pickingMedia || !cameraReady) return;
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    capturing = true;
    HapticService.impact();
    setState(() {
      locked = true;
      liveAura = 1.0;
    });

    String? shotPath;
    try {
      await stopReading();
      final ScannerShot? shot = await takeAlignedShot(
        screenSize: screenSize,
        bleedFraction: 0.03,
        tempPrefix: 'id_scan_card',
      );
      if (shot == null) return;
      shotPath = shot.path;
      final Uint8List cardBytes =
          shot.pngBytes ??
          await normaliseIdImage(await File(shot.path).readAsBytes());
      final ui.Image cardImage =
          shot.image ?? await decodeImageFromList(cardBytes);
      _capturedImagePath = shotPath;
      shotPath = null;

      // Split-second prismatic recognition bloom covering the isolated card.
      if (!reduceMotion) {
        HapticService.select();
        await playBloom(cardImage);
        if (!mounted) return;
      }

      await setTorch(false);
      if (!mounted) {
        if (reduceMotion) cardImage.dispose();
        return;
      }
      // The morph keeps the pixels already decoded for the bloom, which
      // disposes its own handle.
      final ui.Image morphImage = reduceMotion ? cardImage : cardImage.clone();
      resetBloom();
      await _startMorphAndExtract(bytes: cardBytes, decoded: morphImage);
    } catch (_) {
      await deleteScanFile(shotPath);
      if (mounted) failScan('Capture failed. Please try again.');
    } finally {
      capturing = false;
    }
  }

  /// Left dock Media action: pick a photo from the library, let the user align
  /// its corners if unaligned, then run the same Cinematic scan-and-portal
  /// morph into review.
  Future<void> _pickFromGallery() async {
    if (capturing || pickingMedia) return;
    pickingMedia = true;
    setState(() {});

    String? tempCopy;
    try {
      tempCopy = await pickPhotoCopy('id_pick_orig', impact: false);
      if (tempCopy == null) return;
      final Uint8List normalised = await normaliseIdImage(
        await File(tempCopy).readAsBytes(),
      );
      if (!mounted) {
        await deleteScanFile(tempCopy);
        return;
      }
      final Uint8List? edited = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute<Uint8List>(
          builder: (_) => IdImageEditor(bytes: normalised),
        ),
      );
      if (!mounted) {
        await deleteScanFile(tempCopy);
        return;
      }
      if (edited == null) {
        await deleteScanFile(tempCopy);
        await _resumeScanning();
        return;
      }

      _capturedImagePath = tempCopy;
      tempCopy = null;
      final ui.Image decoded = await decodeImageFromList(edited);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      await _startMorphAndExtract(bytes: edited, decoded: decoded);
    } catch (_) {
      await deleteScanFile(tempCopy);
      if (mounted) {
        failScan('Could not open that photo. Please try another image.');
      }
    } finally {
      capturing = false;
      pickingMedia = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _startMorphAndExtract({
    required Uint8List bytes,
    required ui.Image decoded,
  }) async {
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
    setState(() => phase = ScanPhase.morphing);

    final working = await _importSession.workingImage(bytes);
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
      failScan(
        'Could not detect ${_docLabel(widget.type)} data.\nEnsure the card is flat, well-lit, and fully visible.',
      );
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
    unawaited(deleteScanFile(_capturedImagePath));
    _capturedImagePath = null;
    errorMessage = '';
    _qrCodeData = '';
    unawaited(_resumeScanning());
  }

  String _docLabel(IdDocumentType t) =>
      t == IdDocumentType.pan ? 'PAN card' : 'Aadhaar card';

  @override
  Widget build(BuildContext context) {
    final Brightness statusBarBrightness = phase == ScanPhase.morphing
        ? Theme.of(context).brightness
        : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyleFor(brightness: statusBarBrightness),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: switch (phase) {
          ScanPhase.permission => _buildPermissionDenied(),
          ScanPhase.scanning => _buildScanning(),
          ScanPhase.morphing => _buildMorphAndReview(context),
          ScanPhase.error => _buildError(),
        },
      ),
    );
  }

  Widget _buildScanning() => buildViewfinder(
    title: 'Scan ${_docLabel(widget.type)}',
    subtitle: 'Position the front inside the frame.',
    status: capturing
        ? 'Reading ${_docLabel(widget.type)}…'
        : locked
        ? 'Hold still'
        : 'Reads automatically when steady',
    statusLocked: locked || capturing,
    onBack: _close,
    onCapture: _capture,
    onPickMedia: _pickFromGallery,
  );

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
      documentCornerRadius: 16,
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
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
              child: Row(
                children: <Widget>[
                  ScannerGlassButton(
                    icon: CupertinoIcons.xmark,
                    onTap: _close,
                    dark: !isDark,
                  ),
                  const Spacer(),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: const Size(44, 40),
                    onPressed: _retake,
                    child: Text(
                      'Retake',
                      style: AppFonts.ui(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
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

  Widget _buildError() => ScannerErrorView(
    title: 'Could not read card',
    message: errorMessage,
    onClose: _close,
    onRetry: _retake,
    onPickMedia: _pickFromGallery,
  );

  Widget _buildPermissionDenied() => ScannerPermissionView(
    message:
        'Allow camera access to scan your ${_docLabel(widget.type)}, or pick a photo from your library.',
    onClose: _close,
    onPickMedia: _pickFromGallery,
    onManual: _close,
  );

  void _close() => Navigator.of(context).pop();
}
