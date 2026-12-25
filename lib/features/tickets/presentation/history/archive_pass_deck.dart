import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/format/date_names.dart';
import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/wallet/wallet_card_metrics.dart';
import '../../domain/history_folder.dart';
import '../../domain/movie_pass_models.dart';
import '../../domain/pass_activity_date.dart';
import '../../domain/pass_catalog.dart';
import '../../domain/pass_history_category.dart';
import '../movie/movie_brand_style.dart';
import '../open_pass.dart';
import '../pass_card.dart';
import 'movie_poster_art.dart';

/// A tactile archive browser: one continuously moving, overlapping card deck.
///
/// [_position] is measured in cards rather than pixels. Keeping the deck and
/// scrubber on the same fractional value is what makes them feel like one control.
class ArchivePassDeck extends StatefulWidget {
  const ArchivePassDeck({
    super.key,
    required this.category,
    required this.items,
    required this.onRemove,
  });

  final PassHistoryCategory category;
  final List<WalletPassItem> items;
  final ValueChanged<WalletPassItem> onRemove;

  static const Key dialKey = Key('archive_pass_deck.dial');
  static const Key dateKey = Key('archive_pass_deck.date');

  static Key cardKey(String id) => ValueKey<String>('archive-pass-$id');

  @override
  State<ArchivePassDeck> createState() => ArchivePassDeckState();
}

