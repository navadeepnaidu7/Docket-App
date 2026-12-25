import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A slow looping drift that advances at a fixed low rate, on a timer.
///
/// Ambient light takes many seconds to cross a surface, and its falloff is far
/// wider than the pixel or two it covers between steps, so the eye cannot tell
/// it from motion drawn on every vsync.
///
/// This must not be an [AnimationController]. A running controller asks for a
/// frame on every vsync, and every frame is composited and rasterised in full
/// even when nothing repainted: the framework always submits a scene. With
/// controllers looping forever, the wallet never went idle. On a 120Hz panel it
/// sent ~100 full frames a second at ~10ms of raster each, over the 8.3ms
/// budget, so the GPU had no headroom left for a tab switch or a swipe. A timer
/// asks for a frame only when the value actually moves.
///
/// Every running clock steps on one shared beat. Two surfaces on their own
/// timers would interleave and ask for twice the frames.
///
/// Only *ambient* motion belongs here. Anything that follows a finger, enters
/// or leaves has to land on the frame it happens on, so it stays on a ticker.
class DriftClock extends ChangeNotifier {
  static const int hz = 20;
  static final Set<DriftClock> _running = <DriftClock>{};
  static Timer? _beat;

  int _step = 0;

  bool get isRunning => _running.contains(this);

  /// Time spent running, in seconds.
  double get seconds => _step / hz;

  /// Position within a repeating loop of [period], from 0 up to 1.
  double loop(Duration period) {
    final int steps = period.inMilliseconds * hz ~/ 1000;
    return (_step % steps) / steps;
  }

  void start() {
    _running.add(this);
    _beat ??= Timer.periodic(
      const Duration(milliseconds: 1000 ~/ hz),
      (_) => _tickAll(),
    );
  }

  /// Pauses where it is; [start] resumes from the same point.
  void stop() {
    _running.remove(this);
    if (_running.isNotEmpty) return;
    _beat?.cancel();
    _beat = null;
  }

  /// Stops and returns to the start of the loop.
  void reset() {
    stop();
    if (_step != 0) {
      _step = 0;
      notifyListeners();
    }
  }

  static void _tickAll() {
    // A listener may stop or dispose a clock, so step over a copy.
    for (final DriftClock clock in _running.toList(growable: false)) {
      if (!clock.isRunning) continue;
      clock._step++;
      clock.notifyListeners();
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// Owns a [DriftClock] that runs only while it can be seen.
///
/// Timers do not see [TickerMode], the app lifecycle or reduced motion on their
/// own, so this pauses for the first two and rests at the start for the third.
mixin AmbientDrift<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  final DriftClock drift = DriftClock();
  ValueListenable<TickerModeData>? _tickerMode;
  bool _reducedMotion = false;

  /// Whether this surface has a reason to move, beyond being visible. Call
  /// [syncDrift] when the answer changes.
  bool get wantsDrift => true;

  void syncDrift() {
    if (!mounted) return;
    final AppLifecycleState? state = WidgetsBinding.instance.lifecycleState;
    final bool run =
        !_reducedMotion &&
        (state == null || state == AppLifecycleState.resumed) &&
        (_tickerMode?.value.enabled ?? true) &&
        wantsDrift;
    run ? drift.start() : drift.stop();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ValueListenable<TickerModeData> tickerMode =
        TickerMode.getValuesNotifier(context);
    if (!identical(tickerMode, _tickerMode)) {
      _tickerMode?.removeListener(syncDrift);
      _tickerMode = tickerMode..addListener(syncDrift);
    }
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _reducedMotion ? drift.reset() : syncDrift();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => syncDrift();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickerMode?.removeListener(syncDrift);
    drift.dispose();
    super.dispose();
  }
}
