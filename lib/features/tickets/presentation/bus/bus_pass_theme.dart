import 'package:flutter/material.dart';

import '../pass_face_theme.dart';

/// What the bus face adds to [PassFaceMetrics]. Spec in
/// `docs/features/bus-pass-redesign.md`.
abstract final class BusPassMetrics {
  /// Clear space between a time and the end of the route rule.
  static const double ruleGap = 14;

  /// Stop names wrap to a second line at this pitch.
  static const double stopLineHeight = 19;

  /// Space between a time's last digit and its meridiem.
  static const double meridiemGap = 4;

  // ── Stub ──
  static const double seatBaseline = PassFaceMetrics.stubLabelBaseline + 40;
  static const double passengerLabelBaseline = seatBaseline + 32;
  static const double passengerBaseline = passengerLabelBaseline + 24;

  /// Seat runs up to the fare column.
  static const double seatWidth = PassFaceMetrics.contentWidth - 110;

  // ── Coach watermark ──
  //
  // Pulls out of the stub's bottom-right corner, wheels cut by the edge. The
  // passenger line stops [coachClearance] short of it.
  static const double coachWidth = 176;
  static const double coachHeight = coachWidth * 50 / 120;
  static const double coachLeft = 222;
  static const double coachTop = PassFaceMetrics.height + 5 - coachHeight;
  static const double coachClearance = 12;
  static const double passengerWidth =
      coachLeft - coachClearance - PassFaceMetrics.inset;
}

/// What the bus face adds to [PassFaceType].
abstract final class BusPassType {
  /// Seat values longer than this drop to the smaller seat size instead of
  /// wrapping.
  static const int seatShortLength = 7;

  /// The light run of a two-run wordmark.
  static TextStyle nameLight(Color c) =>
      PassFaceType.name(c).copyWith(fontWeight: FontWeight.w400);

  /// Stop names: the small text with a real line height, since they wrap.
  static TextStyle stop(Color c) => PassFaceType.style(
    c,
    14,
    FontWeight.w500,
    height: BusPassMetrics.stopLineHeight / 14,
  );

  /// "AM" / "PM" beside a big time, on its baseline.
  static TextStyle meridiem(Color c) =>
      PassFaceType.style(c, 14, FontWeight.w500, tracking: 0.14);

  /// The seat — the one value a traveller looks for once aboard.
  static TextStyle seat(Color c, {bool long = false}) => PassFaceType.style(
    c,
    long ? 24 : 34,
    FontWeight.w600,
    tracking: long ? -0.36 : -0.68,
  );
}