class ArchivePassDeckState extends State<ArchivePassDeck>
    with TickerProviderStateMixin {
  late final AnimationController _position;
  late final AnimationController _dialEngagement;

  /// The pass under the needle. Held as its own notifier so the dial's slider
  /// semantics rebuild once per pass rather than once per frame of a scrub.
  final ValueNotifier<int> _focused = ValueNotifier<int>(0);

  double _cardStep = 1;
  double _dialWidth = 1;
  double _dragStartX = 0;
  double _dragStartPosition = 0;
  bool _dragging = false;
  int? _lastDetent;
  bool _atBoundary = false;
  Duration _lastDetentAt = Duration.zero;
  final Stopwatch _hapticClock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _position = AnimationController.unbounded(vsync: this)
      ..addListener(_syncFocused);
    _dialEngagement = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 180),
    );
  }

  @override
  void didUpdateWidget(covariant ArchivePassDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sameItemOrder(oldWidget.items, widget.items)) return;

    final int oldIndex = _nearestIndex(oldWidget.items.length);
    final String? selectedId = oldWidget.items.isEmpty
        ? null
        : oldWidget.items[oldIndex].id;
    final int retained = selectedId == null
        ? -1
        : widget.items.indexWhere(
            (WalletPassItem item) => item.id == selectedId,
          );
    final int fallback = _position.value.round().clamp(
      0,
      math.max(0, widget.items.length - 1),
    );
    _position.value = (retained >= 0 ? retained : fallback).toDouble();
    _syncFocused();
  }

  bool _sameItemOrder(
    List<WalletPassItem> previous,
    List<WalletPassItem> next,
  ) {
    if (previous.length != next.length) return false;
    for (int index = 0; index < previous.length; index++) {
      if (previous[index].id != next[index].id) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _position.removeListener(_syncFocused);
    _position.dispose();
    _dialEngagement.dispose();
    _focused.dispose();
    super.dispose();
  }

  void _syncFocused() {
    final int nearest = _nearestIndex(widget.items.length);
    if (_focused.value != nearest) _focused.value = nearest;
  }

  /// Detents are only worth feeling if they can be felt apart. A fast scrub
  /// crosses ticks quicker than the actuator can resolve them, and firing
  /// every one turns a ruler into a buzz.
  static const Duration _minDetentGap = Duration(milliseconds: 28);

  void _detent() {
    final Duration now = _hapticClock.elapsed;
    if (now - _lastDetentAt < _minDetentGap) return;
    _lastDetentAt = now;
    HapticService.select();
  }

  /// The click for arriving at [destination], skipped when the drag already
  /// clicked past that notch on the way there. A detented control is felt as
  /// it passes the notch, not again when it stops moving, and a swipe that
  /// pulses twice a fifth of a second apart reads as a stutter.
  void _landingDetent(double destination) {
    final int detent = destination.round();
    if (detent == _lastDetent) return;
    _lastDetent = detent;
    _detent();
  }

  int _nearestIndex(int count) {
    if (count == 0) return 0;
    return _position.value.round().clamp(0, count - 1);
  }

  void _beginDrag(DragStartDetails details, {required bool dial}) {
    _position.stop();
    _dragging = true;
    _dragStartX = details.globalPosition.dx;
    _dragStartPosition = _position.value;
    _lastDetent = _position.value.round();
    _atBoundary = false;
    if (dial) _dialEngagement.forward();
  }

  void _updateDrag(DragUpdateDetails details, {required double step}) {
    if (widget.items.length < 2) return;
    final double dragDistance = details.globalPosition.dx - _dragStartX;
    final double raw = _dragStartPosition - dragDistance / math.max(step, 1);
    final double last = (widget.items.length - 1).toDouble();

    // A small, progressive boundary give keeps the deck attached to the hand
    // without letting an empty card-sized gap enter the viewport.
    if (raw < 0) {
      _position.value = -_rubberband(-raw);
    } else if (raw > last) {
      _position.value = last + _rubberband(raw - last);
    } else {
      _position.value = raw;
    }

    final int detent = _position.value.round();
    if (detent != _lastDetent) {
      _lastDetent = detent;
      _detent();
    }

    final bool pinned = raw < 0 || raw > last;
    if (pinned != _atBoundary) {
      _atBoundary = pinned;
      if (pinned) HapticService.impact();
    }
  }

  double _rubberband(double overshoot) =>
      (overshoot * 0.28) / (1 + overshoot * 0.8);

  void _handleCardDragStart(DragStartDetails details) {
    _beginDrag(details, dial: false);
  }

  void _handleCardDragUpdate(DragUpdateDetails details) {
    _updateDrag(details, step: _cardStep);
  }

  /// Release speed, in passes per second, above which a drag that stopped
  /// short of halfway still commits to the next pass.
  static const double _flickThreshold = 1.1;

  void _handleCardDragEnd(DragEndDetails details) {
    _dragging = false;
    _atBoundary = false;
    if (widget.items.isEmpty) return;

    final double last = (widget.items.length - 1).toDouble();
    final double indexVelocity =
        (-(details.primaryVelocity ?? 0) / math.max(_cardStep, 1)).clamp(
          -8.0,
          8.0,
        );
    final double resting = _position.value.clamp(0, last);

    // The deck moves one pass per gesture. Distance decides where you land; a
    // flick only decides whether a drag that stopped short still counts.
    // Release velocity is deliberately not projected forward — throwing the
    // deck four passes down the archive loses your place faster than it saves
    // time, and the dial below is the tool for actually travelling.
    int target = resting.round();
    if (indexVelocity.abs() >= _flickThreshold) {
      target = indexVelocity > 0 ? resting.ceil() : resting.floor();
    }

    // Carry only what one pass of travel can absorb, so a hard flick lands
    // firmly rather than overshooting the card and springing back.
    _settleTo(target, velocity: indexVelocity.clamp(-3.0, 3.0));
  }

  void _handleCardDragCancel() {
    _dragging = false;
    _atBoundary = false;
    _settleTo(_nearestIndex(widget.items.length));
  }

  void _handleDialDragStart(DragStartDetails details) {
    _beginDrag(details, dial: true);
    _seekDial(details.localPosition.dx);
  }

  void _handleDialDragUpdate(DragUpdateDetails details) {
    _seekDial(details.localPosition.dx);
  }

  void _seekDial(double x) {
    if (widget.items.length < 2) return;
    _position.value = ArchiveDialPainter.positionAt(
      x,
      _dialWidth,
      widget.items.length,
    );
    final int detent = _position.value.round();
    if (detent != _lastDetent) {
      _lastDetent = detent;
      _detent();
    }
  }

  void _handleDialDragEnd(DragEndDetails details) {
    _dragging = false;
    _atBoundary = false;
    _dialEngagement.reverse();
    _settleTo(_nearestIndex(widget.items.length));
  }

  void _handleDialDragCancel() {
    _dragging = false;
    _atBoundary = false;
    _dialEngagement.reverse();
    _settleTo(_nearestIndex(widget.items.length));
  }

  void _handleDialTapUp(TapUpDetails details) {
    _dialEngagement.reverse();
    if (widget.items.length < 2) return;
    _position.stop();
    _lastDetent = _position.value.round();
    _settleTo(
      ArchiveDialPainter.positionAt(
        details.localPosition.dx,
        _dialWidth,
        widget.items.length,
      ).round(),
    );
  }

  Future<void> _settleTo(int target, {double velocity = 0}) async {
    if (!mounted || widget.items.isEmpty) return;
    final double destination = target
        .clamp(0, widget.items.length - 1)
        .toDouble();
    final bool reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _position.value = destination;
      _landingDetent(destination);
      return;
    }

    // Critically damped and deliberately a touch slower than the old snap.
    // Release velocity still carries through, but cannot kick the deck past
    // several cards and force the renderer to catch up in one frame.
    const SpringDescription spring = SpringDescription(
      mass: 1,
      stiffness: 260,
      damping: 32.25,
    );
    try {
      await _position
          .animateWith(
            SpringSimulation(spring, _position.value, destination, velocity),
          )
          .orCancel;
      if (mounted && !_dragging) {
        // Spring simulations finish inside a tolerance. Pinning the final
        // value removes the sub-pixel drift that otherwise keeps two date
        // labels and two near-centre ticks alive after the deck looks settled.
        _position.value = destination;
        _landingDetent(destination);
      }
    } on TickerCanceled {
      // A new touch intentionally interrupts the spring from its live value.
    }
  }

  void _handleCardTap(int index) {
    if (_dragging) return;
    if (index != _nearestIndex(widget.items.length)) {
      _settleTo(index);
      return;
    }
    _open(widget.items[index]);
  }

  void _open(WalletPassItem item) {
    HapticService.confirm();
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => passDetailScreen(item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double availableHeight = constraints.maxHeight;
        final double dialHeight = math.min(66, availableHeight * 0.095);
        final double dateHeight = math.min(72, availableHeight * 0.105);
        final double textScale = math.max(
          1,
          MediaQuery.textScalerOf(context).scale(13) / 13,
        );
        final double scrubberHeight = math.max(
          dialHeight + dateHeight + 6,
          64 * textScale + 42,
        );
        final double deckHeight = math.max(
          180,
          availableHeight - scrubberHeight - 12,
        );
        final double cardAspect = widget.category == PassHistoryCategory.movie
            ? _MovieArchiveCard.aspectRatio
            : widget.category == PassHistoryCategory.train ||
                  widget.category == PassHistoryCategory.bus
            ? WalletCardMetrics.trainAspect
            : WalletCardMetrics.ticketAspect;
        final double cardWidth = math.min(
          (deckHeight - 20) * cardAspect,
          constraints.maxWidth * 0.86,
        );
        final double resolvedHeight = cardWidth / cardAspect;
        _cardStep = cardWidth * 0.86;
        _dialWidth = constraints.maxWidth;

        return Column(
          children: <Widget>[
            SizedBox(
              height: deckHeight,
              width: double.infinity,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _handleCardDragStart,
                onHorizontalDragUpdate: _handleCardDragUpdate,
                onHorizontalDragEnd: _handleCardDragEnd,
                onHorizontalDragCancel: _handleCardDragCancel,
                child: _CardViewport(
                  categoryLabel: widget.category.label,
                  items: widget.items,
                  position: _position,
                  cardWidth: cardWidth,
                  cardHeight: resolvedHeight,
                  cardStep: _cardStep,
                  onTap: _handleCardTap,
                  onLongPress: (int index) {
                    HapticService.longPress();
                    widget.onRemove(widget.items[index]);
                  },
                ),
              ),
            ),
            SizedBox(
              key: ArchivePassDeck.dialKey,
              height: scrubberHeight,
              width: double.infinity,
              // Dragging the deck and scrubbing the dial are both gestures a
              // screen reader cannot perform, so the dial doubles as the
              // adjustable control that moves through the archive.
              child: ValueListenableBuilder<int>(
                valueListenable: _focused,
                builder: (BuildContext context, int focused, Widget? child) {
                  final int count = widget.items.length;
                  final int last = math.max(0, count - 1);
                  String at(int index) => '${index + 1} of $count';
                  return Semantics(
                    slider: true,
                    label: '${widget.category.label} archive position',
                    value: at(focused),
                    increasedValue: at(math.min(focused + 1, last)),
                    decreasedValue: at(math.max(focused - 1, 0)),
                    onIncrease: focused < last
                        ? () => _settleTo(focused + 1)
                        : null,
                    onDecrease: focused > 0
                        ? () => _settleTo(focused - 1)
                        : null,
                    child: child,
                  );
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onTapDown: (_) => _dialEngagement.forward(),
                  onTapCancel: () => _dialEngagement.reverse(),
                  onTapUp: _handleDialTapUp,
                  onHorizontalDragStart: _handleDialDragStart,
                  onHorizontalDragUpdate: _handleDialDragUpdate,
                  onHorizontalDragEnd: _handleDialDragEnd,
                  onHorizontalDragCancel: _handleDialDragCancel,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: ArchiveDialPainter(
                            itemCount: widget.items.length,
                            progress: _position,
                            engagement: _dialEngagement,
                            brightness: Theme.of(context).brightness,
                          ),
                        ),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: _focused,
                        builder: (context, focused, _) => _DateReadout(
                          key: ArchivePassDeck.dateKey,
                          items: widget.items,
                          index: focused,
                          position: _position,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
          ],
        );
      },
    );
  }
}

