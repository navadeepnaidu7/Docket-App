import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_theme.dart';
import '../ids/domain/id_document.dart';
import '../ids/presentation/cards/id_card_registry.dart';
import '../tickets/data/mock_pass_fixtures.dart';
import '../tickets/presentation/train/train_ticket_face.dart';

enum ScanPreviewScenario { trainPass, panId, aadhaarId, realPhoto }

enum RealPhotoFrameMode {
  card('Card frame (1.586:1)'),
  autoFit('Auto-fit photo');

  const RealPhotoFrameMode(this.label);

  final String label;
}

class PickedPreviewPhoto {
  const PickedPreviewPhoto({
    required this.path,
    required this.fileName,
    required this.width,
    required this.height,
    required this.bytesLength,
  });

  final String path;
  final String fileName;
  final int width;
  final int height;
  final int bytesLength;

  double get naturalAspectRatio =>
      height > 0 ? (width / height).clamp(0.54, 1.85) : 1.586;

  String get sizeLabel {
    if (bytesLength >= 1024 * 1024) {
      return '${(bytesLength / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytesLength / 1024).round()} KB';
  }
}

class ScanScenarioSpec {
  const ScanScenarioSpec({
    required this.scenario,
    required this.label,
    required this.viewfinderTitle,
    required this.viewfinderBadge,
    required this.scanningStatusText,
    required this.documentAspectRatio,
    required this.documentWidthFactor,
    required this.documentCornerRadius,
    required this.highlightBoxes,
  });

  final ScanPreviewScenario scenario;
  final String label;
  final String viewfinderTitle;
  final String viewfinderBadge;
  final String scanningStatusText;
  final double documentAspectRatio;
  final double documentWidthFactor;
  final double documentCornerRadius;
  final List<Rect> highlightBoxes;

