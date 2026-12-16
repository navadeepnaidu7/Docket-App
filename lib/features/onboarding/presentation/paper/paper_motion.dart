import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// Motion primitives for the paper sky. Everything is a pure function of a
/// time or a progress value, so a frame can be rebuilt from scratch while the
/// user scrubs and nothing drifts out of sync.
abstract final class PaperMotion {
  /// Position of an underdamped spring released at t = 0, travelling 0 to 1.
  /// [damping] below 1 overshoots; [period] is the undamped period in seconds.
  static double spring(double t, {double damping = 0.62, double period = 0.6}) {
    if (t <= 0) return 0;
    final double w = 2 * math.pi / period;
    final double wd = w * math.sqrt(1 - damping * damping);
    final double decay = math.exp(-damping * w * t);
    return 1 - decay * (math.cos(wd * t) + (damping * w / wd) * math.sin(wd * t));
  }

  /// 0 to 1 across [start, start + duration].
  static double window(double t, double start, double duration) {
    return ((t - start) / duration).clamp(0.0, 1.0);
  }

  /// How present a scene is: 1 when the camera rests on it, 0 a page away.
  static double presence(double local) => (1 - local.abs()).clamp(0.0, 1.0);

  /// A decaying swing, as a hung object settles after landing.
  static double swing(double t, {double amplitude = 0.2, double rate = 2.4}) {
    if (t <= 0) return 0;
    return amplitude * math.exp(-rate * t) * math.sin(10 * t);
  }

  static const Cubic flood = Cubic(0.65, 0, 0.35, 1);
  static const Cubic settle = Cubic(0.22, 1, 0.36, 1);
}
