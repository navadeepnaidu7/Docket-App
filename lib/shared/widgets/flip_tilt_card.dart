import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics/haptic_service.dart';
import '../../core/sound/sound_service.dart';
import '../../core/wallet/wallet_backdrop_tilt.dart';
import '../../core/wallet/wallet_card_metrics.dart';
import 'card_touch_layer.dart';

/// Wallet document shell: tilts in 3D under a drag, flips over on a tap.
class FlipTiltCard extends StatefulWidget {
  const FlipTiltCard({
    super.key,
    required this.aspect,
    required this.content,
    required this.front,
    required this.back,
    required this.sheen,
    this.identity,
    this.lazyBack = false,
    this.onLongPress,
    this.backdropTilt,
  });

  final double aspect;

  /// What the faces draw. They are built once and kept until this changes, so
  /// a parent rebuild never re-lays them out.
  final Object content;
  final Widget Function() front;
  final Widget Function() back;

  /// Light over both faces, moving with the tilt.
  final Widget Function(double tiltX, double tiltY) sheen;

  /// Turns the card face up again when it changes.
  final Object? identity;

  /// Builds the back on the first flip rather than with the front.
  final bool lazyBack;
  final VoidCallback? onLongPress;
  final WalletBackdropTilt? backdropTilt;

  @override
  State<FlipTiltCard> createState() => _FlipTiltCardState();
}

class _FlipTiltCardState extends State<FlipTiltCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipCtrl;
  late final Animation<double> _flipAnim;
  bool _showBack = false;
  late bool _backMounted = !widget.lazyBack;
  bool _dragging = false;

  final ValueNotifier<double> _tiltX = ValueNotifier<double>(0);
  final ValueNotifier<double> _tiltY = ValueNotifier<double>(0);
  late final Listenable _tilt = Listenable.merge(<Listenable>[_tiltX, _tiltY]);

  late Widget _front;
  late Widget _back;

  @override
  void initState() {
    super.initState();
    _flipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _flipAnim = CurvedAnimation(
      parent: _flipCtrl,
      curve: Curves.easeInOutCubic,
    );
    _buildFaces();
  }

  void _buildFaces() {
    _front = RepaintBoundary(child: widget.front());
    _back = RepaintBoundary(child: widget.back());
  }

  @override
  void didUpdateWidget(covariant FlipTiltCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) _buildFaces();
    if (oldWidget.identity != widget.identity && _showBack) {
      _flipCtrl.reset();
      _showBack = false;
    }
  }

  @override
  void dispose() {
    _flipCtrl.dispose();
    _tiltX.dispose();
    _tiltY.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (_dragging) return;
    if (!_backMounted) setState(() => _backMounted = true);
    HapticService.flip();
    SoundService.flip();
    if (_showBack) {
      _flipCtrl.reverse();
    } else {
      _flipCtrl.forward();
    }
    _showBack = !_showBack;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Honour both axes: deriving height from width alone produced cards
        // taller than the viewport in landscape and on short screens.
        final Size card = WalletCardMetrics.resolve(constraints, widget.aspect);

        return SizedBox(
          width: card.width,
          height: card.height,
          child: CardTouchLayer(
            tiltX: _tiltX,
            tiltY: _tiltY,
            backdropTilt: widget.backdropTilt,
            onTap: _handleTap,
            onDragStateChanged: (bool dragging) => _dragging = dragging,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    HapticService.longPress();
                    SoundService.longPress();
                    widget.onLongPress!();
                  },
            child: AnimatedBuilder(
              animation: _flipAnim,
              builder: (BuildContext context, _) {
                final double angle = _flipAnim.value * math.pi;
                final bool isBack = angle > math.pi / 2;
                // Dips away from the viewer halfway round.
                final double scale = 1.0 - 0.08 * math.sin(angle);

                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.001)
                    ..scaleByDouble(scale, scale, 1.0, 1.0)
                    ..rotateY(angle),
                  child: AnimatedBuilder(
                    animation: _tilt,
                    builder: (BuildContext context, Widget? faces) => Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..rotateX(_tiltX.value * 0.14)
                        ..rotateY(_tiltY.value * 0.14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          faces!,
                          Positioned.fill(
                            child: IgnorePointer(
                              child: widget.sheen(_tiltX.value, _tiltY.value),
                            ),
                          ),
                        ],
                      ),
                    ),
                    child: IndexedStack(
                      index: isBack ? 0 : 1,
                      sizing: StackFit.expand,
                      children: <Widget>[
                        Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.rotationY(math.pi),
                          child: _backMounted ? _back : const SizedBox.expand(),
                        ),
                        _front,
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