  static ScanScenarioSpec of(
    ScanPreviewScenario scenario, {
    PickedPreviewPhoto? photo,
    RealPhotoFrameMode frameMode = RealPhotoFrameMode.card,
  }) {
    return switch (scenario) {
      ScanPreviewScenario.trainPass => const ScanScenarioSpec(
        scenario: ScanPreviewScenario.trainPass,
        label: 'Train Pass',
        viewfinderTitle: 'Scan ticket',
        viewfinderBadge: 'Ticket detected',
        scanningStatusText: 'Extracting pass on server...',
        documentAspectRatio: 0.66,
        documentWidthFactor: 0.68,
        documentCornerRadius: 6,
        // Exact fractional boxes matching _MockTrainTicketSheet layout.
        highlightBoxes: <Rect>[
          Rect.fromLTRB(0.08, 0.085, 0.92, 0.145), // IRCTC E-TICKET header
          Rect.fromLTRB(0.08, 0.215, 0.56, 0.265), // PNR 1234567890
          Rect.fromLTRB(0.62, 0.215, 0.92, 0.265), // 12932
          Rect.fromLTRB(0.08, 0.345, 0.92, 0.425), // HYB -> BLR
          Rect.fromLTRB(0.62, 0.545, 0.92, 0.595), // B2 / 32
        ],
      ),
      ScanPreviewScenario.panId => const ScanScenarioSpec(
        scenario: ScanPreviewScenario.panId,
        label: 'PAN ID',
        viewfinderTitle: 'Scan PAN card',
        viewfinderBadge: 'PAN card detected',
        scanningStatusText: 'Reading PAN fields...',
        documentAspectRatio: 1.586,
        documentWidthFactor: 0.88,
        documentCornerRadius: 14,
        // Exact fractional boxes matching _MockPanCardDocument layout.
        highlightBoxes: <Rect>[
          Rect.fromLTRB(0.07, 0.35, 0.58, 0.48), // ABCDE1234F
          Rect.fromLTRB(0.07, 0.56, 0.63, 0.66), // NAVADEEP NAIDU
          Rect.fromLTRB(0.07, 0.72, 0.58, 0.81), // RAMESH NAIDU
          Rect.fromLTRB(0.07, 0.85, 0.38, 0.93), // 14/08/1998
        ],
      ),
      ScanPreviewScenario.aadhaarId => const ScanScenarioSpec(
        scenario: ScanPreviewScenario.aadhaarId,
        label: 'Aadhaar ID',
        viewfinderTitle: 'Scan Aadhaar',
        viewfinderBadge: 'Aadhaar detected',
        scanningStatusText: 'Reading Aadhaar fields...',
        documentAspectRatio: 1.586,
        documentWidthFactor: 0.88,
        documentCornerRadius: 14,
        // Exact fractional boxes matching _MockAadhaarCardDocument layout.
        highlightBoxes: <Rect>[
          Rect.fromLTRB(0.32, 0.31, 0.72, 0.42), // Navadeep Naidu
          Rect.fromLTRB(0.32, 0.46, 0.66, 0.55), // DOB: 14/08/1998
          Rect.fromLTRB(0.32, 0.57, 0.52, 0.65), // MALE
          Rect.fromLTRB(0.22, 0.77, 0.78, 0.90), // 4821 9034 7712
        ],
      ),
      ScanPreviewScenario.realPhoto => ScanScenarioSpec(
        scenario: ScanPreviewScenario.realPhoto,
        label: 'Your Photo',
        viewfinderTitle: frameMode == RealPhotoFrameMode.card
            ? 'Align card'
            : 'Align document',
        viewfinderBadge: photo == null
            ? 'Tap Photo to load an image'
            : frameMode == RealPhotoFrameMode.card
            ? 'Drag & pinch to align inside frame'
            : 'Aligned to photo (${photo.width}x${photo.height})',
        scanningStatusText: 'Reading aligned image...',
        documentAspectRatio: frameMode == RealPhotoFrameMode.card
            ? 1.586
            : (photo?.naturalAspectRatio ?? 0.72),
        documentWidthFactor: frameMode == RealPhotoFrameMode.card
            ? 0.88
            : ((photo?.naturalAspectRatio ?? 0.72) >= 1.1 ? 0.88 : 0.72),
        documentCornerRadius: frameMode == RealPhotoFrameMode.card ? 14 : 10,
        // Real arbitrary photos have no hardcoded OCR rects yet; keep the scan
        // lift + prism beam pure without misaligned boxes.
        highlightBoxes: const <Rect>[],
      ),
    };
  }
}

final IdDocument samplePanDocument = IdDocument(
  id: 'preview_pan_1',
  type: IdDocumentType.pan,
  holderName: 'NAVADEEP NAIDU',
  documentNumber: 'ABCDE1234F',
  dateOfBirth: '14/08/1998',
  fatherName: 'RAMESH NAIDU',
);

final IdDocument sampleAadhaarDocument = IdDocument(
  id: 'preview_aadhaar_1',
  type: IdDocumentType.aadhaar,
  holderName: 'Navadeep Naidu',
  documentNumber: '4821 9034 7712',
  dateOfBirth: '14/08/1998',
  gender: 'Male',
  address: 'H.No 14-2, Jubilee Hills, Hyderabad, Telangana 500033',
);

/// Builds the mock or user-aligned source document for [scenario].
Widget buildPreviewSourceDocument(
  ScanPreviewScenario scenario, {
  PickedPreviewPhoto? photo,
  RealPhotoFrameMode frameMode = RealPhotoFrameMode.card,
  TransformationController? alignmentController,
  VoidCallback? onPickPhoto,
}) {
  return switch (scenario) {
    ScanPreviewScenario.trainPass => const _MockTrainTicketSheet(),
    ScanPreviewScenario.panId => const _MockPanCardDocument(),
    ScanPreviewScenario.aadhaarId => const _MockAadhaarCardDocument(),
    ScanPreviewScenario.realPhoto => _AlignedRealPhotoSource(
      photo: photo,
      frameMode: frameMode,
      alignmentController: alignmentController,
      onPickPhoto: onPickPhoto,
    ),
  };
}

/// Builds the real Docket destination surface revealed through the portal.
Widget buildPreviewDestination({
  required BuildContext context,
  required ScanPreviewScenario scenario,
  required Brightness brightness,
  required double settleProgress,
  required VoidCallback onRetake,
  required VoidCallback onPrimaryAction,
  PickedPreviewPhoto? photo,
  RealPhotoFrameMode frameMode = RealPhotoFrameMode.card,
  TransformationController? alignmentController,
  Widget? headerTrailingExtra,
}) {
  return switch (scenario) {
    ScanPreviewScenario.trainPass => _TrainPassDestination(
      brightness: brightness,
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
    ),
    ScanPreviewScenario.panId => _IdReviewDestination(
      document: samplePanDocument,
      title: 'New PAN card',
      ctaLabel: 'Save PAN card',
      brightness: brightness,
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
    ),
    ScanPreviewScenario.aadhaarId => _IdReviewDestination(
      document: sampleAadhaarDocument,
      title: 'New Aadhaar card',
      ctaLabel: 'Save Aadhaar card',
      brightness: brightness,
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
    ),
    ScanPreviewScenario.realPhoto => _RealPhotoDestination(
      photo: photo,
      frameMode: frameMode,
      alignmentController: alignmentController,
      brightness: brightness,
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
    ),
  };
}

// ---------------------------------------------------------------------------
// Source mock documents (laid out with exact fractional geometry for OCR boxes)
// ---------------------------------------------------------------------------

class _MockTrainTicketSheet extends StatelessWidget {
  const _MockTrainTicketSheet();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth;
        final double h = c.maxHeight;
        final double s = w / 260.0;

