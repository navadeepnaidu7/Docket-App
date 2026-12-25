import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../../core/haptics/haptic_service.dart';

/// Where one card sits relative to the front of the deck.
@immutable
class DeckSlot {
  const DeckSlot({
    required this.dx,
    required this.scale,
    required this.opacity,
  });

  final double dx;
  final double scale;
  final double opacity;
}

/// The deck's shape, as one pure function of distance from the active card.
///
/// Continuous in `distance` on purpose: a slot has to be defined mid-drag, not
/// only at whole indices.
@immutable
class DeckGeometry {
  const DeckGeometry({
    this.spread = 44,
    this.falloff = 0.80,
    this.scaleStep = 0.955,
    this.depthFadeStart = 2.3,
    this.depthFadeEnd = 3.4,
    this.exitTravel = 120,
    this.exitLift = 0.035,
  });

  /// Offset of the card directly behind the active one.
  final double spread;

  /// Each step deeper adds [falloff] times the step before it, so the stack
  /// compresses with depth and the total offset is bounded — cards can never
  /// walk off to infinity however long the wallet gets.
  final double falloff;

  /// Multiplied per unit of depth.
  final double scaleStep;

  /// A card fades in over this window rather than appearing at full strength.
  final double depthFadeStart;
  final double depthFadeEnd;

  /// How far a card slides left as it is dealt off the top.
  final double exitTravel;

  /// Slight scale-up on the way out, so it reads as lifting off the deck.
  final double exitLift;

  DeckSlot slotFor(double distance) {
    if (distance >= 0) {
      return DeckSlot(
        dx: spread * (1 - math.pow(falloff, distance)) / (1 - falloff),
        scale: math.pow(scaleStep, distance).toDouble(),
        opacity: distance <= depthFadeStart
            ? 1
            : (1 -
                      (distance - depthFadeStart) /
                          (depthFadeEnd - depthFadeStart))
                  .clamp(0.0, 1.0),
      );
    }

    final double away = -distance;
    final double t = Curves.easeOutCubic.transform(away.clamp(0.0, 1.0));
    return DeckSlot(
      dx: -exitTravel * t,
      scale: 1 + exitLift * t,
      opacity: (1 - away).clamp(0.0, 1.0),
    );
  }
}

/// Fractional position in the deck — the deck's analogue of
/// [PageController.page], and what the dot indicator reads.
class DeckController extends ChangeNotifier {
  DeckController({double initialPosition = 0}) : _position = initialPosition;

  double _position;
  double get position => _position;

  /// Nearest whole card.
  int get index => _position.round();

  /// Set by the attached [StackedCardDeck] so [animateToIndex] can reach its
  /// ticker. Null while no deck is mounted.
  void Function(int index)? _animate;

  void animateToIndex(int index) => _animate?.call(index);

  void _setPosition(double value) {
    if (value == _position) return;
    _position = value;
    notifyListeners();
  }
}

/// A horizontal deck of heavily overlapping cards.
///
/// Depth comes from X offset, overlap, paint order and scale — the cards stay
/// flat and parallel on a shared baseline. Spec in `docs/features/pass-deck.md`.
///
/// Cards paint in **descending index** and that order never changes. Sorting by
/// distance from the active card instead would swap two equally-scaled,
/// heavily-overlapped cards in a single frame halfway through every swipe.
class StackedCardDeck extends StatefulWidget {
  const StackedCardDeck({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.controller,
    this.geometry = const DeckGeometry(),
    this.sideInset = 56,
  });

  final int itemCount;

  /// Built for the visible window only — a wallet of thirty passes never has
  /// thirty card faces alive.
  final Widget Function(BuildContext context, int index) itemBuilder;

  final DeckController controller;
  final DeckGeometry geometry;

  /// Reserved on each side of the active card. This is the gap the cards behind
  /// it show through, so it is what makes the deck a deck.
  final double sideInset;

  @override
  State<StackedCardDeck> createState() => _StackedCardDeckState();
}

typedef _DeckWindow = ({int first, int last, int detent});