class _CardViewport extends StatefulWidget {
  const _CardViewport({
    required this.categoryLabel,
    required this.items,
    required this.position,
    required this.cardWidth,
    required this.cardHeight,
    required this.cardStep,
    required this.onTap,
    required this.onLongPress,
  });

  final String categoryLabel;
  final List<WalletPassItem> items;
  final Animation<double> position;
  final double cardWidth;
  final double cardHeight;
  final double cardStep;
  final ValueChanged<int> onTap;
  final ValueChanged<int> onLongPress;

  @override
  State<_CardViewport> createState() => _CardViewportState();
}

class _CardViewportState extends State<_CardViewport> {
  final Map<int, Widget> _faces = <int, Widget>{};
  late List<int> _visible;
  late int _focused;

  @override
  void initState() {
    super.initState();
    _computeLayoutState();
    widget.position.addListener(_onPositionChanged);
  }

  @override
  void didUpdateWidget(covariant _CardViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.position, widget.position)) {
      oldWidget.position.removeListener(_onPositionChanged);
      widget.position.addListener(_onPositionChanged);
    }
    if (!identical(oldWidget.items, widget.items) ||
        oldWidget.cardWidth != widget.cardWidth ||
        oldWidget.cardHeight != widget.cardHeight) {
      _faces.clear();
    }
    _computeLayoutState();
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPositionChanged);
    super.dispose();
  }

  void _computeLayoutState() {
    if (widget.items.isEmpty) {
      _visible = const <int>[];
      _focused = 0;
      return;
    }
    final double value = widget.position.value;
    _focused = value.round().clamp(0, widget.items.length - 1);
    final int first = math.max(0, (value - 3.4).ceil());
    final int last = math.min(widget.items.length - 1, (value + 3.4).floor());
    _faces.removeWhere((int i, _) => i < first || i > last);
    _visible = <int>[for (int i = first; i <= last; i++) i]
      ..sort((int a, int b) {
        final int byDistance = (b - value).abs().compareTo((a - value).abs());
        return byDistance != 0 ? byDistance : a.compareTo(b);
      });
  }

  void _onPositionChanged() {
    if (widget.items.isEmpty) return;
    final double value = widget.position.value;
    final int nextFocused = value.round().clamp(0, widget.items.length - 1);
    final int first = math.max(0, (value - 3.4).ceil());
    final int last = math.min(widget.items.length - 1, (value + 3.4).floor());
    final List<int> nextVisible = <int>[for (int i = first; i <= last; i++) i]
      ..sort((int a, int b) {
        final int byDistance = (b - value).abs().compareTo((a - value).abs());
        return byDistance != 0 ? byDistance : a.compareTo(b);
      });
    if (nextFocused == _focused && _sameIntList(nextVisible, _visible)) return;
    _faces.removeWhere((int i, _) => i < first || i > last);
    setState(() {
      _focused = nextFocused;
      _visible = nextVisible;
    });
  }

  static bool _sameIntList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Widget _face(int index) => _faces.putIfAbsent(index, () {
    final WalletPassItem item = widget.items[index];
    return RepaintBoundary(
      child: SizedBox(
        key: ArchivePassDeck.cardKey(item.id),
        width: widget.cardWidth,
        height: widget.cardHeight,
        child: _ArchiveCardFace(item: item),
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    return Semantics(
      container: true,
      label:
          '${widget.categoryLabel} archive, ${widget.items.length} ${widget.items.length == 1 ? 'pass' : 'passes'}',
      child: ClipRect(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: <Widget>[
            for (final int index in _visible)
              _PositionedArchiveCard(
                key: ValueKey<String>(
                  'archive-layer-${widget.items[index].id}',
                ),
                item: widget.items[index],
                index: index,
                position: widget.position,
                cardStep: widget.cardStep,
                interactive: index == _focused,
                onTap: () => widget.onTap(index),
                onLongPress: () => widget.onLongPress(index),
                child: _face(index),
              ),
          ],
        ),
      ),
    );
  }
}

class _PositionedArchiveCard extends StatelessWidget {
  const _PositionedArchiveCard({
    super.key,
    required this.item,
    required this.index,
    required this.position,
    required this.cardStep,
    required this.interactive,
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });

  final WalletPassItem item;
  final int index;
  final Animation<double> position;
  final double cardStep;
  final bool interactive;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _ArchiveCardLayer(
      index: index,
      position: position,
      cardStep: cardStep,
      child: Semantics(
        button: interactive,
        hidden: !interactive,
        label: interactive
            ? '${HistoryPassPresentation.title(item)}, '
                  '${HistoryPassPresentation.activityDateLabel(item) ?? 'date unavailable'}'
            : null,
        // Every card the viewport shows takes a tap: a neighbour sitting
        // half in view that quietly ignores one reads as a dead app.
        // Removal stays on the focused card alone, because a long press on
        // a half-covered neighbour is far more likely a mis-grab than an
        // intent to delete.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: interactive ? onLongPress : null,
          child: child,
        ),
      ),
    );
  }
}

