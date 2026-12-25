import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../domain/id_document.dart';
import 'id_wallet_shared.dart';

const Color _ink = Color(0xFF0F2C59);
const Color _muted = Color(0xFF5A738E);
const Color _hairline = Color(0xFFB0C4DE);

const TextStyle _label = TextStyle(
  color: _muted,
  fontSize: 7.5,
  fontWeight: FontWeight.w700,
);
const TextStyle _value = TextStyle(
  color: _ink,
  fontSize: 13,
  fontWeight: FontWeight.w800,
);

/// The issuer's contact details and return address on the back.
const TextStyle _contact = TextStyle(
  color: _ink,
  fontSize: 6.0,
  fontWeight: FontWeight.w700,
);
const TextStyle _returnTitle = TextStyle(
  color: _ink,
  fontSize: 6.5,
  fontWeight: FontWeight.w700,
);
const TextStyle _returnAddress = TextStyle(
  color: _muted,
  fontSize: 6.0,
  fontWeight: FontWeight.w500,
  height: 1.2,
);

final BoxDecoration _surface = BoxDecoration(
  gradient: const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEBF3FC), Color(0xFFD3E6F8)],
  ),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.08),
      blurRadius: 12,
      offset: const Offset(0, 6),
    ),
  ],
  border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.0),
);

/// What both faces print, with the specimen values an empty draft shows.
({String number, String name, String father, String dob}) _printed(
  IdDocument document,
) => (
  number: document.documentNumber.isEmpty
      ? 'ABCDE1234F'
      : document.documentNumber.toUpperCase(),
  name: document.holderName.isEmpty
      ? 'RAHUL KUMAR'
      : document.holderName.toUpperCase(),
  father: document.fatherName.isEmpty
      ? 'SURESH KUMAR'
      : document.fatherName.toUpperCase(),
  dob: document.dateOfBirth.isEmpty
      ? '15/08/1992'
      : formatIdDate(document.dateOfBirth),
);

/// One header corner: the issuer's name in Hindi over English.
class _HeaderName extends StatelessWidget {
  const _HeaderName(this.hindi, this.english, {required this.align});

