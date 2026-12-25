import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/ids/presentation/id_incoming_imports.dart';
import 'features/notifications/presentation/notification_runtime.dart';

class DocketApp extends ConsumerStatefulWidget {
  final bool hasSeenOnboarding;
  const DocketApp({super.key, required this.hasSeenOnboarding});

  @override
  ConsumerState<DocketApp> createState() => _DocketAppState();
}

class _DocketAppState extends ConsumerState<DocketApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Smooth cross-fade dissolve from the previous theme frame to the next.
  static const Duration _kThemeAnimDuration = Duration(milliseconds: 360);

  late final AnimationController _anim;
  late final CurvedAnimation _curved;
  late final Animation<double> _fadeOut;

  late Brightness _targetBrightness;
  late ThemeData _activeTheme;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey _snapshotKey = GlobalKey();
  final ValueNotifier<ui.Image?> _snapshot = ValueNotifier<ui.Image?>(null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // main has already loaded the saved mode. Start at that endpoint instead
    // of playing a device-theme → saved-theme transition during launch.
    _targetBrightness = _brightnessForMode(ref.read(resolvedThemeModeProvider));
    _activeTheme = _themeFor(_targetBrightness);

    _anim = AnimationController(vsync: this, duration: _kThemeAnimDuration)
      ..addStatusListener(_handleAnimStatus);
    _curved = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeInOutCubicEmphasized,
    );
    _fadeOut = ReverseAnimation(_curved);
    _anim.value = 1.0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _anim.removeStatusListener(_handleAnimStatus);
    _curved.dispose();
    _anim.dispose();
    _clearSnapshot();
    _snapshot.dispose();
    super.dispose();
  }

  void _handleAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _clearSnapshot();
    }
  }

  void _clearSnapshot() {
    final ui.Image? old = _snapshot.value;
    if (old == null) return;
    _snapshot.value = null;
    old.dispose();
  }

  ThemeData _themeFor(Brightness brightness) =>
      brightness == Brightness.dark ? AppTheme.darkTheme : AppTheme.lightTheme;

  Brightness _brightnessForMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    };
  }

  ui.Image? _captureCurrentFrame() {
    if (WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations) {
      return null;
    }
    final BuildContext? boundaryCtx = _snapshotKey.currentContext;
    if (boundaryCtx == null) return null;
    final RenderObject? ro = boundaryCtx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.debugNeedsPaint) {
      return null;
    }
    try {
      final double dpr = math.min(
        View.of(boundaryCtx).devicePixelRatio,
        2.0,
      );
      return ro.toImageSync(pixelRatio: dpr);
    } catch (_) {
      return null;
    }
  }

  void _animateToBrightness(Brightness next) {
    if (next == _targetBrightness) return;

    // Capture the exact rendered frame of the outgoing theme once, switch
    // ThemeData once underneath, and dissolve the frozen GPU texture out with
    // zero per-frame ThemeData.lerp walks and zero full-tree rebuilds.
    final ui.Image? captured = _captureCurrentFrame();
    final ui.Image? previous = _snapshot.value;
    _snapshot.value = captured;
    previous?.dispose();

    setState(() {
      _targetBrightness = next;
      _activeTheme = _themeFor(next);
    });

    if (captured != null) {
      _anim.forward(from: 0);
    } else {
      _anim.value = 1.0;
    }
  }

  void _syncToMode(ThemeMode mode) {
    _animateToBrightness(_brightnessForMode(mode));
  }

  @override
  void didChangePlatformBrightness() {
    final ThemeMode mode = ref.read(resolvedThemeModeProvider);
    if (mode == ThemeMode.system) {
      _animateToBrightness(
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
      );
    }
  }

  SystemUiOverlayStyle _overlayFor(ThemeData theme) {
    return AppTheme.systemOverlayStyleFor(brightness: theme.brightness);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeMode mode = ref.watch(resolvedThemeModeProvider);

    // Drive transition when the user changes Light / Dark / Device / Schedule.
    ref.listen<ThemeMode>(resolvedThemeModeProvider, (
      ThemeMode? prev,
      ThemeMode next,
    ) {
      _syncToMode(next);
    });

    // Catch first frame / load completion if mode brightness differs from start.
    final Brightness desired = _brightnessForMode(mode);
    if (desired != _targetBrightness && !_anim.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncToMode(mode);
      });
    }

    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: <Widget>[
        RepaintBoundary(
          key: _snapshotKey,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: _overlayFor(_activeTheme),
            child: MaterialApp(
              navigatorKey: _navigatorKey,
              debugShowCheckedModeBanner: false,
              title: 'Docket',
              // Single static endpoint theme — avoids MaterialApp's binary snap
              // while letting the GPU snapshot dissolve cleanly overhead.
              theme: _activeTheme,
              darkTheme: _activeTheme,
              themeMode: ThemeMode.light,
              themeAnimationDuration: Duration.zero,
              builder: (BuildContext context, Widget? child) {
                if (child == null) return const SizedBox.shrink();
                return NotificationRuntime(
                  navigatorKey: _navigatorKey,
                  walletReady: widget.hasSeenOnboarding,
                  child: IdIncomingImports(
                    navigatorKey: _navigatorKey,
                    child: child,
                  ),
                );
              },
              home: widget.hasSeenOnboarding
                  ? const DashboardScreen()
                  : const OnboardingScreen(),
            ),
          ),
        ),
        ValueListenableBuilder<ui.Image?>(
          valueListenable: _snapshot,
          builder: (BuildContext context, ui.Image? image, Widget? _) {
            if (image == null) return const SizedBox.shrink();
            return IgnorePointer(
              child: FadeTransition(
                opacity: _fadeOut,
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
