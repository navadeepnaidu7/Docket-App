import 'package:flutter/material.dart';

import '../pass_face_theme.dart';

/// Where the flight face departs from [PassFaceMetrics]: the airport codes are
/// the hero, so its journey and status lines sit on their own baselines. Spec
/// in `docs/features/flight-pass.md`.
abstract final class FlightPassMetrics {
  // ── Journey ──
  static const double cityBaseline = 118;

  /// The airport codes are the hero, where the bus and train put the times.
  static const double codeBaseline = 212;

  /// Top of the codes' capitals (Geist caps are 0.71 em).
  static const double codeCapTop =
      codeBaseline - FlightPassType.codeSize * 0.71;

  /// The route arc rises over the codes, from above one to above the other.
  /// Its feet sit [arcFootGap] over the capitals; its crown [arcRise] higher.
  static const double arcFootGap = 14;
  static const double arcRise = 34;
  static const double arcFootY = codeCapTop - arcFootGap;
  static const double arcTop = arcFootY - arcRise - 6;
  static const double arcHeight = arcRise + 12;

  /// Horizontal inset of the arc's feet from the content edges: over the
  /// middle of a three-letter code.
  static const double arcFootInset = 52;

  /// The flight time sits between the codes, centred on their capitals, so
  /// it reads as the distance between the two ends.
  static const double durationBaseline =
      (codeCapTop + codeBaseline) / 2 + FlightPassType.durationSize * 0.71 / 2;

  static const double timeBaseline = 246;
  static const double terminalBaseline = 270;

  /// The +1 marker, top-aligned to the arrival time's cap line.
  static const double dayMarkerBaseline =
      timeBaseline - FlightPassType.timeSize * 0.71 + 9;

  // ── Status ──
  static const double leadBaseline = 316;
  static const double detailBaseline = 342;

  // ── Stub ──
  static const double stubValueBaseline =
      PassFaceMetrics.stubLabelBaseline + 38;
  static const double passengerLabelBaseline = stubValueBaseline + 32;
  static const double passengerBaseline = passengerLabelBaseline + 24;

  /// The stub reads gate, seat, boarding: the first column starts at the
  /// inset, the second is centred on the card, the third ends at the right
  /// content edge.
  static const double seatWidth = 120;
  static const double seatLeft = (PassFaceMetrics.width - seatWidth) / 2;

  /// The gate as departure-board flaps, one per character, centred on the
  /// cap height of the seat and boarding time beside it.
  static const double flapWidth = 27;
  static const double flapHeight = 40;
  static const double flapGap = 3;
  static const double flapRadius = 4;
  static const double flapCentreY =
      stubValueBaseline - FlightPassType.stubSize * 0.71 / 2;

  /// Room for the flaps before they would crowd the seat column.
  static const double gateMaxWidth = seatLeft - PassFaceMetrics.inset - 4;
}

/// What the flight face adds to [PassFaceType]: the airport code promoted to
/// the hero size, and smaller times under it.
abstract final class FlightPassType {
  static const double codeSize = 56;
  static const double timeSize = 22;
  static const double durationSize = 13;
  static const double stubSize = 30;
  static const double flapSize = 26;

  /// "BLR". Medium rather than light: three capitals have to carry the card.
  static TextStyle code(Color c) =>
      PassFaceType.style(c, codeSize, FontWeight.w500, tracking: -1.4);

  static TextStyle time(Color c) => PassFaceType.style(
    c,
    timeSize,
    FontWeight.w600,
    tracking: -0.44,
    tabular: true,
  );

  /// A scheduled time beside its revision, struck through.
  static TextStyle timeStruck(Color c) => time(c).copyWith(
    fontWeight: FontWeight.w500,
    decoration: TextDecoration.lineThrough,
    decorationColor: c,
    decorationThickness: 1.6,
  );

  static TextStyle duration(Color c) =>
      PassFaceType.style(c, durationSize, FontWeight.w500, tabular: true);

  /// Gate, seat and boarding time — what a traveller looks for at the airport.
  static TextStyle stub(Color c) => PassFaceType.style(
    c,
    stubSize,
    FontWeight.w600,
    tracking: -0.6,
    tabular: true,
  );

  /// One character on a gate flap.
  static TextStyle flap(Color c) =>
      PassFaceType.style(c, flapSize, FontWeight.w600, tabular: true);
}
