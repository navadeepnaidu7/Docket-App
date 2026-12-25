import 'package:flutter/material.dart';

import '../pass_face_theme.dart';

/// The palette resolved for one pass state.
///
/// One solid surface and nothing else: depth comes from a 1 dp top-edge
/// highlight on the face and a shadow outside it. The face is fixed in both
/// themes, like the movie and passport cards. Spec in
/// `docs/features/train-pass-redesign.md`.
@immutable
class TrainPassColors {
  const TrainPassColors._({
    required this.surface,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.edge,
    required this.warning,
    required this.critical,
    required this.shadowAlpha,
  });

  final Color surface;
  final Color ink;

  /// Labels, city names, codes, the lead words of the status sentence.
  final Color muted;

  /// The route rule and the tear dots.
  final Color faint;

  /// 1 dp highlight along the top edge.
  final Color edge;

  final Color warning;
  final Color critical;
  final double shadowAlpha;

  static const TrainPassColors active = TrainPassColors._(
    surface: Color(0xFF1C1C1E),
    ink: Color(0xFFF5F5F7),
    muted: Color(0x85F5F5F7), // 52%
    faint: Color(0x2BF5F5F7), // 17%
    edge: Color(0x12FFFFFF),
    warning: Color(0xFFFFB340),
    critical: Color(0xFFFF6961),
    shadowAlpha: 0.22,
  );

  /// A spent ticket keeps the layout and loses the night: same card, drained,
  /// so it never reads as a live one at a glance. Tones flatten to [muted].
  static const TrainPassColors spent = TrainPassColors._(
    surface: Color(0xFFE9E8E5),
    ink: Color(0xFF58585C),
    muted: Color(0x853C3C41),
    faint: Color(0x293C3C41),
    edge: Color(0xB3FFFFFF),
    warning: Color(0x853C3C41),
    critical: Color(0x853C3C41),
    shadowAlpha: 0.10,
  );

  static TrainPassColors of({required bool isExpired}) =>
      isExpired ? spent : active;
}

/// What the train face adds to [PassFaceMetrics].
abstract final class TrainPassMetrics {
  /// Clear space between a time and the end of the route rule.
  static const double ruleGap = 16;
  static const double dayMarkerGap = 3;

  // ── Stub ──
  static const double labelToValue = 24;
  static const double rowPitch = 66;

  static double labelBaseline(int row) =>
      PassFaceMetrics.stubLabelBaseline + row * rowPitch;
  static double valueBaseline(int row) => labelBaseline(row) + labelToValue;

  /// Three equal columns across the content width.
  static const double columnWidth = PassFaceMetrics.contentWidth / 3;
  static const double columnTwoX = PassFaceMetrics.inset + columnWidth;

  /// Berth runs on into the third column's spare room; Class there only ever
  /// holds a two-letter code.
  static const double berthWidth =
      PassFaceMetrics.contentWidth - columnWidth - 64;
}

/// Where the train face departs from [PassFaceType].
abstract final class TrainPassType {
  /// Tabular here; proportional on the bus and flight faces.
  static TextStyle small(Color c) =>
      PassFaceType.style(c, 14, FontWeight.w500, tabular: true);

  static TextStyle dayMarker(Color c) =>
      PassFaceType.style(c, 12, FontWeight.w500);

  /// Kicks off loading for every weight the pass faces use, so a
  /// `GoogleFonts.pendingFonts()` wait covers them.
  ///
  /// google_fonts starts loading on the first call for a family+weight, so the
  /// return values are deliberately discarded — asking is the whole point.
  static void warmUp() {
    const Color c = Color(0xFF000000);
    PassFaceType.time(c);
    small(c);
    PassFaceType.name(c);
  }
}
