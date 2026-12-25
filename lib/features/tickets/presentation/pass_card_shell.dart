import 'package:flutter/material.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/wallet/wallet_card_metrics.dart';

/// Press shell around a pass face in the carousel: dips under the finger, opens
/// [detailBuilder] on tap.
///
/// The defaults are the train canvas inset to the movie glance card's 94%, so
/// every pass in the carousel shares one width. The face is a fixed canvas, so
/// the whole box scales rather than the layout reflowing narrower.
class PassCardShell extends StatefulWidget {
  const PassCardShell({
    super.key,
    required this.face,
    required this.detailBuilder,
    this.onLongPress,
    this.aspect = WalletCardMetrics.trainAspect,
    this.canvas = WalletCardMetrics.trainCanvas,
    this.widthFactor = 0.94,
  });

  final Widget face;
  final WidgetBuilder detailBuilder;
  final VoidCallback? onLongPress;
  final double aspect;
  final Size canvas;
  final double widthFactor;

  @override
  State<PassCardShell> createState() => _PassCardShellState();
}

class _PassCardShellState extends State<PassCardShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressCtrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _pressCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _scaleAnim = Tween<double>(
      begin: 1.0,
      end: 0.975,
    ).animate(CurvedAnimation(parent: _pressCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _pressCtrl.dispose();
    super.dispose();
  }

  void _openDetail() {
    HapticService.confirm();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext context) => widget.detailBuilder(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size card =
            WalletCardMetrics.resolve(constraints, widget.aspect) *
            widget.widthFactor;
        return GestureDetector(
          onTapDown: (_) => _pressCtrl.forward(),
          onTapUp: (_) => _pressCtrl.reverse(),
          onTapCancel: () => _pressCtrl.reverse(),
          onTap: _openDetail,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  _pressCtrl.reverse();
                  HapticService.longPress();
                  SoundService.longPress();
                  widget.onLongPress!();
                },
          child: ScaleTransition(
            scale: _scaleAnim,
            child: SizedBox(
              width: card.width,
              height: card.height,
              child: WalletCardCanvas(
                designSize: widget.canvas,
                child: widget.face,
              ),
            ),
          ),
        );
      },
    );
  }
}