class _StackedCardDeckState extends State<StackedCardDeck>
    with SingleTickerProviderStateMixin {
  /// Holds the fractional position for both the drag and the settle, so the
  /// two can never disagree about where the deck is.
  late final AnimationController _motion;

  /// Rebuilds the [Stack] only when the visible card window or front detent
  /// changes, while continuous per-frame transforms/opacities are applied in
  /// [_RenderDeckCard.paint] with zero widget builds.
  late final ValueNotifier<_DeckWindow> _window;

  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 220,
    ratio: 0.86,
  );

  /// Pixels of drag that advance the deck by one card. Derived from the card
  /// width in [build] so the gesture feels the same on any screen.
  double _dragUnit = 220;

  int _detent = 0;

  double get _maxPosition => math.max(0, widget.itemCount - 1).toDouble();

  _DeckWindow _computeWindow(double position, int detent) {
    if (widget.itemCount <= 0) return (first: 0, last: -1, detent: 0);
    final DeckGeometry g = widget.geometry;
    int first = math.max(0, (position - 1).floor());
    int last = math.min(
      widget.itemCount - 1,
      (position + g.depthFadeEnd).ceil(),
    );
    while (first <= last && g.slotFor(first - position).opacity <= 0.01) {
      first++;
    }
    while (last >= first && g.slotFor(last - position).opacity <= 0.01) {
      last--;
    }
    return (first: first, last: last, detent: detent);
  }

  @override
  void initState() {
    super.initState();
    _motion = AnimationController.unbounded(
      vsync: this,
      value: widget.controller.position.clamp(0.0, _maxPosition),
    )..addListener(_syncController);
    _detent = _motion.value.round();
    _window = ValueNotifier<_DeckWindow>(_computeWindow(_motion.value, _detent));
    widget.controller._animate = _animateToIndex;
  }

  @override
  void didUpdateWidget(covariant StackedCardDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._animate = null;
      widget.controller._animate = _animateToIndex;
    }
    // The wallet can shrink under the deck — a pass is removed, a filter is
    // applied — and leave the position pointing past the end.
    if (_motion.value > _maxPosition) {
      _motion.stop();
      _motion.value = _maxPosition;
    }
    final _DeckWindow next = _computeWindow(_motion.value, _detent);
    if (_window.value != next) _window.value = next;
  }

  @override
  void dispose() {
    if (widget.controller._animate == _animateToIndex) {
      widget.controller._animate = null;
    }
    _motion.dispose();
    _window.dispose();
    super.dispose();
  }

  void _syncController() {
    widget.controller._setPosition(_motion.value);
    final int nearest = _motion.value.round();
    if (nearest != _detent) {
      _detent = nearest;
      HapticService.select();
    }
    final _DeckWindow next = _computeWindow(_motion.value, _detent);
    if (_window.value != next) {
      _window.value = next;
    }
  }

  void _animateToIndex(int index) {
    _springTo(index.clamp(0, _maxPosition.toInt()).toDouble(), 0);
  }

  void _springTo(double target, double velocity) {
    _motion
      ..stop()
      ..animateWith(SpringSimulation(_spring, _motion.value, target, velocity));
  }

  void _onDragStart(DragStartDetails _) => _motion.stop();

  void _onDragUpdate(DragUpdateDetails details) {
    double delta = -(details.primaryDelta ?? 0) / _dragUnit;
    final double at = _motion.value;
    // Rubber band rather than a wall once the drag runs past either end.
    if (at < 0 || at > _maxPosition) delta *= 0.32;
    _motion.value = at + delta;
  }

  void _onDragEnd(DragEndDetails details) {
    final double velocity = -(details.primaryVelocity ?? 0) / _dragUnit;
    final double at = _motion.value;

    double target = at.roundToDouble();
    if (velocity.abs() > 1.6) {
      target = velocity > 0 ? at.floorToDouble() + 1 : at.ceilToDouble() - 1;
    }
    _springTo(target.clamp(0.0, _maxPosition), velocity);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double cardWidth = math.max(
          80,
          constraints.maxWidth - widget.sideInset * 2,
        );
        _dragUnit = cardWidth * 0.62;

        // The window moves every frame, but a face needs a new configuration
        // only when the parent or layout changes. Keep this cache local so a
        // new list or builder always replaces it, even at the same indices.
        final faces = <int, Widget>{};
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          child: ValueListenableBuilder<_DeckWindow>(
            valueListenable: _window,
            builder: (BuildContext context, _DeckWindow win, Widget? _) =>
                _buildDeck(cardWidth, faces, win),
          ),
        );
      },
    );
  }

  Widget _buildDeck(
    double cardWidth,
    Map<int, Widget> faces,
    _DeckWindow win,
  ) {
    final int first = win.first;
    final int last = win.last;
    faces.removeWhere((index, _) => index < first || index > last);

    final List<Widget> layers = <Widget>[];
    // Descending index: the deepest card is painted first and index 0 ends up
    // on top. This order is fixed — see the class doc.
    for (int index = last; index >= first; index--) {
      final bool isFront = index == win.detent;

      final Widget card = faces.putIfAbsent(
        index,
        () => Center(
          child: SizedBox(
            width: cardWidth,
            child: RepaintBoundary(
              child: Builder(
                builder: (context) => widget.itemBuilder(context, index),
              ),
            ),
          ),
        ),
      );

      layers.add(
        Positioned.fill(
          key: ValueKey<int>(index),
          child: _DeckCardLayer(
            index: index,
            motion: _motion,
            geometry: widget.geometry,
            // Keep the same subtree when a peek becomes the front
            // card, so its artwork and gesture state survive the swipe.
            child: GestureDetector(
              behavior: isFront
                  ? HitTestBehavior.deferToChild
                  : HitTestBehavior.opaque,
              onTap: !isFront ? () => _animateToIndex(index) : null,
              child: IgnorePointer(
                ignoring: !isFront,
                child: card,
              ),
            ),
          ),
        ),
      );
    }

    // Cards deeper in the stack are allowed to run past the viewport edge; the
    // deck should read as continuing beyond it.
    return Stack(clipBehavior: Clip.none, children: layers);
  }
}

