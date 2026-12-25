import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';

/// Carousel position readout: dots, or a scroll pill past [_dotThreshold],
/// laid out along [axis].
///
/// The wallet rails run it vertically down the right edge; the pass deck runs
/// it horizontally under the cards.
///
/// Painted directly via [CustomPaint] so live [DotIndicator.animated] callers
/// update at full refresh rate with **zero widget builds and zero layout
/// passes** per scroll frame.
class DotIndicator extends StatelessWidget {
  const DotIndicator({
    super.key,
    required this.count,
    required double page,
    this.axis = Axis.vertical,
  }) : _page = page,
       _listenable = null,
       _pageOf = null;

  /// Paint-only live indicator driven directly by a [PageController] or
  /// [DeckController] without rebuilding widgets on scroll frames.
  const DotIndicator.animated({
    super.key,
    required this.count,
    required Listenable listenable,
    required double Function() pageOf,
    this.axis = Axis.vertical,
  }) : _page = 0,
       _listenable = listenable,
       _pageOf = pageOf;

  final int count;
  final double _page;
  final Listenable? _listenable;
  final double Function()? _pageOf;
  final Axis axis;

  static const int _dotThreshold = 5;
  static const double _track = 48.0;
  static const double _thickness = 4.0;
  static const double _maxDot = 10.0;
  static const double _minDot = 6.0;
  static const double _dotMargin = 3.0;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final Color ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : const Color(0xFF1C1C1E);
    final bool vertical = axis == Axis.vertical;

    // Reserve exact static footprint matching the original Flex/Container sizes:
    // at any fractional page, the sum of dot diameters along the main axis is
    // constant: (count - 1) * 6 + 10 + count * 6 (margins) = count * 12 + 4.
    final Size size = count <= _dotThreshold
        ? (vertical
              ? Size(_maxDot, count * (_minDot + _dotMargin * 2) + (_maxDot - _minDot))
              : Size(count * (_minDot + _dotMargin * 2) + (_maxDot - _minDot), _maxDot))
        : (vertical
              ? const Size(_thickness, _track)
              : const Size(_track, _thickness));

    return RepaintBoundary(
      child: CustomPaint(
        size: size,
        painter: _DotIndicatorPainter(
          count: count,
          ink: ink,
          vertical: vertical,
          staticPage: _page,
          pageOf: _pageOf,
          repaint: _listenable,
        ),
      ),
    );
  }
}

class _DotIndicatorPainter extends CustomPainter {
  _DotIndicatorPainter({
    required this.count,
    required this.ink,
    required this.vertical,
    required this.staticPage,
    required this.pageOf,
    super.repaint,
  });

  final int count;
  final Color ink;
  final bool vertical;
  final double staticPage;
  final double Function()? pageOf;

  final Paint _paint = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final double page = pageOf != null ? pageOf!() : staticPage;

    if (count <= DotIndicator._dotThreshold) {
      double cursor = 0;
      // Match Flex cross-axis centering within _maxDot.
      final double crossCenter = DotIndicator._maxDot / 2;
      double totalSpan = 0;
      for (int i = 0; i < count; i++) {
        final double distance = (page - i).abs().clamp(0.0, 1.0);
        totalSpan += lerpDouble(DotIndicator._maxDot, DotIndicator._minDot, distance)! +
            DotIndicator._dotMargin * 2;
      }
      final double mainExtent = vertical ? size.height : size.width;
      cursor = (mainExtent - totalSpan) * 0.5;

      for (int i = 0; i < count; i++) {
        final double distance = (page - i).abs().clamp(0.0, 1.0);
        final double d = lerpDouble(DotIndicator._maxDot, DotIndicator._minDot, distance)!;
        final double opacity = lerpDouble(1.0, 0.25, distance)!;
        final double centerMain = cursor + DotIndicator._dotMargin + d * 0.5;
        cursor += d + DotIndicator._dotMargin * 2;

        _paint.color = ink.withValues(alpha: opacity);
        final Offset c = vertical
            ? Offset(crossCenter, centerMain)
            : Offset(centerMain, crossCenter);
        canvas.drawCircle(c, d * 0.5, _paint);
      }
      return;
    }

    final double pill = (DotIndicator._track / count).clamp(
      6.0,
      DotIndicator._track * 0.5,
    );
    final double offset =
        (page / (count - 1)).clamp(0.0, 1.0) * (DotIndicator._track - pill);
    const Radius r = Radius.circular(DotIndicator._thickness / 2);

    _paint.color = ink.withValues(alpha: 0.15);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), _paint);

    _paint.color = ink.withValues(alpha: 0.60);
    final Rect pillRect = vertical
        ? Rect.fromLTWH(0, offset, DotIndicator._thickness, pill)
        : Rect.fromLTWH(offset, 0, pill, DotIndicator._thickness);
    canvas.drawRRect(RRect.fromRectAndRadius(pillRect, r), _paint);
  }

  @override
  bool shouldRepaint(covariant _DotIndicatorPainter oldDelegate) =>
      oldDelegate.count != count ||
      oldDelegate.ink != ink ||
      oldDelegate.vertical != vertical ||
      (pageOf == null && oldDelegate.staticPage != staticPage) ||
      oldDelegate.pageOf != pageOf;
}