  final String hindi;
  final String english;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: align,
    children: [
      Text(
        hindi,
        style: const TextStyle(
          color: _ink,
          fontSize: 14,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
      Text(
        english,
        style: const TextStyle(
          color: _ink,
          fontSize: 9,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    ],
  );
}

/// PAN card front face for the wallet carousel.
class PanCardFront extends StatelessWidget {
  const PanCardFront({super.key, required this.document});

  final IdDocument document;

  @override
  Widget build(BuildContext context) {
    final printed = _printed(document);

    return IdCardShell(
      surface: _surface,
      children: [
        const IdCardWatermark(opacity: 0.09, color: _ink),
        // Holographic reflection overlay removed from here —
        // it is now a single shared layer in the parent Stack so that
        // SVG card content is never invalidated by tilt changes.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            children: [
              // ─── HEADER ROW ───
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HeaderName(
                    'आयकर विभाग',
                    'INCOME TAX DEPARTMENT',
                    align: CrossAxisAlignment.start,
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IdCardEmblemPng(
                        size: IdCardEmblemSize.header,
                        color: _ink,
                      ),
                      SizedBox(height: 1),
                      Text(
                        'सत्यमेव जयते',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  _HeaderName(
                    'भारत सरकार',
                    'GOVT. OF INDIA',
                    align: CrossAxisAlignment.end,
                  ),
                ],
              ),
              const Spacer(),
              // ─── CONTENT ROW ───
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Left details column
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IdCardField(
                          'नाम / Name',
                          printed.name,
                          labelStyle: _label,
                          valueStyle: _value,
                        ),
                        const SizedBox(height: 6),
                        IdCardField(
                          'पिता का नाम / Father\'s Name',
                          printed.father,
                          labelStyle: _label,
                          valueStyle: _value,
                        ),
                        const SizedBox(height: 6),
                        IdCardField(
                          'जन्म की तारीख / Date of Birth',
                          printed.dob,
                          labelStyle: _label,
                          valueStyle: _value,
                        ),
                        const SizedBox(height: 6),
                        IdCardField(
                          'स्थायी लेखा संख्या / Permanent Account Number',
                          printed.number,
                          labelStyle: _label,
                          valueStyle: GoogleFonts.robotoMono(
                            color: const Color(0xFF1B3A6B),
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isBase64IdImage(document.imagePath)) ...[
                    Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IdCardPhoto(
                          base64: document.imagePath,
                          width: 52,
                          height: 64,
                          color: Colors.white,
                          borderColor: _hairline,
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 52,
                          height: 18,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: _hairline, width: 0.5),
                          ),
                          child: const Center(
                            child: Text(
                              'SIGNATURE',
                              style: TextStyle(
                                fontSize: 5,
                                fontWeight: FontWeight.bold,
                                color: Color(0x7F0F2C59),
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                  ],
                  // Hologram beside the vertical PAN number
                  Row(
                    children: [
                      const IdCardHologram(),
                      const SizedBox(width: 12),
                      // Vertical PAN Number
                      RotatedBox(
                        quarterTurns: 3,
                        child: Text(
                          printed.number,
                          style: TextStyle(
                            color: _ink.withValues(alpha: 0.45),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            fontFamily: 'RobotoMono',
                          ),
                        ),
                      ),
                    ],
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

/// PAN card back face for the wallet carousel.
class PanCardBack extends StatelessWidget {
  const PanCardBack({super.key, required this.document});

  final IdDocument document;

  @override
  Widget build(BuildContext context) {
    final printed = _printed(document);

    return IdCardShell(
      surface: _surface,
      children: [
        // Layout content containing NSDL details & bottom frosted summary row
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top section: NSDL Info & Bilingual lost-card instructions
              const Text(
                'यदि यह कार्ड खो जाता है तो कृपया इसे लौटाएं / सूचित करें:',
                style: _returnTitle,
              ),
              const Text(
                'आयकर पैन सेवा इकाई, एनएसडीएल ई-गवर्नेंस इंफ्रास्ट्रक्चर लिमिटेड, 5वीं मंजिल, मंतरी स्टर्लिंग, प्लॉट नं. 341, सर्वे नं. 997/8, मॉडल कॉलोनी, दीप बंगला चौक के पास, पुणे - 411 016',
                style: _returnAddress,
              ),
              const SizedBox(height: 4),
              const Text(
                'If found or lost, please return / inform to:',
                style: _returnTitle,
              ),
              const Text(
                'Income Tax PAN Services Unit, NSDL e-Governance Infrastructure Limited, 5th Floor, Mantri Sterling, Plot No. 341, Survey No. 997/8, Model Colony, Near Deep Bungalow Chowk, Pune - 411 016.',
                style: _returnAddress,
              ),
              const SizedBox(height: 6),

              // Contact details and QR code row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.6),
                          width: 0.5,
                        ),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Tel: +91-20-2721 8080, Fax: +91-20-2721 8081',
                                  style: _contact,
                                ),
                              ),
                              Text(
                                'Email: tininfo@nsdl.co.in',
                                style: _contact,
                              ),
                            ],
                          ),
                          SizedBox(height: 1),
                          Text(
                            'Website: www.tin-nsdl.com or www.incometaxindia.gov.in',
                            style: _contact,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (document.qrImageBase64.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IdCardQrPlate(
                      data: document.qrImageBase64,
                      size: 32,
                      eyeColor: _ink,
                      borderColor: Colors.white.withValues(alpha: 0.6),
                    ),
                  ],
                ],
              ),
              const Spacer(),

              // Bottom Frosted Data Summary Row
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.7),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    _BackDetail('PAN / स्थायी लेखा संख्या', printed.number),
                    _BackDetail('NAME / नाम', printed.name),
                    _BackDetail('FATHER\'S NAME / पिता का नाम', printed.father),
                    _BackDetail('DOB / जन्म तिथि', printed.dob),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BackDetail extends StatelessWidget {
  const _BackDetail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _label.copyWith(fontSize: 5.5),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _value.copyWith(fontSize: 8.5),
          ),
        ],
      ),
    ),
  );
}
