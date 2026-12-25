import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/assets/app_assets.dart';
import '../../domain/id_document.dart';
import 'id_wallet_shared.dart';

const Color _ink = Color(0xFF1A1A1A);
const Color _headerInk = Color(0xFF2D2D2D);
const Color _hairline = Color(0xFFCDC5BD);

const TextStyle _label = TextStyle(
  color: Color(0xFF666666),
  fontSize: 6.5,
  fontWeight: FontWeight.w600,
);
const TextStyle _value = TextStyle(
  color: _ink,
  fontSize: 12,
  fontWeight: FontWeight.w700,
);

final BoxDecoration _surface = BoxDecoration(
  color: const Color(0xFFFAF6F0),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.10),
      blurRadius: 16,
      offset: const Offset(0, 8),
    ),
  ],
  border: Border.all(color: const Color(0xFFE0D8CE), width: 0.5),
);

String _formatNumber(IdDocument document) {
  final n = document.documentNumber.replaceAll(' ', '');
  if (n.length == 12) {
    return '${n.substring(0, 4)} ${n.substring(4, 8)} ${n.substring(8, 12)}';
  }
  return document.documentNumber.isEmpty
      ? 'XXXX XXXX XXXX'
      : document.documentNumber;
}

String _genderHindi(String gender) => switch (gender) {
  'MALE' => 'पुरुष',
  'FEMALE' => 'स्त्री',
  'OTHER' => 'अन्य',
  _ => '',
};

/// A soft circle of saffron light bleeding off one corner of the card.
class _SaffronWash extends StatelessWidget {
  const _SaffronWash({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          const Color(0xFFF5A623).withValues(alpha: alpha),
          Colors.transparent,
        ],
      ),
    ),
  );
}

/// Aadhaar card front face for the wallet carousel.
class AadhaarCardFront extends StatelessWidget {
  const AadhaarCardFront({super.key, required this.document});

  final IdDocument document;

