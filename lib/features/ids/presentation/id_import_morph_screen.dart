import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../application/id_scanner_service.dart';
import '../domain/id_document.dart';
import 'cards/id_card_registry.dart';

/// Full-screen cinematic scan-and-portal-morph stage for gallery/PDF ID
/// imports. Runs [extract] in parallel with the scan beam and morphs into a
/// clean Docket card preview before returning the extracted [IdScanResult].
class IdImportMorphScreen extends StatefulWidget {
  const IdImportMorphScreen({
    super.key,
    required this.type,
    required this.imageBytes,
    required this.extract,
  });

  final IdDocumentType type;
  final Uint8List imageBytes;
  final Future<IdScanExtraction> Function(Size imageSize) extract;

  @override
  State<IdImportMorphScreen> createState() => _IdImportMorphScreenState();
}

class _IdImportMorphScreenState extends State<IdImportMorphScreen> {
  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _decodedImage;
  double _aspectRatio = 1.586;
  List<Rect> _highlightBoxes = const <Rect>[];
  IdScanResult? _result;
  String _statusText = 'Reading document…';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    _morphController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await ScanMorphShaders.warmUp();
      final ui.Image decoded = await decodeImageFromList(widget.imageBytes);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      final Size size = Size(
        decoded.width.toDouble(),
        decoded.height.toDouble(),
      );
      setState(() {
        _decodedImage = decoded;
        _aspectRatio = (decoded.width / decoded.height).clamp(0.55, 1.85);
        _ready = true;
      });

      final IdScanExtraction extraction = await widget.extract(size);
      if (!mounted) return;
      setState(() {
        _result = extraction.result;
        _highlightBoxes = extraction.highlightBoxes;
        _statusText = 'Securing details…';
      });
      _morphController.markExtractionReady();
    } catch (_) {
      if (mounted) Navigator.of(context).pop<IdScanResult?>(null);
    }
  }

  IdDocument _previewDocument() {
    final IdScanResult? r = _result;
    return IdDocument(
      id: 'import_preview',
      type: widget.type,
      holderName: r?.holderName ?? '',
      documentNumber: r?.documentNumber ?? '',
      dateOfBirth: r?.dateOfBirth ?? '',
      fatherName: r?.fatherName ?? '',
      address: r?.address ?? '',
      gender: r?.gender ?? '',
      qrImageBase64: r?.qrCodeData ?? '',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui.Image? image = _decodedImage;
    if (!_ready || image == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    final Brightness b = Theme.of(context).brightness;
    return PopScope(
      canPop: _morphController.phase == ScanMorphPhase.settled,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ScanMorphStage(
          controller: _morphController,
          startImmediately: true,
          waitForExternalReady: true,
          sourceImage: image,
          documentAspectRatio: _aspectRatio,
          documentWidthFactor: _aspectRatio >= 1.1 ? 0.88 : 0.70,
          documentCornerRadius: 14,
          highlightBoxes: _highlightBoxes,
          scanningStatusText: _statusText,
          destinationBrightness: b,
          sourceDocument: RawImage(image: image, fit: BoxFit.cover),
          destinationBuilder: (BuildContext context, double settleProgress) {
            return _buildResultSurface(context, settleProgress);
          },
        ),
      ),
    );
  }

  Widget _buildResultSurface(BuildContext context, double settleProgress) {
    final Brightness b = Theme.of(context).brightness;
    final bool isDark = b == Brightness.dark;
    final Color bg = AppTheme.background(b);
    final Color surface = AppTheme.surface(b);
    final Color ink = AppTheme.ink(b);
    final Color muted = ink.withValues(alpha: 0.56);
    final Color divider = ink.withValues(alpha: isDark ? 0.08 : 0.07);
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
    final IdDocument doc = _previewDocument();
    final bool hasFields =
        doc.holderName.isNotEmpty || doc.documentNumber.isNotEmpty;

    return ColoredBox(
      color: bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  ScannerGlassButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(_result),
                    dark: !isDark,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                hasFields
                    ? (isPan ? 'PAN card ready' : 'Aadhaar ready')
                    : 'Copy attached',
                style: AppFonts.ui(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      AspectRatio(
                        aspectRatio: 1.586,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusCard,
                          ),
                          child: IdCardRegistry.buildFront(doc),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusCard,
                          ),
                          border: Border.all(color: divider),
                        ),
                        child: hasFields
                            ? Column(
                                children: <Widget>[
                                  if (doc.holderName.isNotEmpty)
                                    _row(
                                      'Holder name',
                                      doc.holderName,
                                      ink,
                                      muted,
                                    ),
                                  if (doc.holderName.isNotEmpty &&
                                      doc.documentNumber.isNotEmpty)
                                    Divider(color: divider, height: 22),
                                  if (doc.documentNumber.isNotEmpty)
                                    _row(
                                      isPan ? 'PAN number' : 'Aadhaar number',
                                      doc.documentNumber,
                                      ink,
                                      muted,
                                    ),
                                  if (doc.dateOfBirth.isNotEmpty) ...<Widget>[
                                    Divider(color: divider, height: 22),
                                    _row(
                                      'Date of birth',
                                      doc.dateOfBirth,
                                      ink,
                                      muted,
                                    ),
                                  ],
                                ],
                              )
                            : Text(
                                'Your copy is ready. Fill in or check the details on the next screen.',
                                style: AppFonts.ui(
                                  fontSize: 14,
                                  color: muted,
                                  height: 1.45,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(_result),
                child: Container(
                  height: AppTheme.controlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ctaBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusButton),
                  ),
                  child: Text(
                    'Continue',
                    style: AppFonts.ui(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: ctaFg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color ink, Color muted) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: AppFonts.ui(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: muted,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: AppFonts.ui(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: ink,
              fontFeatures: AppFonts.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
