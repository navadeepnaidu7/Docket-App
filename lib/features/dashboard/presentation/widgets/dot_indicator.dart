import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';

/// Carousel position readout: dots, or a scroll pill past [_dotThreshold],
/// laid out along [axis].
///
/// The wallet rails run it vertically down the right edge; the pass deck runs
/// it horizontally under the cards.
///
/// Deliberately carries no implicit animation. This is rebuilt from an
/// [AnimatedBuilder] on a live [PageController], so [page] already arrives
/// every frame; wrapping that in a 200ms AnimatedContainer/AnimatedPositioned
/// retargeted a tween that never finished, so the indicator lagged the finger
/// and re-ran layout on every drag frame. Size and opacity are derived
/// straight from [page], and the scroll pill moves under a paint-only
/// [Transform].
class DotIndicator extends StatelessWidget {
  const DotIndicator({
    super.key,
    required this.count,
    required this.page,
    this.axis = Axis.vertical,
  });
  final int count;
  final double page;
  final Axis axis;

  static const int _dotThreshold = 5;
  static const double _track = 48.0;
  static const double _thickness = 4.0;

  @override
  Widget build(BuildContext context) {
    final Color ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : const Color(0xFF1C1C1E);

    final bool vertical = axis == Axis.vertical;

    if (count <= _dotThreshold) {
      return Flex(
        direction: axis,
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(count, (int i) {
          final double distance = (page - i).abs().clamp(0.0, 1.0);
          final double size = lerpDouble(10, 6, distance)!;
          final double opacity = lerpDouble(1.0, 0.25, distance)!;
          return Container(
            width: size,
            height: size,
            margin: vertical
                ? const EdgeInsets.symmetric(vertical: 3)
                : const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: ink.withValues(alpha: opacity),
              shape: BoxShape.circle,
            ),
          );
        }),
      );
    }

    final double pill = (_track / count).clamp(6.0, _track * 0.5);
    final double offset =
        (page / (count - 1)).clamp(0.0, 1.0) * (_track - pill);

    return SizedBox(
      width: vertical ? _thickness : _track,
      height: vertical ? _track : _thickness,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(_thickness / 2),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            child: Transform.translate(
              offset: vertical ? Offset(0, offset) : Offset(offset, 0),
              child: Container(
                width: vertical ? _thickness : pill,
                height: vertical ? pill : _thickness,
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: 0.60),
                  borderRadius: BorderRadius.circular(_thickness / 2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
