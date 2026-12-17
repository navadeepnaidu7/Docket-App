import 'dart:ui';

/// Geometry of the Docket door on the 1024 icon grid. Source:
/// tool/design_src/docket_icon/layers.html.
abstract final class DocketMarkGeometry {
  static const Rect door = Rect.fromLTRB(262, 232, 786, 792);

  /// Centre of the lock, which sits right of the door's middle.
  static const Offset lock = Offset(624, 512);

  static Path doorPath() => Path()
    ..moveTo(262, 300)
    ..cubicTo(262, 262, 292, 232, 330, 232)
    ..lineTo(500, 232)
    ..cubicTo(680, 232, 786, 340, 786, 512)
    ..cubicTo(786, 684, 680, 792, 500, 792)
    ..lineTo(330, 792)
    ..cubicTo(292, 792, 262, 762, 262, 724)
    ..close();
}
