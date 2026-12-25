import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/wallet/wallet_card_metrics.dart';

/// Geometry shared by the 382 x 560 train, bus and flight faces, so every pass
/// frames alike in the carousel. Each face's own metrics hold only what differs.
///
/// Every text line is placed by its **baseline**, never by its top: the
/// fallback face google_fonts paints before Geist resolves has different
/// ascents, and top-placed text would jump once the real font arrives.
abstract final class PassFaceMetrics {
  /// Derived from [WalletCardMetrics.trainCanvas] rather than restated, because
  /// the card is scaled by the canvas while it is laid out against these — two
  /// independent literals silently stretched every baseline when one moved.
  static const double width = WalletCardMetrics.trainCanvasWidth;
  static const double height = WalletCardMetrics.trainCanvasHeight;
  static const Size canvas = WalletCardMetrics.trainCanvas;

  static const double cornerR = 24;
  static const double notchR = 10;

  /// Horizontal inset. Every left column starts here and every right column
  /// ends at [contentRight].
  static const double inset = 26;
  static const double contentRight = width - inset;
  static const double contentWidth = width - 2 * inset;

  /// Clear space between the two halves of a split row.
  static const double columnGap = 16;
  static const double halfWidth = (contentWidth - columnGap) / 2;

  // ── Header ──
  static const double nameBaseline = 52;
  static const double referenceBaseline = 76;

  // ── Journey: train and bus. The flight face leads with its codes. ──
  static const double cityBaseline = 158;
  static const double timeBaseline = 206;

  /// Vertical middle of the times' cap height (Geist cap height is 0.71 em).
  static const double ruleY = timeBaseline - PassFaceType.timeSize * 0.71 / 2;

  /// Height reserved above the rule for the duration, and the clear space
  /// between the duration's line box and the rule.
  static const double ruleLift = 24;
  static const double durationGap = 6;

  /// Station codes on the train, the first line of the stop names on the bus.
  static const double stopBaseline = 230;

  /// The +1 day marker hangs in the right margin, top-aligned to the time's cap
  /// line, so the arrival time itself keeps the shared right edge.
  static const double dayMarkerBaseline =
      timeBaseline - PassFaceType.timeSize * 0.71 + 9;

  // ── Status ──
  static const double leadBaseline = 300;
  static const double detailBaseline = 327;

  // ── Stub ──
  //
  // Equal space above the first label's cap line and below the last value's
  // baseline, so the stub sits optically centred under the tear.
  static const double tearY = 380;
  static const double stubPad = 40;
  static const double labelCap = PassFaceType.labelSize * 0.71;
  static const double stubLabelBaseline = tearY + stubPad + labelCap;

  /// Distance from the card's bottom edge to the notch centre.
  static const double notchFromBottom = height - tearY;
}

/// Type ramp shared by the three faces. Geist only, and never heavier than
/// w700 — that is the heaviest weight bundled, and google_fonts would otherwise
/// synthesise one.
abstract final class PassFaceType {
  static const double timeSize = 44;
  static const double timeTracking = -1.76;
  static const double labelSize = 13;

  /// One step of the ramp. [tabular] is for figures that must hold a column.
  static TextStyle style(
    Color c,
    double size,
    FontWeight weight, {
    double? tracking,
    double height = 1.0,
    bool tabular = false,
  }) => GoogleFonts.geist(
    color: c,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: tracking,
    height: height,
    fontFeatures: tabular
        ? const <FontFeature>[FontFeature.tabularFigures()]
        : null,
  );

  static TextStyle name(Color c) =>
      style(c, 20, FontWeight.w600, tracking: -0.4);

  static TextStyle date(Color c) => style(c, 15, FontWeight.w500);

  static TextStyle small(Color c) => style(c, 14, FontWeight.w500);

  /// The big times. Proportional figures on purpose: Geist's tabular "1" sits
  /// centred in a full-width cell, which pushed a time starting with 1 about
  /// 7 dp right of the city name above it. These never animate, so they gain
  /// nothing from `tnum`.
  static TextStyle time(Color c) =>
      style(c, timeSize, FontWeight.w400, tracking: timeTracking);

  static TextStyle duration(Color c) =>
      style(c, 12, FontWeight.w500, tabular: true);

  static TextStyle dayMarker(Color c) => style(c, 12, FontWeight.w600);

  static TextStyle lead(Color c) =>
      style(c, 24, FontWeight.w500, tracking: -0.6);

  static TextStyle detail(Color c) => style(c, 14.5, FontWeight.w500);

  static TextStyle label(Color c) => style(c, labelSize, FontWeight.w500);

  static TextStyle value(Color c) =>
      style(c, 17, FontWeight.w500, tracking: -0.17, tabular: true);
}

/// Side bearings of Geist Regular's default (proportional) figures, in em,
/// read off `assets/fonts/Geist-Regular.ttf` with fontTools.
///
/// At 50 dp a figure carries 1-5.5 dp of empty space before and after its ink,
/// against about 1 dp for the 14 dp letters above and below it. Without
/// correction the time looks indented from the city name it sits under.
abstract final class PassTimeOptics {
  static const Map<String, double> _lsb = <String, double>{
    '0': 0.050,
    '1': 0.040,
    '2': 0.060,
    '3': 0.050,
    '4': 0.030,
    '5': 0.060,
    '6': 0.060,
    '7': 0.020,
    '8': 0.040,
    '9': 0.060,
  };

  static const Map<String, double> _rsb = <String, double>{
    '0': 0.050,
    '1': 0.110,
    '2': 0.060,
    '3': 0.050,
    '4': 0.050,
    '5': 0.061,
    '6': 0.061,
    '7': 0.000,
    '8': 0.040,
    '9': 0.061,
  };

  /// Typical side bearing of the 14 dp text the time aligns with.
  static const double _companion = 1.0;

  /// How far to pull a left-aligned time left so its ink meets the edge.
  static double leftPull(String text) {
    if (text.isEmpty) return 0;
    final double lsb = _lsb[text[0]] ?? 0.05;
    return lsb * PassFaceType.timeSize - _companion;
  }

  /// How far to push a right-aligned time right so its ink meets the edge.
  ///
  /// Flutter adds letter spacing after the last glyph too, so with negative
  /// tracking the ink already overhangs the box by that much.
  static double rightPush(String text) {
    if (text.isEmpty) return 0;
    final double rsb = _rsb[text[text.length - 1]] ?? 0.05;
    return rsb * PassFaceType.timeSize + PassFaceType.timeTracking - _companion;
  }
}
