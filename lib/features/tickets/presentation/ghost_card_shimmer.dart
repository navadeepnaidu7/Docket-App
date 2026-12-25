import 'package:flutter/material.dart';

/// An empty tab's three ghost cards with a shine sweeping across them.
///
/// The cards never change, so each is painted once behind its own
/// [RepaintBoundary] and a frame repaints only the shine. The sweep pauses with
/// the surrounding [TickerMode] — how the wallet mutes its hidden tab — and
/// stays off-card under reduced motion.
class GhostCardShimmer extends StatefulWidget {
  const GhostCardShimmer({
    super.key,
    required this.size,
    required this.period,
    required this.travel,
    required this.shine,
    required this.cards,
  });

  final Size size;
  final Duration period;

  /// The shine runs from -[travel] to [travel] across the front card.
  final double travel;
  final GhostShine shine;

  /// Back to front.
  final List<GhostCard> cards;

  @override
  State<GhostCardShimmer> createState() => _GhostCardShimmerState();
}

class _GhostCardShimmerState extends State<GhostCardShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep
        ..stop()
        ..value = 0;
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.fromSize(
      size: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          for (final GhostCard card in widget.cards)
            Transform.translate(
              offset: card.offset,
              child: Transform.rotate(
                angle: card.rotation,
                child: Transform.scale(
                  scale: card.scale,
                  child: ClipPath(
                    clipper: card.clipper,
                    child: CustomPaint(
                      foregroundPainter: _ShinePainter(
                        sweep: _sweep,
                        travel: widget.travel,
                        lead: card.shineLead,
                        inset: card.borderWidth,
                        shine: widget.shine,
                        alpha: card.alpha,
                      ),
                      child: RepaintBoundary(child: card.face),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// One card in a [GhostCardShimmer]: its pose, outline and static artwork.
@immutable
class GhostCard {
  const GhostCard({
    required this.offset,
    required this.rotation,
    required this.scale,
    required this.shineLead,
    required this.alpha,
    required this.clipper,
    required this.face,
    this.borderWidth = 1,
  });

  final Offset offset;
  final double rotation;
  final double scale;

  /// How far this card's shine runs ahead of the front card's.
  final double shineLead;
  final double alpha;
  final CustomClipper<Path> clipper;
  final Widget face;

  /// The shine stays inside the outline.
  final double borderWidth;
}

/// A slanted band of light, [overhang] taller than the card at both ends so its
/// corners never show.
@immutable
class GhostShine {
  const GhostShine({
    required this.width,
    required this.overhang,
    required this.angle,
    required this.opacity,
  });

  final double width;
  final double overhang;
  final double angle;
  final double opacity;
}

class _ShinePainter extends CustomPainter {
  _ShinePainter({
    required this.sweep,
    required this.travel,
    required this.lead,
    required this.inset,
    required this.shine,
    required this.alpha,
  }) : super(repaint: sweep);

  final Animation<double> sweep;
  final double travel;
  final double lead;
  final double inset;
  final GhostShine shine;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect card = (Offset.zero & size).deflate(inset);
    final Rect band = Rect.fromLTWH(
      card.left + travel * (2 * sweep.value - 1) + lead,
      card.top - shine.overhang,
      shine.width,
      card.height + 2 * shine.overhang,
    );
    canvas
      ..clipRect(card, doAntiAlias: false)
      ..translate(band.center.dx, band.center.dy)
      ..rotate(shine.angle)
      ..translate(-band.center.dx, -band.center.dy)
      ..drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: shine.opacity * alpha),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(band),
      );
  }

  @override
  bool shouldRepaint(_ShinePainter old) =>
      old.sweep != sweep ||
      old.travel != travel ||
      old.lead != lead ||
      old.inset != inset ||
      old.shine != shine ||
      old.alpha != alpha;
}
