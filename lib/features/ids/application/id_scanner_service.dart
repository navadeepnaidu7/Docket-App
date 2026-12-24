import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../../../core/scanning/live_frame_reader.dart';
import '../domain/aadhaar_qr.dart';
import '../domain/id_document.dart';
import '../domain/id_scan_text.dart';

export '../domain/id_scan_text.dart' show IdScanResult;

/// One preview frame's reading: the parsed fields and any QR payload.
class IdFrameReading {
  const IdFrameReading(this.result, this.qrCodeData);

  final IdScanResult result;
  final String qrCodeData;
}

/// Extracted ID fields paired with normalized `0..1` OCR highlight rects for
/// the cinematic scan sweep.
class IdScanExtraction {
  const IdScanExtraction({
    required this.result,
    this.highlightBoxes = const <Rect>[],
  });

  final IdScanResult? result;
  final List<Rect> highlightBoxes;
}

/// ML Kit OCR for the ID cards.
///
/// **Ownership contract:** the two detectors below are `static final` — one
/// instance per app run, shared by every scan. They are therefore owned by the
/// app, not by whichever screen happened to open first, and **must not be
/// closed** when a scanner screen is disposed. Closing them left the static
/// fields pointing at dead native handles, so the second scan of any app run
/// failed and stayed failed until a restart. `MrzScannerService.dispose` is a
/// no-op for exactly this reason.
///
/// If per-screen lifetimes are ever wanted, make the detectors instance fields
/// of a scanner-scoped object first; do not reinstate `close()` on statics.
class IdScannerService {
  IdScannerService._();

  static final _recognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );

  static final _barcodeScanner = BarcodeScanner(
    formats: [BarcodeFormat.qrCode],
  );

  static Future<IdScanResult?> processImage(
    String imagePath,
    IdDocumentType type,
  ) async {
    final extraction = await processImageWithHighlights(imagePath, type);
    return extraction.result;
  }

  /// Processes [imagePath] and maps matched OCR lines into normalized `0..1`
  /// bounding rects when [imageSize] is supplied.
  static Future<IdScanExtraction> processImageWithHighlights(
    String imagePath,
    IdDocumentType type, {
    Size? imageSize,
  }) async {
    try {
      final input = InputImage.fromFilePath(imagePath);
      final recognized = await _recognizer.processImage(input);
      final qrData = await _readQr(input);
      final parsed = finish(
        parseIdText(recognized.text, type),
        qrData,
      ).copyWith(capturedImagePath: imagePath);
      final result = parsed.isEmpty ? null : parsed;
      final boxes = (result != null && imageSize != null && !imageSize.isEmpty)
          ? _extractHighlightBoxes(recognized, result, imageSize)
          : const <Rect>[];
      return IdScanExtraction(result: result, highlightBoxes: boxes);
    } catch (e) {
      debugPrint('[IdScannerService] Text recognition unavailable.');
      return const IdScanExtraction(result: null);
    }
  }

  /// Reads one preview frame, keeping only the text inside [region].
  static Future<IdFrameReading?> readFrame(
    LiveFrame frame,
    IdDocumentType type,
    Rect region, {
    bool readQr = false,
  }) async {
    try {
      final recognized = await _recognizer.processImage(frame.image);
      final qrData = readQr ? await _readQr(frame.image) : '';
      return IdFrameReading(
        parseIdText(textInRegion(recognized, frame.uprightSize, region), type),
        qrData,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String> _readQr(InputImage input) async {
    try {
      final barcodes = await _barcodeScanner.processImage(input);
      for (final barcode in barcodes) {
        final value = barcode.rawValue ?? '';
        if (value.isNotEmpty) return value;
      }
    } catch (e) {
      debugPrint('[IdScannerService] QR recognition unavailable.');
    }
    return '';
  }

  /// Attaches [qrData] and, for an Aadhaar QR that decodes, lets its signed
  /// fields override the OCR.
  static IdScanResult finish(IdScanResult result, String qrData) {
    if (qrData.isEmpty) return result;
    final withQr = result.copyWith(qrCodeData: qrData);
    if (result.type != IdDocumentType.aadhaar) return withQr;
    final AadhaarQrData? decoded = decodeAadhaarQr(qrData);
    return decoded == null ? withQr : applyAadhaarQr(withQr, decoded);
  }

  static IdScanResult? extractText(String text, IdDocumentType type) {
    final result = parseIdText(text, type);
    return result.isEmpty ? null : result;
  }

  static List<Rect> _extractHighlightBoxes(
    RecognizedText recognized,
    IdScanResult result,
    Size imageSize,
  ) {
    final targets =
        <String>[
              result.documentNumber,
              result.holderName,
              result.dateOfBirth,
              result.fatherName,
              result.gender,
            ]
            .map(_normToken)
            .where((String s) => s.length >= 3)
            .toList(growable: false);

    if (targets.isEmpty) return const <Rect>[];

    final boxes = <Rect>[];
    final seenTargets = <int>{};
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        if (boxes.length >= 6) break;
        final normLine = _normToken(line.text);
        if (normLine.isEmpty) continue;
        for (int i = 0; i < targets.length; i++) {
          if (seenTargets.contains(i)) continue;
          final String target = targets[i];
          if (normLine.contains(target) ||
              (target.length >= 6 &&
                  normLine.length >= 5 &&
                  target.contains(normLine))) {
            seenTargets.add(i);
            final Rect r = line.boundingBox;
            final double padX = imageSize.width * 0.012;
            final double padY = imageSize.height * 0.012;
            final double left = ((r.left - padX) / imageSize.width).clamp(
              0.01,
              0.98,
            );
            final double top = ((r.top - padY) / imageSize.height).clamp(
              0.01,
              0.98,
            );
            final double right = ((r.right + padX) / imageSize.width).clamp(
              left + 0.02,
              0.99,
            );
            final double bottom = ((r.bottom + padY) / imageSize.height).clamp(
              top + 0.02,
              0.99,
            );
            boxes.add(Rect.fromLTRB(left, top, right, bottom));
            break;
          }
        }
      }
    }
    return boxes;
  }

  static String _normToken(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Deliberately does nothing. See the ownership note on [IdScannerService].
  ///
  /// Kept so callers that already invoke it keep compiling; new code should
  /// not call it at all.
  static Future<void> dispose() async {}
}
