import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// Motion primitives for the graphite onboarding. Everything is a pure
/// function of time or progress, so any frame can be rebuilt from scratch
/// while the user scrubs between pages.
abstract final class GraphiteMotion {
  static const Cubic out = Cubic(0.22, 1, 0.36, 1);
  static const Cubic inOut = Cubic(0.65, 0, 0.35, 1);

  // The completion copy follows the last stroke, even if the check is retimed.
  static const double checkStart = 2.68;
  static const double checkDuration = 0.6;
  static const double checkEnd = checkStart + checkDuration;

  /// 0 to 1 across `start .. start + duration`, shaped by [curve].
  static double at(
    double t,
    double start,
    double duration, [
    Curve curve = out,
  ]) => curve.transform(((t - start) / duration).clamp(0.0, 1.0));

  /// An underdamped spring released at t = 0, travelling 0 to 1.
  static double spring(double t, {double damping = 0.7, double period = 0.6}) {
    if (t <= 0) return 0;
    final double w = 2 * math.pi / period;
    final double wd = w * math.sqrt(1 - damping * damping);
    return 1 -
        math.exp(-damping * w * t) *
            (math.cos(wd * t) + (damping * w / wd) * math.sin(wd * t));
  }

  static double mix(double a, double b, double t) => a + (b - a) * t;

  static double smoothstep(double a, double b, double x) {
    final double t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
