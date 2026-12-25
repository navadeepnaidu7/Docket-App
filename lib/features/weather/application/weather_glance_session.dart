import 'dart:async';

import 'package:flutter/foundation.dart';

enum WeatherGlancePhase { idle, weather, upcoming }

/// Owns the short glance's timing, independently of network and drag motion.
class WeatherGlanceSession extends ChangeNotifier {
  WeatherGlanceSession({required this.onClose});

  final VoidCallback onClose;
  Timer? _upcoming;
  Timer? _closing;
  WeatherGlancePhase _phase = WeatherGlancePhase.idle;
  bool _refreshing = false;
  bool _paused = false;
  bool _showUpcoming = false;

  WeatherGlancePhase get phase => _phase;
  // Retain the last content while the closing glide runs; do not flash back
  // to weather underneath an outgoing event.
  bool get showUpcoming => _showUpcoming;
  bool get isShowing => _phase != WeatherGlancePhase.idle;

  void openedManually() {
    _paused = false;
    _setPhase(WeatherGlancePhase.weather);
    if (!_refreshing) _startReadingTime();
  }

  void setRefreshing(bool refreshing) {
    if (_refreshing == refreshing) return;
    _refreshing = refreshing;
    _cancelReadingTime();
    if (!isShowing) return;
    if (refreshing) {
      _setPhase(WeatherGlancePhase.weather);
    } else if (!_paused) {
      _startReadingTime();
    }
  }

  /// Touch and navigation take priority over any scheduled movement.
  void pause() {
    _cancelReadingTime();
    _paused = true;
  }

  void resume() {
    _paused = false;
    if (isShowing && !_refreshing) _startReadingTime();
  }

  void _startReadingTime() {
    _cancelReadingTime();
    _upcoming = Timer(const Duration(seconds: 3), () {
      _setPhase(WeatherGlancePhase.upcoming);
    });
    _closing = Timer(const Duration(seconds: 7), () {
      cancel();
      onClose();
    });
  }

  void _cancelReadingTime() {
    _upcoming?.cancel();
    _closing?.cancel();
  }

  void cancel() {
    _cancelReadingTime();
    _paused = false;
    _setPhase(WeatherGlancePhase.idle);
  }

  void _setPhase(WeatherGlancePhase phase) {
    if (_phase == phase) return;
    _phase = phase;
    if (phase == WeatherGlancePhase.weather) _showUpcoming = false;
    if (phase == WeatherGlancePhase.upcoming) _showUpcoming = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelReadingTime();
    super.dispose();
  }
}