/// Paint-only transform + combined dim/opacity layer for each archive card.
///
/// Combines black `srcATop` dimming (`RGB * (1 - dim)`) and opacity (`A * op`)
/// into a single [ColorFilter.matrix] layer (halving GPU saveLayer count vs
/// nested `Opacity` + `ColorFiltered`), and skips the layer completely on the
/// focused hero card (`dim < 0.002 && opacity > 0.998`).
class _ArchiveCardLayer extends SingleChildRenderObjectWidget {
  const _ArchiveCardLayer({
    required this.index,
    required this.position,
    required this.cardStep,
    required super.child,
  });

  final int index;
  final Animation<double> position;
  final double cardStep;

  @override
  _RenderArchiveCard createRenderObject(BuildContext context) =>
      _RenderArchiveCard(index: index, position: position, cardStep: cardStep);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderArchiveCard renderObject,
  ) {
    renderObject
      ..index = index
      ..position = position
      ..cardStep = cardStep;
  }
}

class _RenderArchiveCard extends RenderProxyBox {
  _RenderArchiveCard({
    required int index,
    required Animation<double> position,
    required double cardStep,
  }) : _index = index,
       _position = position,
       _cardStep = cardStep;

  int _index;
  Animation<double> _position;
  double _cardStep;

  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final LayerHandle<ColorFilterLayer> _colorFilterLayer =
      LayerHandle<ColorFilterLayer>();