        TextStyle mono(double size, {FontWeight weight = FontWeight.w500}) =>
            GoogleFonts.robotoMono(
              fontSize: size * s,
              fontWeight: weight.value > 700 ? FontWeight.w700 : weight,
              color: const Color(0xFF17171A),
              height: 1.2,
              letterSpacing: 0.15 * s,
            );

        return Container(
          color: const Color(0xFFECEAE4),
          child: Stack(
            children: <Widget>[
              // Subtle paper grain tint.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        const Color(0xFFF3F1EB),
                        const Color(0xFFEAE7DF),
                        const Color(0xFFE3E0D8),
                      ],
                    ),
                  ),
                ),
              ),

              // Box 0: Header banner (0.08..0.92, 0.085..0.145)
              Positioned(
                left: w * 0.09,
                right: w * 0.09,
                top: h * 0.092,
                child: Center(
                  child: Text(
                    'IRCTC E-TICKET',
                    style: mono(
                      14.5,
                      weight: FontWeight.w700,
                    ).copyWith(letterSpacing: 1.5 * s),
                  ),
                ),
              ),
              Positioned(
                left: w * 0.09,
                right: w * 0.09,
                top: h * 0.148,
                child: Center(
                  child: Text(
                    'Electronic Reservation Slip • South Central',
                    style: mono(7.2).copyWith(color: const Color(0xFF55555C)),
                  ),
                ),
              ),

              // Divider
              Positioned(
                left: w * 0.08,
                right: w * 0.08,
                top: h * 0.188,
                child: Container(height: 1, color: const Color(0xFFB5B2AA)),
              ),

              // Box 1 & 2: PNR & Train number (0.215..0.265)
              Positioned(
                left: w * 0.095,
                top: h * 0.200,
                child: Text(
                  'PNR NUMBER',
                  style: mono(6.4).copyWith(color: const Color(0xFF606068)),
                ),
              ),
              Positioned(
                left: w * 0.095,
                top: h * 0.224,
                child: Text(
                  '1234567890',
                  style: mono(11.5, weight: FontWeight.w700),
                ),
              ),
              Positioned(
                right: w * 0.095,
                top: h * 0.200,
                child: Text(
                  'TRAIN NO',
                  style: mono(6.4).copyWith(color: const Color(0xFF606068)),
                ),
              ),
              Positioned(
                right: w * 0.095,
                top: h * 0.224,
                child: Text(
                  '12932',
                  style: mono(11.5, weight: FontWeight.w700),
                ),
              ),

              Positioned(
                left: w * 0.095,
                top: h * 0.278,
                child: Text(
                  'RAJDHANI EXPRESS • AC 2 TIER (2A)',
                  style: mono(8.0, weight: FontWeight.w600),
                ),
              ),

              // Box 3: Route band (0.345..0.425)
              Positioned(
                left: w * 0.095,
                right: w * 0.095,
                top: h * 0.356,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('HYB', style: mono(15.5, weight: FontWeight.w700)),
                        Text('07:10 AM', style: mono(7.5)),
                      ],
                    ),
                    Text(
                      '-------->',
                      style: mono(9.5, weight: FontWeight.w600),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text('BLR', style: mono(15.5, weight: FontWeight.w700)),
                        Text('02:40 PM', style: mono(7.5)),
                      ],
                    ),
                  ],
                ),
              ),

              Positioned(
                left: w * 0.08,
                right: w * 0.08,
                top: h * 0.465,
                child: Container(height: 1, color: const Color(0xFFB5B2AA)),
              ),

              // Passenger rows
              Positioned(
                left: w * 0.095,
                right: w * 0.095,
                top: h * 0.492,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'PASSENGER DETAILS',
                      style: mono(
                        6.8,
                        weight: FontWeight.w700,
                      ).copyWith(color: const Color(0xFF55555C)),
                    ),
                    SizedBox(height: h * 0.025),
                    _ticketLine(
                      '1. Navadeep Naidu',
                      'B2 / 32',
                      mono(8.4, weight: FontWeight.w600),
                    ),
                    SizedBox(height: h * 0.018),
                    _ticketLine('2. Ananya Rao', 'B2 / 33', mono(8.4)),
                    SizedBox(height: h * 0.018),
                    _ticketLine('3. Vikram Rao', 'B2 / 34', mono(8.4)),
                  ],
                ),
              ),

              Positioned(
                left: w * 0.08,
                right: w * 0.08,
                top: h * 0.695,
                child: Container(height: 1, color: const Color(0xFFB5B2AA)),
              ),

              Positioned(
                left: w * 0.095,
                right: w * 0.095,
                top: h * 0.720,
                child: _ticketLine(
                  'TOTAL FARE',
                  'INR 4,890.00',
                  mono(8.4, weight: FontWeight.w700),
                ),
              ),

              // Barcode footer
              Positioned(
                left: w * 0.14,
                right: w * 0.14,
                top: h * 0.805,
                height: h * 0.105,
                child: CustomPaint(painter: const _BarcodePainter()),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: h * 0.922,
                child: Center(
                  child: Text(
                    'IRCTC-1234567890-HYB-BLR',
                    style: mono(6.8).copyWith(color: const Color(0xFF4A4A50)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _ticketLine(String left, String right, TextStyle style) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Flexible(
          child: Text(
            left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        const SizedBox(width: 6),
        Text(right, style: style),
      ],
    );
  }
}

class _MockPanCardDocument extends StatelessWidget {
  const _MockPanCardDocument();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth;
        final double h = c.maxHeight;
        final double s = w / 340.0;

        TextStyle labelStyle = AppFonts.ui(
          fontSize: 7.2 * s,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF28557A),
          letterSpacing: 0.3 * s,
        );
        TextStyle valueStyle = AppFonts.ui(
          fontSize: 12.0 * s,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF14181F),
          letterSpacing: 0.3 * s,
        );

        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color(0xFFCDE5F7),
                Color(0xFFE4F0FA),
                Color(0xFFD6E6F5),
              ],
            ),
          ),
          child: Stack(
            children: <Widget>[
              // Subtle guilloche diagonal sheen.
              Positioned(
                right: -w * 0.15,
                top: -h * 0.15,
                child: Container(
                  width: w * 0.65,
                  height: w * 0.65,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF8EC2EC).withValues(alpha: 0.24),
                  ),
                ),
              ),
              // Header bar
              Positioned(
                left: w * 0.06,
                right: w * 0.06,
                top: h * 0.08,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'INCOME TAX DEPARTMENT',
                          style: AppFonts.ui(
                            fontSize: 9.5 * s,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF163B5B),
                            letterSpacing: 0.5 * s,
                          ),
                        ),
                        Text(
                          'GOVT. OF INDIA',
                          style: AppFonts.ui(
                            fontSize: 8.0 * s,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF29567A),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 7 * s,
                        vertical: 3 * s,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xFF1E4C72),
                          width: 1,
                        ),
                        borderRadius: BorderRadius.circular(4 * s),
                      ),
                      child: Text(
                        'e-PAN',
                        style: AppFonts.ui(
                          fontSize: 7.5 * s,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E4C72),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // PAN Number (Box 0: 0.07..0.58, 0.35..0.48)
              Positioned(
                left: w * 0.08,
                top: h * 0.28,
                child: Text('Permanent Account Number Card', style: labelStyle),
              ),
              Positioned(
                left: w * 0.08,
                top: h * 0.37,
                child: Text(
                  'ABCDE1234F',
                  style: GoogleFonts.robotoMono(
                    fontSize: 15.0 * s,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F141A),
                    letterSpacing: 1.0 * s,
                  ),
                ),
              ),

              // Holder Name (Box 1: 0.07..0.63, 0.56..0.66)
              Positioned(
                left: w * 0.08,
                top: h * 0.505,
                child: Text('Name', style: labelStyle),
              ),
              Positioned(
                left: w * 0.08,
                top: h * 0.57,
                child: Text('NAVADEEP NAIDU', style: valueStyle),
              ),

              // Father's Name (Box 2: 0.07..0.58, 0.72..0.81)
              Positioned(
                left: w * 0.08,
                top: h * 0.67,
                child: Text("Father's Name", style: labelStyle),
              ),
              Positioned(
                left: w * 0.08,
                top: h * 0.73,
                child: Text(
                  'RAMESH NAIDU',
                  style: valueStyle.copyWith(fontSize: 11.2 * s),
                ),
              ),

              // DOB (Box 3: 0.07..0.38, 0.85..0.93)
              Positioned(
                left: w * 0.08,
                top: h * 0.86,
                child: Text(
                  '14/08/1998',
                  style: GoogleFonts.robotoMono(
                    fontSize: 10.5 * s,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF14181F),
                  ),
                ),
              ),

              // Right-side stylized photo + QR chip (spaced cleanly so they never overlap)
              Positioned(
                right: w * 0.07,
                top: h * 0.25,
                width: w * 0.21,
                height: h * 0.36,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFBCD4E6),
                    borderRadius: BorderRadius.circular(5 * s),
                    border: Border.all(
                      color: const Color(0xFF6B93B4),
                      width: 1,
                    ),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    size: 36 * s,
                    color: const Color(0xFF476B8A),
                  ),
                ),
              ),
              Positioned(
                right: w * 0.07,
                bottom: h * 0.08,
                width: w * 0.16,
                height: w * 0.16,
                child: CustomPaint(painter: const _QrGridPainter()),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MockAadhaarCardDocument extends StatelessWidget {
  const _MockAadhaarCardDocument();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth;
        final double h = c.maxHeight;
        final double s = w / 340.0;

        return Container(
          color: const Color(0xFFF6F5F1),
          child: Stack(
            children: <Widget>[
              // Top tricolour ribbon
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: h * 0.09,
                child: Container(color: const Color(0xFFEA8438)),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: h * 0.09,
                height: h * 0.11,
                child: Container(
                  color: Colors.white,
                  alignment: Alignment.center,
                  child: Text(
                    'GOVERNMENT OF INDIA',
                    style: AppFonts.ui(
                      fontSize: 10.0 * s,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF191C22),
                      letterSpacing: 0.9 * s,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: h * 0.20,
                height: h * 0.04,
                child: Container(color: const Color(0xFF2E8B57)),
              ),

              // Portrait frame
              Positioned(
                left: w * 0.06,
                top: h * 0.30,
                width: w * 0.21,
                height: h * 0.39,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFDFE3EA),
                    borderRadius: BorderRadius.circular(5 * s),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    size: 38 * s,
                    color: const Color(0xFF5D6676),
                  ),
                ),
              ),

              // Box 0: Name (0.32..0.72, 0.31..0.42)
              Positioned(
                left: w * 0.33,
                top: h * 0.33,
                child: Text(
                  'Navadeep Naidu',
                  style: AppFonts.ui(
                    fontSize: 13.0 * s,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF141519),
                  ),
                ),
              ),

              // Box 1: DOB (0.32..0.66, 0.46..0.55)
              Positioned(
                left: w * 0.33,
                top: h * 0.475,
                child: Text(
                  'DOB: 14/08/1998',
                  style: GoogleFonts.robotoMono(
                    fontSize: 9.8 * s,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF20222A),
                  ),
                ),
              ),

              // Box 2: Gender (0.32..0.52, 0.57..0.65)
              Positioned(
                left: w * 0.33,
                top: h * 0.58,
                child: Text(
                  'MALE',
                  style: AppFonts.ui(
                    fontSize: 10.0 * s,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF20222A),
                  ),
                ),
              ),

              // Right QR
              Positioned(
                right: w * 0.06,
                top: h * 0.31,
                width: w * 0.19,
                height: w * 0.19,
                child: CustomPaint(painter: const _QrGridPainter()),
              ),

              // Divider above number
              Positioned(
                left: w * 0.06,
                right: w * 0.06,
                top: h * 0.74,
                child: Container(height: 1.5, color: const Color(0xFFD63E3E)),
              ),

              // Box 3: 12-digit Aadhaar number (0.22..0.78, 0.77..0.90)
              Positioned(
                left: 0,
                right: 0,
                top: h * 0.79,
                child: Center(
                  child: Text(
                    '4821 9034 7712',
                    style: GoogleFonts.robotoMono(
                      fontSize: 16.0 * s,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111114),
                      letterSpacing: 1.4 * s,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BarcodePainter extends CustomPainter {
  const _BarcodePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = const Color(0xFF17171A);
    const List<int> pattern = <int>[
      2,
      1,
      3,
      1,
      1,
      2,
      1,
      4,
      1,
      2,
      2,
      1,
      3,
      2,
      1,
      1,
      2,
      3,
      1,
      2,
      1,
      4,
      2,
      1,
      2,
      1,
      3,
      1,
      2,
      2,
      1,
      3,
      1,
      1,
      2,
      1,
      3,
      2,
    ];
    final int totalUnits = pattern.fold<int>(0, (int a, int b) => a + b);
    final double unit = size.width / totalUnits;
    double x = 0;
    for (int i = 0; i < pattern.length; i++) {
      final double barW = pattern[i] * unit;
      if (i.isEven) {
        canvas.drawRect(Rect.fromLTWH(x, 0, barW, size.height), paint);
      }
      x += barW;
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) => false;
}

class _QrGridPainter extends CustomPainter {
  const _QrGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint dark = Paint()..color = const Color(0xFF16181D);
    final Paint light = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, light);
    const int n = 9;
    final double cell = size.width / n;
    const List<String> rows = <String>[
      '111010111',
      '101001101',
      '111010111',
      '000101000',
      '101110101',
      '010011010',
      '111010101',
      '101001010',
      '111011101',
    ];
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        if (rows[r][c] == '1') {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.3, cell + 0.3),
            dark,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrGridPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// Real Docket destination surfaces revealed by the radial portal morph
// ---------------------------------------------------------------------------

class _AlignedRealPhotoSource extends StatelessWidget {
  const _AlignedRealPhotoSource({
    required this.photo,
    required this.frameMode,
    required this.alignmentController,
    required this.onPickPhoto,
  });

  final PickedPreviewPhoto? photo;
  final RealPhotoFrameMode frameMode;
  final TransformationController? alignmentController;
  final VoidCallback? onPickPhoto;

  @override
  Widget build(BuildContext context) {
    final PickedPreviewPhoto? current = photo;
    if (current == null) {
      return GestureDetector(
        onTap: onPickPhoto,
        child: Container(
          color: const Color(0xFF17181C),
          padding: const EdgeInsets.all(20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.add_photo_alternate_outlined,
                  size: 36,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                const SizedBox(height: 10),
                Text(
                  'Tap to pick a real card or photo',
                  textAlign: TextAlign.center,
                  style: AppFonts.ui(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.86),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Drag & pinch to align inside the brackets',
                  textAlign: TextAlign.center,
                  style: AppFonts.ui(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Widget image = Image.file(
      File(current.path),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.medium,
    );

    if (frameMode == RealPhotoFrameMode.autoFit) {
      return ColoredBox(color: const Color(0xFF0E0F12), child: image);
    }

    return ColoredBox(
      color: const Color(0xFF0E0F12),
      child: InteractiveViewer(
        transformationController: alignmentController,
        minScale: 1.0,
        maxScale: 4.5,
        boundaryMargin: const EdgeInsets.all(80),
        child: image,
      ),
    );
  }
}

class _RealPhotoDestination extends StatelessWidget {
  const _RealPhotoDestination({
    required this.photo,
    required this.frameMode,
    required this.alignmentController,
    required this.brightness,
    required this.settleProgress,
    required this.onRetake,
    required this.onPrimaryAction,
    this.headerTrailingExtra,
  });

  final PickedPreviewPhoto? photo;
  final RealPhotoFrameMode frameMode;
  final TransformationController? alignmentController;
  final Brightness brightness;
  final double settleProgress;
  final VoidCallback onRetake;
  final VoidCallback onPrimaryAction;
  final Widget? headerTrailingExtra;

  @override
  Widget build(BuildContext context) {
    final PickedPreviewPhoto? current = photo;
    final bool isDark = brightness == Brightness.dark;
    final Color surface = AppTheme.surface(brightness);
    final Color ink = AppTheme.ink(brightness);
    final Color muted = ink.withValues(alpha: 0.56);
    final Color divider = ink.withValues(alpha: isDark ? 0.08 : 0.07);
    final double aspect = frameMode == RealPhotoFrameMode.card
        ? 1.586
        : (current?.naturalAspectRatio ?? 0.72);

    final Widget alignedPreview = current == null
        ? Container(
            color: surface,
            alignment: Alignment.center,
            child: Text(
              'No photo selected',
              style: AppFonts.ui(fontSize: 14, color: muted),
            ),
          )
        : Transform(
            transform:
                frameMode == RealPhotoFrameMode.card &&
                    alignmentController != null
                ? alignmentController!.value
                : Matrix4.identity(),
            child: Image.file(
              File(current.path),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              filterQuality: FilterQuality.medium,
            ),
          );

    return _DestinationShell(
      brightness: brightness,
      title: frameMode == RealPhotoFrameMode.card
          ? 'Aligned card'
          : 'Aligned document',
      ctaLabel: 'Save to Wallet',
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    child: alignedPreview,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                border: Border.all(color: divider),
              ),
              child: Column(
                children: <Widget>[
                  _DetailRow(
                    label: 'Alignment mode',
                    value: frameMode.label,
                    ink: ink,
                    muted: muted,
                  ),
                  Divider(color: divider, height: 22),
                  _DetailRow(
                    label: 'Resolution',
                    value: current == null
                        ? '-'
                        : '${current.width} x ${current.height}',
                    ink: ink,
                    muted: muted,
                    mono: true,
                  ),
                  Divider(color: divider, height: 22),
                  _DetailRow(
                    label: 'Orientation check',
                    value: 'Auto-calibrated',
                    ink: ink,
                    muted: muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationShell extends StatelessWidget {
  const _DestinationShell({
    required this.brightness,
    required this.title,
    required this.body,
    required this.ctaLabel,
    required this.settleProgress,
    required this.onRetake,
    required this.onPrimaryAction,
    this.headerTrailingExtra,
  });

  final Brightness brightness;
  final String title;
  final Widget body;
  final String ctaLabel;
  final double settleProgress;
  final VoidCallback onRetake;
  final VoidCallback onPrimaryAction;
  final Widget? headerTrailingExtra;

  @override
  Widget build(BuildContext context) {
    final bool isDark = brightness == Brightness.dark;
    final Color bg = AppTheme.background(brightness);
    final Color ink = AppTheme.ink(brightness);
    final Color primary = AppTheme.primaryOf(brightness);
    final Color onPrimary = isDark ? const Color(0xFF111113) : Colors.white;
    final Color inactiveBtnBg = ink.withValues(alpha: isDark ? 0.14 : 0.10);
    final Color inactiveBtnFg = ink.withValues(alpha: 0.42);

    final Color ctaBg = Color.lerp(inactiveBtnBg, primary, settleProgress)!;
    final Color ctaFg = Color.lerp(inactiveBtnFg, onPrimary, settleProgress)!;

    return ColoredBox(
      color: bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Top chrome row
              Row(
                children: <Widget>[
                  _CircleActionButton(
                    icon: Icons.close_rounded,
                    brightness: brightness,
                    onTap: onRetake,
                  ),
                  const Spacer(),
                  if (headerTrailingExtra != null) ...<Widget>[
                    headerTrailingExtra!,
                    const SizedBox(width: 8),
                  ],
                  _PillActionButton(
                    label: 'Retake',
                    brightness: brightness,
                    onTap: onRetake,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: AppFonts.ui(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(child: body),
              const SizedBox(height: 16),

              // Primary CTA pill activating cleanly on settle.
              GestureDetector(
                onTap: onPrimaryAction,
                child: Container(
                  height: AppTheme.controlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ctaBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusButton),
                  ),
                  child: Text(
                    ctaLabel,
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
}

class _IdReviewDestination extends StatelessWidget {
  const _IdReviewDestination({
    required this.document,
    required this.title,
    required this.ctaLabel,
    required this.brightness,
    required this.settleProgress,
    required this.onRetake,
    required this.onPrimaryAction,
    this.headerTrailingExtra,
  });

  final IdDocument document;
  final String title;
  final String ctaLabel;
  final Brightness brightness;
  final double settleProgress;
  final VoidCallback onRetake;
  final VoidCallback onPrimaryAction;
  final Widget? headerTrailingExtra;

  @override
  Widget build(BuildContext context) {
    final bool isDark = brightness == Brightness.dark;
    final Color surface = AppTheme.surface(brightness);
    final Color ink = AppTheme.ink(brightness);
    final Color muted = ink.withValues(alpha: 0.56);
    final Color divider = ink.withValues(alpha: isDark ? 0.08 : 0.07);
    final bool isPan = document.type == IdDocumentType.pan;

    return _DestinationShell(
      brightness: brightness,
      title: title,
      ctaLabel: ctaLabel,
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Real Docket ID wallet card face preview.
            AspectRatio(
              aspectRatio: 1.586,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                child: IdCardRegistry.buildFront(document),
              ),
            ),
            const SizedBox(height: 16),

            // Structured extracted fields card.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                border: Border.all(color: divider),
              ),
              child: Column(
                children: <Widget>[
                  _DetailRow(
                    label: 'Holder name',
                    value: document.holderName,
                    ink: ink,
                    muted: muted,
                  ),
                  Divider(color: divider, height: 22),
                  _DetailRow(
                    label: isPan ? 'PAN number' : 'Aadhaar number',
                    value: document.documentNumber,
                    ink: ink,
                    muted: muted,
                    mono: true,
                    emphasize: true,
                  ),
                  Divider(color: divider, height: 22),
                  _DetailRow(
                    label: 'Date of birth',
                    value: document.dateOfBirth,
                    ink: ink,
                    muted: muted,
                    mono: true,
                  ),
                  Divider(color: divider, height: 22),
                  _DetailRow(
                    label: isPan ? "Father's name" : 'Gender',
                    value: isPan ? document.fatherName : document.gender,
                    ink: ink,
                    muted: muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrainPassDestination extends StatelessWidget {
  const _TrainPassDestination({
    required this.brightness,
    required this.settleProgress,
    required this.onRetake,
    required this.onPrimaryAction,
    this.headerTrailingExtra,
  });

  final Brightness brightness;
  final double settleProgress;
  final VoidCallback onRetake;
  final VoidCallback onPrimaryAction;
  final Widget? headerTrailingExtra;

  @override
  Widget build(BuildContext context) {
    final ticket = mockTrainPasses.first;
    return _DestinationShell(
      brightness: brightness,
      title: 'Pass ready',
      ctaLabel: 'Add to Passes',
      settleProgress: settleProgress,
      onRetake: onRetake,
      onPrimaryAction: onPrimaryAction,
      headerTrailingExtra: headerTrailingExtra,
      body: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 366,
            height: 600,
            child: TrainTicketFace(
              ticket: ticket,
              density: TrainTicketDensity.glance,
              showShadow: brightness == Brightness.light,
              clock: () => DateTime(2026, 8, 13, 9),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    required this.ink,
    required this.muted,
    this.mono = false,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final Color ink;
  final Color muted;
  final bool mono;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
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
            style: mono
                ? GoogleFonts.robotoMono(
                    fontSize: emphasize ? 15.5 : 13.5,
                    fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                    color: ink,
                    letterSpacing: emphasize ? 0.5 : 0.2,
                  )
                : AppFonts.ui(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
          ),
        ),
      ],
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.icon,
    required this.brightness,
    required this.onTap,
  });

  final IconData icon;
  final Brightness brightness;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ink = AppTheme.ink(brightness);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: ink.withValues(
            alpha: brightness == Brightness.dark ? 0.12 : 0.08,
          ),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 19, color: ink),
      ),
    );
  }
}

class _PillActionButton extends StatelessWidget {
  const _PillActionButton({
    required this.label,
    required this.brightness,
    required this.onTap,
  });

  final String label;
  final Brightness brightness;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ink = AppTheme.ink(brightness);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ink.withValues(
            alpha: brightness == Brightness.dark ? 0.12 : 0.08,
          ),
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          label,
          style: AppFonts.ui(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
      ),
    );
  }
}