/// Paint-only transform, opacity, and hit-test gate for each card in
/// [StackedCardDeck], eliminating per-frame widget rebuilds and pushing an
/// [OpacityLayer] only when `alpha < 255`.
class _DeckCardLayer extends SingleChildRenderObjectWidget {
  const _DeckCardLayer({
    required this.index,
    required this.motion,
    required this.geometry,
    required super.child,
  });

  final int index;
  final Animation<double> motion;
  final DeckGeometry geometry;

  @override
  _RenderDeckCard createRenderObject(BuildContext context) => _RenderDeckCard(
    index: index,
    motion: motion,
    geometry: geometry,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderDeckCard renderObject,
  ) {
    renderObject
      ..index = index
      ..motion = motion
      ..geometry = geometry;
  }
}

class _RenderDeckCard extends RenderProxyBox {
  _RenderDeckCard({
    required int index,
    required Animation<double> motion,
    required DeckGeometry geometry,
  }) : _index = index,
       _motion = motion,
       _geometry = geometry {
    _updateGeometryLogs();
  }

  int _index;
  Animation<double> _motion;
  DeckGeometry _geometry;
  late double _logFalloff;
  late double _logScaleStep;
  late double _invOneMinusFalloff;
  late double _invFadeSpan;

  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final LayerHandle<OpacityLayer> _opacityLayer = LayerHandle<OpacityLayer>();

  void _updateGeometryLogs() {
    _logFalloff = math.log(_geometry.falloff);
    _logScaleStep = math.log(_geometry.scaleStep);
    _invOneMinusFalloff = 1.0 / (1.0 - _geometry.falloff);
    _invFadeSpan = 1.0 / (_geometry.depthFadeEnd - _geometry.depthFadeStart);
  }

  set index(int value) {
    if (_index == value) return;
    _index = value;
    markNeedsPaint();
  }

  set motion(Animation<double> value) {
    if (identical(_motion, value)) return;
    if (attached) _motion.removeListener(markNeedsPaint);
    _motion = value;
    if (attached) _motion.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set geometry(DeckGeometry value) {
    if (_geometry == value) return;
    _geometry = value;
    _updateGeometryLogs();
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _opacityLayer.layer = null;
    super.dispose();
  }

  ({double dx, double scale, double opacity}) _slot() {
    final double distance = _index - _motion.value;
    if (distance >= 0) {
      final double opacity = distance <= _geometry.depthFadeStart
          ? 1.0
          : (1.0 - (distance - _geometry.depthFadeStart) * _invFadeSpan)
                .clamp(0.0, 1.0);
      return (
        dx: _geometry.spread *
            (1.0 - math.exp(distance * _logFalloff)) *
            _invOneMinusFalloff,
        scale: math.exp(distance * _logScaleStep),
        opacity: opacity,
      );
    }
    final double away = -distance;
    final double t = Curves.easeOutCubic.transform(away.clamp(0.0, 1.0));
    return (
      dx: -_geometry.exitTravel * t,
      scale: 1.0 + _geometry.exitLift * t,
      opacity: (1.0 - away).clamp(0.0, 1.0),
    );
  }

  Matrix4? _effectiveTransform(double dx, double scale) {
    if (dx == 0.0 && scale == 1.0) return null;
    final double cx = size.width * 0.5;
    final double cy = size.height * 0.5;
    return Matrix4.identity()
      ..translateByDouble(dx + cx, cy, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0)
      ..translateByDouble(-cx, -cy, 0.0, 1.0);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final s = _slot();
    // An Opacity(0) card or heavily faded card must never swallow taps.
    if (s.opacity < 0.5) return false;
    final Matrix4? transform = _effectiveTransform(s.dx, s.scale);
    if (transform == null) return super.hitTest(result, position: position);
    return result.addWithPaintTransform(
      transform: transform,
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) =>
          super.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final s = _slot();
    final Matrix4? effective = _effectiveTransform(s.dx, s.scale);
    if (effective != null) transform.multiply(effective);
  }

  void _paintTransformed(
    PaintingContext context,
    Offset offset,
    Matrix4? transform,
  ) {
    if (transform == null) {
      _transformLayer.layer = null;
      super.paint(context, offset);
      return;
    }
    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      super.paint,
      oldLayer: _transformLayer.layer,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final s = _slot();
    final int alpha = (s.opacity * 255.0).round();
    if (alpha <= 2) {
      _opacityLayer.layer = null;
      _transformLayer.layer = null;
      return;
    }
    final Matrix4? transform = _effectiveTransform(s.dx, s.scale);
    if (alpha >= 255) {
      _opacityLayer.layer = null;
      _paintTransformed(context, offset, transform);
      return;
    }
    _opacityLayer.layer = context.pushOpacity(
      offset,
      alpha,
      (PaintingContext innerContext, Offset innerOffset) {
        _paintTransformed(innerContext, innerOffset, transform);
      },
      oldLayer: _opacityLayer.layer,
    );
  }
}