  set index(int value) {
    if (_index == value) return;
    _index = value;
    markNeedsPaint();
  }

  set position(Animation<double> value) {
    if (identical(_position, value)) return;
    if (attached) _position.removeListener(markNeedsPaint);
    _position = value;
    if (attached) _position.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set cardStep(double value) {
    if (_cardStep == value) return;
    _cardStep = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _position.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _colorFilterLayer.layer = null;
    super.dispose();
  }

  static double _smoothstep(double value) => value * value * (3 - 2 * value);

  ({double dx, double scale, double opacity, double dim}) _metrics() {
    final double signedDistance = _index - _position.value;
    final double distance = signedDistance.abs();
    final double near = _smoothstep(distance.clamp(0.0, 1.0));
    final double far = (distance - 1.0).clamp(0.0, 1.35) / 1.35;
    return (
      dx: signedDistance * _cardStep,
      scale: 1.0 - 0.10 * near - 0.07 * far,
      opacity: (1.0 - 0.44 * near - 0.38 * far).clamp(0.14, 1.0),
      dim: (0.30 * near + 0.16 * far).clamp(0.0, 0.46),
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
    final m = _metrics();
    final Matrix4? transform = _effectiveTransform(m.dx, m.scale);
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
    final m = _metrics();
    final Matrix4? effective = _effectiveTransform(m.dx, m.scale);
    if (effective != null) transform.multiply(effective);
  }

  void _paintFiltered(
    PaintingContext context,
    Offset offset,
    double dim,
    double opacity,
  ) {
    if (dim < 0.002 && opacity > 0.998) {
      _colorFilterLayer.layer = null;
      super.paint(context, offset);
      return;
    }
    final double s = 1.0 - dim;
    final ColorFilter filter = ColorFilter.matrix(<double>[
      s, 0, 0, 0, 0,
      0, s, 0, 0, 0,
      0, 0, s, 0, 0,
      0, 0, 0, opacity, 0,
    ]);
    _colorFilterLayer.layer = context.pushColorFilter(
      offset,
      filter,
      super.paint,
      oldLayer: _colorFilterLayer.layer,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final m = _metrics();
    final Matrix4? transform = _effectiveTransform(m.dx, m.scale);
    if (transform == null) {
      _transformLayer.layer = null;
      _paintFiltered(context, offset, m.dim, m.opacity);
      return;
    }
    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      (PaintingContext innerContext, Offset innerOffset) {
        _paintFiltered(innerContext, innerOffset, m.dim, m.opacity);
      },
      oldLayer: _transformLayer.layer,
    );
  }
}

class _ArchiveCardFace extends StatelessWidget {
  const _ArchiveCardFace({required this.item});

  final WalletPassItem item;

  @override
  Widget build(BuildContext context) {
    if (item case MoviePassItem(:final pass)) {
      return _MovieArchiveCard(pass: pass);
    }
    // Archive keeps the original artwork palette without changing pass status.
    final (:Size canvas, :Widget face) = passFace(
      item,
      useBrandColors: true,
      showShadow: false,
    );
    return WalletCardCanvas(designSize: canvas, child: face);
  }
}

/// Archive movies use the poster-first composition from the supplied reference:
/// generous brand-colour framing, one uninterrupted poster, then the title.
class _MovieArchiveCard extends StatelessWidget {
  const _MovieArchiveCard({required this.pass});

  final MoviePass pass;

  static const double aspectRatio = 0.70;

  @override
  Widget build(BuildContext context) {
    final MovieBrandStyle style = MovieBrandStyle.forPass(
      pass,
      useBrandColors: true,
    );
    const double radius = 28;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: style.bodyGradient,
        ),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: style.glow.withValues(alpha: 0.26),
            blurRadius: 24,
            offset: const Offset(0, 13),
            spreadRadius: -7,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 18,
            offset: const Offset(0, 9),
            spreadRadius: -6,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: MoviePosterArt(
                    pass: pass,
                    fallback: _MoviePosterFallback(style: style),
                  ),
                ),
              ),
              SizedBox(
                height: 76,
                child: Center(
                  child: Text(
                    pass.movieTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.45,
                      height: 1.08,
                      color: Colors.white.withValues(alpha: 0.94),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoviePosterFallback extends StatelessWidget {
  const _MoviePosterFallback({required this.style});

  final MovieBrandStyle style;

  @override
  Widget build(BuildContext context) {
    final String? logo = style.logoAsset;
    return ColoredBox(
      color: const Color(0xFFF7F7F4),
      child: Center(
        child: logo == null
            ? Text(
                'MOVIE',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: const Color(0xFF303034),
                ),
              )
            : Padding(
                padding: const EdgeInsets.all(42),
                child: SvgPicture.asset(
                  logo,
                  fit: BoxFit.contain,
                  colorFilter: ColorFilter.mode(
                    style.bodyGradient.first,
                    BlendMode.srcIn,
                  ),
                ),
              ),
      ),
    );
  }
}

/// A finite ruler: the marker and the touch share the same archive position.
class ArchiveDialPainter extends CustomPainter {
  ArchiveDialPainter({
    required this.itemCount,
    required Animation<double> progress,
    required Animation<double> engagement,
    required this.brightness,
  }) : _progress = progress,
       _engagement = engagement,
       super(repaint: Listenable.merge(<Listenable>[progress, engagement]));

  final int itemCount;
  final Animation<double> _progress;
  final Animation<double> _engagement;
  final Brightness brightness;

  double get position => _progress.value;

  static double _inset(double width) => math.min(24, width / 4);
  static double _span(double width) => math.max(1, width - 2 * _inset(width));
  static double trackY(double height) => height * 0.7;

  static double positionAt(double x, double width, int count) => count < 2
      ? 0
      : ((x - _inset(width)) / _span(width)).clamp(0.0, 1.0) * (count - 1);

  static double markerX(double position, double width, int count) => count < 2
      ? width / 2
      : _inset(width) + _span(width) * (position / (count - 1)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (itemCount == 0) return;
    final double inset = _inset(size.width);
    final double span = _span(size.width);
    final double y = trackY(size.height);
    final double selectedX = markerX(position, size.width, itemCount);
    final Color neutral = AppTheme.ink(brightness);
    final int intervals = math.max(1, (span / 6).round());
    final Paint tickPaint = Paint()
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;

    // Even spacing keeps the ruler quiet in both short and deep archives.
    // Haptics mark actual passes; decorative ticks are not extra stops.
    for (int tick = 0; tick <= intervals; tick++) {
      final double fraction = tick / intervals;
      final double x = inset + span * fraction;
      final double edge = math.min(fraction, 1 - fraction);
      final double fade = (edge / 0.12).clamp(0.0, 1.0);
      final bool major = tick % 5 == 0;
      final double height = major ? 15 : 10;
      final double proximity = (1 - (x - selectedX).abs() / 36).clamp(0.0, 1.0);
      tickPaint.color = neutral.withValues(
        alpha:
            (0.12 + 0.24 * fade + 0.16 * proximity) *
            (itemCount == 1 ? 0.55 : 1),
      );
      canvas.drawLine(
        Offset(x, y - height / 2),
        Offset(x, y + height / 2),
        tickPaint,
      );
    }

    // Keep the archive's coral accent, distinct from the theme's gold accent.
    final Color accent = brightness == Brightness.dark
        ? const Color(0xFFC45C60)
        : const Color(0xFFA84D52);
    final double engaged = Curves.easeOutCubic.transform(_engagement.value);
    final double halfNeedle = 11 + 2 * engaged;
    final Paint needle = Paint()
      ..color = accent
      ..strokeWidth = 2.5 + 0.5 * engaged
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(selectedX, y - halfNeedle),
      Offset(selectedX, y + halfNeedle),
      needle,
    );
  }

  @override
  bool shouldRepaint(covariant ArchiveDialPainter oldDelegate) =>
      oldDelegate.itemCount != itemCount ||
      oldDelegate.brightness != brightness ||
      oldDelegate._progress != _progress ||
      oldDelegate._engagement != _engagement;
}

class _DateReadout extends StatelessWidget {
  const _DateReadout({
    super.key,
    required this.items,
    required this.index,
    required this.position,
  });

  final List<WalletPassItem> items;
  final int index;
  final Animation<double> position;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final _MonthYear date = _MonthYear.of(items[index]);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double textScale = math.max(
      1,
      MediaQuery.textScalerOf(context).scale(13) / 13,
    );

    return Semantics(
      container: true,
      liveRegion: true,
      label: '${date.spoken}, pass ${index + 1} of ${items.length}',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;
            final double badgeWidth = math.min(width - 32, 108 * textScale);
            final double badgeHeight = 32 * textScale;
            final double y = ArchiveDialPainter.trackY(constraints.maxHeight);
            return Stack(
              children: <Widget>[
                Positioned(
                  left: 0,
                  width: badgeWidth,
                  height: badgeHeight,
                  bottom: constraints.maxHeight - y + 20,
                  child: _DialBadgeSlide(
                    position: position,
                    width: width,
                    badgeWidth: badgeWidth,
                    itemCount: items.length,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTheme.elevated(scheme.brightness),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                        border: Border.all(color: AppTokens.separator(scheme)),
                      ),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              date.month,
                              style: AppFonts.ui(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              date.year,
                              style: AppFonts.ui(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                fontFeatures: AppFonts.tabular,
                                color: AppTokens.secondaryLabel(scheme),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: y + 18,
                  child: Text(
                    '${index + 1} / ${items.length}',
                    textAlign: TextAlign.center,
                    style: AppFonts.ui(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      fontFeatures: AppFonts.tabular,
                      color: AppTokens.secondaryLabel(scheme),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

@immutable
class _MonthYear {
  const _MonthYear(this.month, this.year, this.spoken);

  final String month;
  final String year;
  final String spoken;

  factory _MonthYear.of(WalletPassItem item) {
    final DateTime? date = PassActivityDate.of(item);
    if (date == null) {
      return const _MonthYear('DATE', 'UNKNOWN', 'Date unknown');
    }
    return _MonthYear(
      DateNames.monthsShort[date.month - 1].toUpperCase(),
      '${date.year}',
      PassActivityDate.monthLabel(date),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _MonthYear && month == other.month && year == other.year;

  @override
  int get hashCode => Object.hash(month, year);
}

class _DialBadgeSlide extends SingleChildRenderObjectWidget {
  const _DialBadgeSlide({
    required this.position,
    required this.width,
    required this.badgeWidth,
    required this.itemCount,
    required super.child,
  });

  final Animation<double> position;
  final double width;
  final double badgeWidth;
  final int itemCount;

  @override
  _RenderDialBadgeSlide createRenderObject(BuildContext context) =>
      _RenderDialBadgeSlide(
        position: position,
        width: width,
        badgeWidth: badgeWidth,
        itemCount: itemCount,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderDialBadgeSlide renderObject,
  ) {
    renderObject
      ..position = position
      ..width = width
      ..badgeWidth = badgeWidth
      ..itemCount = itemCount;
  }
}

class _RenderDialBadgeSlide extends RenderProxyBox {
  _RenderDialBadgeSlide({
    required Animation<double> position,
    required double width,
    required double badgeWidth,
    required int itemCount,
  }) : _position = position,
       _width = width,
       _badgeWidth = badgeWidth,
       _itemCount = itemCount;

  Animation<double> _position;
  double _width;
  double _badgeWidth;
  int _itemCount;
  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();

  set position(Animation<double> value) {
    if (identical(_position, value)) return;
    if (attached) _position.removeListener(markNeedsPaint);
    _position = value;
    if (attached) _position.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set width(double value) {
    if (_width == value) return;
    _width = value;
    markNeedsPaint();
  }

  set badgeWidth(double value) {
    if (_badgeWidth == value) return;
    _badgeWidth = value;
    markNeedsPaint();
  }

  set itemCount(int value) {
    if (_itemCount == value) return;
    _itemCount = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _position.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    super.dispose();
  }

  double get _left {
    final double x = ArchiveDialPainter.markerX(
      _position.value,
      _width,
      _itemCount,
    );
    return (x - _badgeWidth / 2).clamp(
      16.0,
      math.max(16.0, _width - 16.0 - _badgeWidth),
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.translateByDouble(_left, 0.0, 0.0, 1.0);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final Matrix4 m = Matrix4.translationValues(_left, 0.0, 0.0);
    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      m,
      super.paint,
      oldLayer: _transformLayer.layer,
    );
  }
}
