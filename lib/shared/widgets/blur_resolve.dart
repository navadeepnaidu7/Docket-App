import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Brings [child] into focus as [amount] goes from 0 to 1: it fades in, rises
/// by [rise] and sharpens from a blur of [sigma].
class BlurResolve extends StatelessWidget {
  const BlurResolve({
    super.key,
    required this.amount,
    required this.child,
    this.rise = 10,
    this.sigma = 9,
  });

  final double amount;
  final double rise;
  final double sigma;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double a = amount.clamp(0.0, 1.0);
    final double blur = (1 - a) * sigma;
    return Opacity(
      opacity: a,
      child: Transform.translate(
        offset: Offset(0, (1 - a) * rise),
        child: ImageFiltered(
          enabled: blur > 0.1,
          imageFilter: ui.ImageFilter.blur(
            sigmaX: blur,
            sigmaY: blur,
            tileMode: TileMode.decal,
          ),
          child: child,
        ),
      ),
    );
  }
}
