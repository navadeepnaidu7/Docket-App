import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Applies [RollPageStack] 3D perspective, scale, parallax, and fade during
/// [PageView] scroll via a paint-only [RenderObject] — **zero widget rebuilds
/// and zero layout passes per scroll frame**, pushing an [OpacityLayer] only
/// when the card is actually fading out (`alpha < 255`).
class RollingCardPage extends StatelessWidget {
  const RollingCardPage({
    super.key,
    required this.controller,
    required this.index,
    required this.padding,
    required this.child,
  });

  final PageController controller;
  final int index;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Center(
        child: _RollingCardLayer(
          controller: controller,
          index: index,
          viewportHeight: MediaQuery.sizeOf(context).height,
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

class _RollingCardLayer extends SingleChildRenderObjectWidget {
  const _RollingCardLayer({
    required this.controller,
    required this.index,
    required this.viewportHeight,
    required super.child,
  });

  final PageController controller;
  final int index;
  final double viewportHeight;

  @override
  _RenderRollingCard createRenderObject(BuildContext context) {
    return _RenderRollingCard(
      controller: controller,
      index: index,
      viewportHeight: viewportHeight,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderRollingCard renderObject,
  ) {
    renderObject
      ..controller = controller
      ..index = index
      ..viewportHeight = viewportHeight;
  }
}

class _RenderRollingCard extends RenderProxyBox {
  _RenderRollingCard({
    required PageController controller,
    required int index,
    required double viewportHeight,
  }) : _controller = controller,
       _index = index,
       _viewportHeight = viewportHeight;

  PageController _controller;
  int _index;
  double _viewportHeight;

  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final LayerHandle<OpacityLayer> _opacityLayer = LayerHandle<OpacityLayer>();

  set controller(PageController value) {
    if (identical(_controller, value)) return;
    if (attached) _controller.removeListener(markNeedsPaint);
    _controller = value;
    if (attached) _controller.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set index(int value) {
    if (_index == value) return;
    _index = value;
    markNeedsPaint();
  }

  set viewportHeight(double value) {
    if (_viewportHeight == value) return;
    _viewportHeight = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _controller.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _opacityLayer.layer = null;
    super.dispose();
  }

  double get _delta {
    final double page = _controller.hasClients
        ? (_controller.page ?? _controller.initialPage.toDouble())
        : _controller.initialPage.toDouble();
    return (page - _index).clamp(-1.0, 1.0);
  }

  Matrix4? _effectiveTransform(double delta) {
    if (delta == 0.0) return null;
    final bool isLeaving = delta < 0;
    final double absDelta = delta.abs();
    final double scale = 1.0 - (absDelta * 0.12).clamp(0.0, 1.0);
    final double tilt = delta * 0.25;
    final double translateY = isLeaving
        ? -delta * _viewportHeight * 0.4
        : delta * 40.0;

    final Offset origin = isLeaving
        ? Alignment.bottomCenter.alongSize(size)
        : Alignment.topCenter.alongSize(size);
    final Matrix4 m = Matrix4.identity()
      ..translateByDouble(origin.dx, origin.dy, 0.0, 1.0)
      ..setEntry(3, 2, 0.0015)
      ..translateByDouble(0.0, translateY, 0.0, 1.0)
      ..rotateX(tilt)
      ..scaleByDouble(scale, scale, 1.0, 1.0)
      ..translateByDouble(-origin.dx, -origin.dy, 0.0, 1.0);
    return m;
  }

  int _alphaFor(double delta) {
    if (delta >= 0) return 255;
    final double opacity = (1.0 - delta.abs() * 1.5).clamp(0.0, 1.0);
    return (opacity * 255.0).round();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final double delta = _delta;
    final Matrix4? transform = _effectiveTransform(delta);
    if (transform == null) {
      return super.hitTest(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: transform,
      position: position,
      hitTest: (BoxHitTestResult result, Offset position) {
        return super.hitTest(result, position: position);
      },
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final Matrix4? effective = _effectiveTransform(_delta);
    if (effective != null) {
      transform.multiply(effective);
    }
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
    final double delta = _delta;
    final int alpha = _alphaFor(delta);
    if (alpha <= 0) {
      _opacityLayer.layer = null;
      _transformLayer.layer = null;
      return;
    }
    final Matrix4? transform = _effectiveTransform(delta);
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