  @override
  Widget build(BuildContext context) {
    final String name = document.holderName.isEmpty
        ? 'HOLDER NAME'
        : document.holderName.toUpperCase();
    final String dob = document.dateOfBirth.isEmpty
        ? '15/08/1992'
        : formatIdDate(document.dateOfBirth);
    final String gender = document.gender.isEmpty
        ? 'MALE'
        : document.gender.toUpperCase();
    final String genderHi = _genderHindi(gender);

    return IdCardShell(
      surface: _surface,
      children: [
        // Decorative green curves in the bottom-right
        const Positioned.fill(
          child: CustomPaint(
            painter: AadhaarCurvesPainter(AadhaarCurvesPainter.green),
          ),
        ),
        // Decorative orange curves in the top-left
        const Positioned.fill(
          child: CustomPaint(
            painter: AadhaarCurvesPainter(
              AadhaarCurvesPainter.orange,
              mirrored: true,
            ),
          ),
        ),
        const Positioned(
          left: -40,
          top: -40,
          child: _SaffronWash(size: 180, alpha: 0.07),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header: Emblem | Sun Logo | UIDAI ──────────────
              Row(
                children: [
                  // Left: Emblem + Government of India
                  const Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        IdCardEmblemPng(
                          size: IdCardEmblemSize.header,
                          color: _headerInk,
                        ),
                        SizedBox(width: 5),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'भारत सरकार',
                                style: TextStyle(
                                  color: _headerInk,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                ),
                              ),
                              Text(
                                'GOVERNMENT OF INDIA',
                                style: TextStyle(
                                  color: _headerInk,
                                  fontSize: 5.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Center: Aadhaar Sun Logo
                  Expanded(
                    flex: 2,
                    child: Center(
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: SvgPicture.asset(
                          AppAssets.aadhaarLogo,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  // Right: UIDAI text
                  const Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'भारतीय विशिष्ट पहचान\nप्राधिकरण',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: _headerInk,
                            fontSize: 7,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          'UNIQUE IDENTIFICATION\nAUTHORITY OF INDIA',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: _headerInk,
                            fontSize: 5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.15,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // ── Body: Photo + Details ──────────────────────────
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IdCardPhoto(
                      base64: isBase64IdImage(document.imagePath)
                          ? document.imagePath
                          : '',
                      width: 68,
                      height: 82,
                      color: const Color(0xFFE2DBD3),
                      borderColor: _hairline,
                      placeholder: const Icon(
                        Icons.person,
                        size: 40,
                        color: Color(0xFFAEA79F),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IdCardField(
                            'नाम / Name',
                            name,
                            labelStyle: _label,
                            valueStyle: _value.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                            maxLines: 1,
                          ),
                          const SizedBox(height: 6),
                          IdCardField(
                            'जन्म तिथि / Date of Birth',
                            dob,
                            labelStyle: _label,
                            valueStyle: _value,
                          ),
                          const SizedBox(height: 6),
                          IdCardField(
                            'लिंग / Gender',
                            genderHi.isEmpty ? gender : '$genderHi / $gender',
                            labelStyle: _label,
                            valueStyle: _value,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // ── Footer: Aadhaar Number + tricolor ─────────────
              Text(
                'आधार संख्या / Aadhaar Number',
                style: _label.copyWith(fontSize: 7),
              ),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _formatNumber(document),
                          style: GoogleFonts.robotoMono(
                            color: _ink,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const IdCardTricolourRule(band: Size(55, 2.5)),
                        const SizedBox(height: 4),
                        // Tagline
                        RichText(
                          text: const TextSpan(
                            style: TextStyle(
                              color: _ink,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              fontFamily: 'Roboto',
                            ),
                            children: [
                              TextSpan(text: 'मेरा '),
                              TextSpan(
                                text: 'आधार',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                              TextSpan(text: ', मेरी पहचान'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: IdCardHologram(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Aadhaar card back face for the wallet carousel.
class AadhaarCardBack extends StatelessWidget {
  const AadhaarCardBack({super.key, required this.document});

  final IdDocument document;

  @override
  Widget build(BuildContext context) {
    return IdCardShell(
      surface: _surface,
      children: [
        const IdCardWatermark(opacity: 0.05, color: Color(0xFF557A2E)),
        // Decorative green curves (mirrored for back)
        const Positioned.fill(
          child: CustomPaint(
            painter: AadhaarCurvesPainter(
              AadhaarCurvesPainter.green,
              mirrored: true,
            ),
          ),
        ),
        // Decorative orange curves (not mirrored for back, so bottom-right)
        const Positioned.fill(
          child: CustomPaint(
            painter: AadhaarCurvesPainter(AadhaarCurvesPainter.orange),
          ),
        ),
        const Positioned(
          right: -30,
          top: -30,
          child: _SaffronWash(size: 140, alpha: 0.06),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  const IdCardEmblemPng(
                    size: IdCardEmblemSize.header,
                    color: _headerInk,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'भारतीय विशिष्ट पहचान प्राधिकरण',
                          style: TextStyle(
                            color: _headerInk,
                            fontSize: 7.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'UNIQUE IDENTIFICATION AUTHORITY OF INDIA',
                          style: TextStyle(
                            color: _headerInk,
                            fontSize: 5.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: SvgPicture.asset(
                      AppAssets.aadhaarLogo,
                      fit: BoxFit.contain,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (document.address.isNotEmpty)
                IdCardField(
                  'पता / Address',
                  document.address,
                  labelStyle: _label,
                  valueStyle: const TextStyle(
                    color: _ink,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                  gap: 2,
                  maxLines: 3,
                ),
              const Spacer(),

              // Bottom row: Aadhaar number + photo
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IdCardField(
                          'आधार संख्या / Aadhaar Number',
                          _formatNumber(document),
                          labelStyle: _label,
                          valueStyle: GoogleFonts.robotoMono(
                            color: _ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                          gap: 2,
                        ),
                        const SizedBox(height: 4),
                        const IdCardTricolourRule(band: Size(40, 2)),
                        const SizedBox(height: 4),
                        const Text(
                          'Help: 1947  |  www.uidai.gov.in',
                          style: TextStyle(
                            color: Color(0xFF999999),
                            fontSize: 6.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (document.qrImageBase64.isNotEmpty)
                    IdCardQrPlate(
                      data: document.qrImageBase64,
                      size: 52,
                      eyeColor: _headerInk,
                      borderColor: _hairline,
                    )
                  else if (isBase64IdImage(document.imagePath))
                    GestureDetector(
                      onTap: () =>
                          showIdCardFullImage(context, document.imagePath),
                      child: IdCardPhoto(
                        base64: document.imagePath,
                        width: 53,
                        height: 53,
                        radius: 6,
                        borderColor: _hairline,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
