import 'dart:ui';

/// A top-view airliner pointing right, on a 12 x 12 box: the glyph that
/// rides the flight path on the face and the progress bar on Updates.
Path flightGlyphPath() {
  return Path()
    ..moveTo(12, 6)
    ..cubicTo(12, 6.8, 11.2, 7, 10.4, 7)
    ..lineTo(7.4, 7)
    ..lineTo(4.4, 11.6)
    ..lineTo(3.2, 11.6)
    ..lineTo(4.8, 7)
    ..lineTo(2.2, 7)
    ..lineTo(1.2, 8.6)
    ..lineTo(0.3, 8.6)
    ..lineTo(0.9, 6)
    ..lineTo(0.3, 3.4)
    ..lineTo(1.2, 3.4)
    ..lineTo(2.2, 5)
    ..lineTo(4.8, 5)
    ..lineTo(3.2, 0.4)
    ..lineTo(4.4, 0.4)
    ..lineTo(7.4, 5)
    ..lineTo(10.4, 5)
    ..cubicTo(11.2, 5, 12, 5.2, 12, 6)
    ..close();
}
