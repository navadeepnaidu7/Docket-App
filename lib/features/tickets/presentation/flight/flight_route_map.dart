import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/flight_geo.dart';
import '../../domain/flight_format.dart';
import '../../domain/flight_pass_models.dart';
import 'flight_aircraft_painter.dart';
import 'flight_map_land.dart';
import 'flight_tones.dart';

/// The Updates tab's map: India in dots, each lit by the real sun at that
/// place and time, the route bowed like a great circle, and the aircraft where
/// it last reported itself.
///
/// Coastlines only, never a national border. Draws nothing for an airport the
/// map does not cover; the rest of the tab stands without it. Spec in
/// `docs/features/flight-pass-design.md`.
class FlightRouteMap extends StatefulWidget {
  const FlightRouteMap({super.key, required this.pass, required this.now});

  final FlightPass pass;
  final DateTime now;

  /// Whether [pass] can be drawn: both airports known and on the map.
  static bool canDraw(FlightPass pass) {
    final GeoPoint? a = pass.origin.resolvedLocation;
    final GeoPoint? b = pass.destination.resolvedLocation;
    return a != null && b != null && _onMap(_project(a)) && _onMap(_project(b));
  }

  /// Exposed for benchmarks to measure land solar shading recomputation.
  static int computeShadingBucketCountForTest(DateTime now, int stride) {
    final _Shading s = _Shading.computeFresh(now, stride);
    var total = 0;
    for (final b in s.lit) {
      total += b.length >> 1;
    }
    for (final b in s.dusk) {
      total += b.length >> 1;
    }
    return total;
  }

  @override
  State<FlightRouteMap> createState() => _FlightRouteMapState();
}

class _FlightRouteMapState extends State<FlightRouteMap>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final BackdropKey _chipBackdrop = BackdropKey();
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(FlightRouteMap old) {
    super.didUpdateWidget(old);
    _syncPulse();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPulse();
  }

  bool get _tracking {
    final FlightLive? live = widget.pass.live;
    return live?.position != null && !(live!.state.hasLanded);
  }

  void _syncPulse() {
    final bool run =
        _tracking && _foreground && !MediaQuery.disableAnimationsOf(context);
    if (run && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!run && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!FlightRouteMap.canDraw(widget.pass)) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final _MapColors colors = _MapColors(
      isDark: isDark,
      card: isDark ? AppTheme.elevated(Brightness.dark) : Colors.white,
      ink: theme.colorScheme.onSurface,
      tones: FlightTones(isDark: isDark),
    );
    final FlightPass p = widget.pass;
    final FlightLive? live = p.live;
    final _RouteGeom geom = _RouteGeom.fromPass(p);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: FlightMapLand.width / FlightMapLand.height,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // Static map layer (sea, solar-shaded land dots, route, airport
            // tags): cached in its own RepaintBoundary so the 60-120fps pulse
            // never repaints thousands of dots or lays out text.
            RepaintBoundary(
              child: CustomPaint(
                painter: _StaticRoutePainter(
                  pass: p,
                  geom: geom,
                  now: widget.now,
                  colors: colors,
                ),
              ),
            ),
            // Dynamic aircraft & pulse layer: only 1 circle + 3 cached paths
            // per frame when live tracking is active.
            if (geom.hasPlane)
              RepaintBoundary(
                child: CustomPaint(
                  painter: _PlaneOverlayPainter(
                    geom: geom,
                    colors: colors,
                    pulse: _pulse,
                    pulsing: !geom.landed,
                  ),
                ),
              ),
            Positioned(
              left: 12,
              top: 12,
              right: 12,
              // The chips never overlap, so they can share one blur pass.
              child: BackdropGroup(
                backdropKey: _chipBackdrop,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _chips(p, live, colors),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _chips(FlightPass p, FlightLive? live, _MapColors colors) {
    final GeoPoint? at = live?.position;
    if (live != null && live.state.hasLanded) {
      return <Widget>[_MapChip(colors: colors, text: 'Landed')];
    }
    if (at == null) {
      final bool before =
          p.departAt != null && widget.now.isBefore(p.departAt!.instant);
      return <Widget>[
        _MapChip(
          colors: colors,
          text: before
              ? 'Tracking starts 30 min before departure'
              : 'Not tracking this flight',
        ),
      ];
    }
    return <Widget>[
      _MapChip(colors: colors, text: 'Live', dot: colors.tones.green),
      if (live!.groundSpeedKt case final int kt when kt > 0)
        _MapChip(colors: colors, text: '$kt', unit: 'kt'),
      if (live.altitudeFt case final int ft when ft > 0)
        _MapChip(colors: colors, text: FlightFormat.thousands(ft), unit: 'ft'),
    ];
  }
}

class _MapColors {
  const _MapColors({
    required this.isDark,
    required this.card,
    required this.ink,
    required this.tones,
  });

  final bool isDark;
  final Color card;
  final Color ink;
  final FlightTones tones;

  Color get sea => isDark ? const Color(0xFF101216) : const Color(0xFFECE8DF);
  Color get day => isDark ? const Color(0xFF7C8699) : const Color(0xFFBDB6A7);
  Color get night => isDark ? const Color(0xFF3A404D) : const Color(0xFF8A8478);
  Color get dusk => isDark ? const Color(0xFFC9844A) : const Color(0xFFE0995A);
  Color get route => ink.withValues(alpha: isDark ? 0.45 : 0.35);
}

/// A frosted capsule over the map: "Live", "452 kt", "36,000 ft".
class _MapChip extends StatelessWidget {
  const _MapChip({
    required this.colors,
    required this.text,
    this.unit,
    this.dot,
  });

  final _MapColors colors;
  final String text;
  final String? unit;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final TextStyle strong = GoogleFonts.inter(
      color: colors.ink,
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      height: 1.0,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: BackdropFilter.grouped(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.card.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (dot != null) ...<Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Text(text, style: strong),
              if (unit != null) ...<Widget>[
                const SizedBox(width: 3),
                Text(
                  unit!,
                  style: strong.copyWith(
                    color: colors.ink.withValues(alpha: 0.55),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Painting ──────────────────────────────────────────────────────────────────

Offset _project(GeoPoint g) => Offset(
  (g.lon - FlightMapLand.west) * FlightMapLand.xPerDegree,
  (FlightMapLand.north - g.lat) * FlightMapLand.yPerDegree,
);

bool _onMap(Offset o) =>
    o.dx >= 8 &&
    o.dx <= FlightMapLand.width - 8 &&
    o.dy >= 8 &&
    o.dy <= FlightMapLand.height - 8;

/// Precomputed land grid per stride in flat typed arrays plus per-row / per-col
/// trig tables so solar shading never scans skipped stride rows/cols or repeats
/// latitude/longitude trig.
final class _StrideGrid {
  _StrideGrid({
    required this.rows,
    required this.cols,
    required this.xs,
    required this.ys,
  });

  final Uint16List rows;
  final Uint16List cols;
  final Float32List xs;
  final Float32List ys;

  int get count => rows.length;
}

final class _LandGrid {
  _LandGrid._({
    required this.rowSinLat,
    required this.rowCosLat,
    required this.colLonDeg,
    required this.maxRow,
    required this.maxCol,
  });

  final Float64List rowSinLat;
  final Float64List rowCosLat;
  final Float64List colLonDeg;
  final int maxRow;
  final int maxCol;

  final Map<int, _StrideGrid> _byStride = <int, _StrideGrid>{};

  _StrideGrid forStride(int stride) => _byStride.putIfAbsent(stride, () {
    const List<int> r = FlightMapLand.runs;
    const double s = FlightMapLand.pitch;
    var total = 0;
    for (int k = 0; k + 2 < r.length; k += 3) {
      final int row = r[k];
      if (stride != 1 && row % stride != 0) continue;
      int c0 = r[k + 1];
      final int c1 = r[k + 2];
      if (stride != 1) {
        final int rem = c0 % stride;
        if (rem != 0) c0 += stride - rem;
      }
      if (c0 <= c1) {
        total += (c1 - c0) ~/ stride + 1;
      }
    }
    final rows = Uint16List(total);
    final cols = Uint16List(total);
    final xs = Float32List(total);
    final ys = Float32List(total);
    var idx = 0;
    for (int k = 0; k + 2 < r.length; k += 3) {
      final int row = r[k];
      if (stride != 1 && row % stride != 0) continue;
      final double dy = s / 2 + row * s;
      int c0 = r[k + 1];
      final int c1 = r[k + 2];
      if (stride != 1) {
        final int rem = c0 % stride;
        if (rem != 0) c0 += stride - rem;
      }
      for (int col = c0; col <= c1; col += stride) {
        rows[idx] = row;
        cols[idx] = col;
        xs[idx] = s / 2 + col * s;
        ys[idx] = dy;
        idx++;
      }
    }
    return _StrideGrid(rows: rows, cols: cols, xs: xs, ys: ys);
  });

  static final _LandGrid instance = _build();

  static _LandGrid _build() {
    const List<int> r = FlightMapLand.runs;
    const double s = FlightMapLand.pitch;
    var maxRow = 0;
    var maxCol = 0;
    for (int k = 0; k + 2 < r.length; k += 3) {
      if (r[k] > maxRow) maxRow = r[k];
      if (r[k + 2] > maxCol) maxCol = r[k + 2];
    }

    final rowSinLat = Float64List(maxRow + 1);
    final rowCosLat = Float64List(maxRow + 1);
    const double degToRad = math.pi / 180.0;
    for (int row = 0; row <= maxRow; row++) {
      final double dy = s / 2 + row * s;
      final double latRad =
          (FlightMapLand.north - dy / FlightMapLand.yPerDegree) * degToRad;
      rowSinLat[row] = math.sin(latRad);
      rowCosLat[row] = math.cos(latRad);
    }

    final colLonDeg = Float64List(maxCol + 1);
    for (int col = 0; col <= maxCol; col++) {
      final double dx = s / 2 + col * s;
      colLonDeg[col] = FlightMapLand.west + dx / FlightMapLand.xPerDegree;
    }

    return _LandGrid._(
      rowSinLat: rowSinLat,
      rowCosLat: rowCosLat,
      colLonDeg: colLonDeg,
      maxRow: maxRow,
      maxCol: maxCol,
    );
  }
}

/// The window of the map a route is shown through: all of India for a long
/// flight, closer in for a short one, so Mumbai to Goa is not a 50 dp stub.
class _View {
  const _View(this.origin, this.zoom);

  /// Design-space top-left of the window.
  final Offset origin;
  final double zoom;

  static const double maxZoom = 3;

  /// Land points sampled so dots sit about 6 dp apart on screen at any zoom.
  int get stride => math.max(1, (6 / (FlightMapLand.pitch * zoom)).round());

  /// Fits the route with room for the chips above and the code tags beside.
  static _View fit(Offset a, Offset b, Offset c) {
    const double w = FlightMapLand.width, h = FlightMapLand.height;
    const double padLeft = 40, padRight = 64, padTop = 64, padBottom = 36;
    final Rect r = Rect.fromPoints(a, b).expandToInclude(Rect.fromPoints(c, c));
    final double zoom = math
        .min(
          (w - padLeft - padRight) / math.max(r.width, 1),
          (h - padTop - padBottom) / math.max(r.height, 1),
        )
        .clamp(1.0, maxZoom);
    final double vw = w / zoom, vh = h / zoom;
    final Offset centre =
        r.center +
        Offset((padRight - padLeft) / 2, (padBottom - padTop) / 2) / zoom;
    return _View(
      Offset(
        (centre.dx - vw / 2).clamp(0.0, w - vw),
        (centre.dy - vh / 2).clamp(0.0, h - vh),
      ),
      zoom,
    );
  }
}

/// Precomputed route geometry in design space so neither the static layer nor
/// the 60fps plane pulse layer re-evaluates Bezier projection math.
class _RouteGeom {
  const _RouteGeom({
    required this.a,
    required this.b,
    required this.c,
    required this.view,
    required this.planeDesign,
    required this.landed,
    required this.flown,
    required this.planeAngle,
  });

  final Offset a;
  final Offset b;
  final Offset c;
  final _View view;
  final Offset? planeDesign;
  final bool landed;
  final double flown;
  final double planeAngle;

  bool get hasPlane => planeDesign != null;

  Offset designAt(double t) {
    final double u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }

  static _RouteGeom fromPass(FlightPass pass) {
    final Offset a = _project(pass.origin.resolvedLocation!);
    final Offset b = _project(pass.destination.resolvedLocation!);
    final Offset c = _control(a, b);
    final _View view = _View.fit(a, b, c);
    final FlightLive? live = pass.live;
    final GeoPoint? position = live?.position;
    final bool landed = live?.state.hasLanded ?? false;
    final Offset? planeDesign = position != null
        ? _project(position)
        : (landed ? b : null);
    Offset atDesign(double t) {
      final double u = 1 - t;
      return a * (u * u) + c * (2 * u * t) + b * (t * t);
    }

    final double flown = planeDesign == null
        ? 0
        : _nearestT(atDesign, planeDesign);
    double planeAngle = 0;
    if (planeDesign != null) {
      final double t0 = math.max(0, flown - 0.02);
      final double t1 = math.min(1, flown + 0.02);
      final Offset dir = atDesign(t1) - atDesign(t0);
      planeAngle = math.atan2(dir.dy, dir.dx);
    }
    return _RouteGeom(
      a: a,
      b: b,
      c: c,
      view: view,
      planeDesign: planeDesign,
      landed: landed,
      flown: flown,
      planeAngle: planeAngle,
    );
  }

  static Offset _control(Offset a, Offset b) {
    final Offset mid = (a + b) / 2;
    final Offset d = b - a;
    final double len = d.distance;
    if (len == 0) return mid;
    Offset n = Offset(-d.dy, d.dx) / len;
    if (n.dy.abs() > 0.5 ? n.dy > 0 : n.dx > 0) n = -n;
    return mid + n * (len * 0.16);
  }

  static double _nearestT(Offset Function(double) at, Offset p) {
    double best = 0, bestD = double.infinity;
    for (int i = 0; i <= 100; i++) {
      final double t = i / 100;
      final double d = (at(t) - p).distanceSquared;
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }
}

/// Land dots grouped by how lit they are, stored as packed [Float32List]s for
/// zero-copy `canvas.drawRawPoints`. Computed once per minute and stride.
class _Shading {
  _Shading._(this.lit, this.dusk);

  /// Shading steps; dots are batched per step, so the land is a handful of
  /// draw calls.
  static const int steps = 12;

  final List<Float32List> lit;

  /// Dots near the terminator, by warmth.
  final List<Float32List> dusk;

  static (int, int)? _key;
  static _Shading? _cached;

  static _Shading at(DateTime now, int stride) {
    final int minuteEpoch = now.toUtc().millisecondsSinceEpoch ~/ 60000;
    final (int, int) key = (minuteEpoch, stride);
    if (_key == key && _cached != null) return _cached!;
    final _Shading computed = computeFresh(now, stride);
    _key = key;
    return _cached = computed;
  }

  // Precomputed LUT mapping quantized sin(elevation) in [-0.11, +0.08] directly
  // to packed bucket index: 0..steps = lit[0..steps], (steps+1)..(2*steps+1) = dusk[0..steps].
  // Eliminates all per-dot math.asin() calls inside the twilight terminator band.
  static const int _bucketCount = steps + 1;
  static const int _totalBuckets = _bucketCount * 2;
  static const double _lutMin = -0.11;
  static const double _lutMax = 0.08;
  static const int _lutSize = 512;
  static const double _lutScale = (_lutSize - 1) / (_lutMax - _lutMin);
  static final Uint8List _bucketLut = () {
    final lut = Uint8List(_lutSize);
    const double radToDeg = 180.0 / math.pi;
    for (int i = 0; i < _lutSize; i++) {
      final double sinEl = _lutMin + (i / (_lutSize - 1)) * (_lutMax - _lutMin);
      final double e = math.asin(sinEl) * radToDeg;
      final double warm = (1 - (e + 1).abs() / 5).clamp(0.0, 1.0);
      if (warm > 0.08) {
        lut[i] = _bucketCount + (warm * steps).round();
      } else {
        lut[i] = (((e + 6) / 10).clamp(0.0, 1.0) * steps).round();
      }
    }
    return lut;
  }();

  // Reusable scratch arrays eliminate per-call allocations and buffer resizes.
  static Float64List _colFactorScratch = Float64List(256);
  static Float64List _rowSinScratch = Float64List(256);
  static Uint8List _dotBucketScratch = Uint8List(0);
  static final Int32List _countsScratch = Int32List(_totalBuckets);
  static final Int32List _writePosScratch = Int32List(_totalBuckets);

  static _Shading computeFresh(DateTime now, int stride) {
    final _LandGrid grid = _LandGrid.instance;
    final _StrideGrid sg = grid.forStride(stride);
    final DateTime utc = now.toUtc();
    final int dayOfYear = utc.difference(DateTime.utc(utc.year)).inDays + 1;
    const double degToRad = math.pi / 180.0;
    final double g = 2 * math.pi / 365 * (dayOfYear - 81);
    final double decl = (23.44 * math.sin(g)) * degToRad;
    final double sinDecl = math.sin(decl);
    final double cosDecl = math.cos(decl);
    final double eqTime =
        9.87 * math.sin(2 * g) - 7.53 * math.cos(g) - 1.5 * math.sin(g);
    final double baseMinutes =
        utc.hour * 60 + utc.minute + utc.second / 60 + eqTime;

    final int colsLen = grid.maxCol + 1;
    if (_colFactorScratch.length < colsLen) {
      _colFactorScratch = Float64List(colsLen);
    }
    final Float64List colFactor = _colFactorScratch;
    final Float64List colLon = grid.colLonDeg;
    for (int col = 0; col < colsLen; col += stride) {
      final double haRad =
          ((baseMinutes + 4 * colLon[col]) / 4 - 180) * degToRad;
      colFactor[col] = cosDecl * math.cos(haRad);
    }

    final int rowsLen = grid.maxRow + 1;
    if (_rowSinScratch.length < rowsLen) {
      _rowSinScratch = Float64List(rowsLen);
    }
    final Float64List rowSinTerm = _rowSinScratch;
    final Float64List rowSinLat = grid.rowSinLat;
    final Float64List rowCosLat = grid.rowCosLat;
    for (int row = 0; row < rowsLen; row += stride) {
      rowSinTerm[row] = rowSinLat[row] * sinDecl;
    }

    final Uint16List rows = sg.rows;
    final Uint16List cols = sg.cols;
    final Float32List xs = sg.xs;
    final Float32List ys = sg.ys;
    final int n = sg.count;

    if (_dotBucketScratch.length < n) {
      _dotBucketScratch = Uint8List(n);
    }
    final Uint8List dotBucket = _dotBucketScratch;
    final Int32List counts = _countsScratch;
    counts.fillRange(0, _totalBuckets, 0);
    final Uint8List lut = _bucketLut;

    // Pass 1: classify each dot into its exact bucket via 2 muls + 1 LUT lookup.
    for (int idx = 0; idx < n; idx++) {
      final int row = rows[idx];
      final double sinEl =
          rowSinTerm[row] + rowCosLat[row] * colFactor[cols[idx]];
      final int b;
      if (sinEl >= _lutMax) {
        b = steps;
      } else if (sinEl <= _lutMin) {
        b = 0;
      } else {
        b = lut[((sinEl - _lutMin) * _lutScale).toInt()];
      }
      dotBucket[idx] = b;
      counts[b]++;
    }

    // Allocate one single contiguous Float32List for all buckets and slice
    // zero-copy views into it (1 heap allocation instead of 50+ growable arrays).
    final Float32List packed = Float32List(n * 2);
    final Int32List writePos = _writePosScratch;
    final List<Float32List> lit = List<Float32List>.filled(
      _bucketCount,
      Float32List(0),
    );
    final List<Float32List> dusk = List<Float32List>.filled(
      _bucketCount,
      Float32List(0),
    );
    var offset = 0;
    for (int b = 0; b < _totalBuckets; b++) {
      writePos[b] = offset;
      final int len = counts[b] * 2;
      if (len > 0) {
        final view = Float32List.sublistView(packed, offset, offset + len);
        if (b < _bucketCount) {
          lit[b] = view;
        } else {
          dusk[b - _bucketCount] = view;
        }
        offset += len;
      }
    }

    // Pass 2: scatter coordinates directly into their final bucket slots.
    for (int idx = 0; idx < n; idx++) {
      final int b = dotBucket[idx];
      final int pos = writePos[b];
      packed[pos] = xs[idx];
      packed[pos + 1] = ys[idx];
      writePos[b] = pos + 2;
    }

    return _Shading._(lit, dusk);
  }
}

final Map<(String, int), TextPainter> _airportCodePainters =
    <(String, int), TextPainter>{};

TextPainter _airportCodePainter(String code, Color ink) {
  final (String, int) key = (code, ink.toARGB32());
  final TextPainter? existing = _airportCodePainters[key];
  if (existing != null) return existing;
  if (_airportCodePainters.length > 64) {
    for (final p in _airportCodePainters.values) {
      p.dispose();
    }
    _airportCodePainters.clear();
  }
  final TextPainter tp = TextPainter(
    text: TextSpan(
      text: code,
      style: GoogleFonts.inter(
        color: ink,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        height: 1.0,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  return _airportCodePainters[key] = tp;
}

final Path _cachedAircraftGlyph = flightGlyphPath();
final Path _cachedAircraftShadow = _cachedAircraftGlyph.shift(
  const Offset(0, 0.8),
);

/// Paints the static map: sea, solar-shaded land dots, great-circle route, and
/// airport labels. Never repaints for the live pulse animation.
class _StaticRoutePainter extends CustomPainter {
  _StaticRoutePainter({
    required this.pass,
    required this.geom,
    required this.now,
    required this.colors,
  });

  final FlightPass pass;
  final _RouteGeom geom;
  final DateTime now;
  final _MapColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / FlightMapLand.width;
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.sea);

    final _View view = geom.view;
    final double scale = k * view.zoom;
    Offset screen(Offset design) => (design - view.origin) * scale;
    Offset at(double t) => screen(geom.designAt(t));

    _paintLand(canvas, view, scale);
    _paintRoute(canvas, at, geom.flown);
    _paintAirport(canvas, screen(geom.a), pass.origin.code, size);
    _paintAirport(canvas, screen(geom.b), pass.destination.code, size);
  }

  void _paintLand(Canvas canvas, _View view, double scale) {
    final _Shading shading = _Shading.at(now, view.stride);
    canvas.save();
    canvas.scale(scale);
    canvas.translate(-view.origin.dx, -view.origin.dy);
    final Paint paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.7 / view.zoom;
    for (int i = 0; i <= _Shading.steps; i++) {
      final Float32List litPts = shading.lit[i];
      if (litPts.isNotEmpty) {
        paint.color = Color.lerp(colors.night, colors.day, i / _Shading.steps)!;
        canvas.drawRawPoints(ui.PointMode.points, litPts, paint);
      }
      final Float32List duskPts = shading.dusk[i];
      if (duskPts.isNotEmpty) {
        paint.color = Color.lerp(
          colors.night,
          colors.dusk,
          0.35 + 0.65 * i / _Shading.steps,
        )!;
        canvas.drawRawPoints(ui.PointMode.points, duskPts, paint);
      }
    }
    canvas.restore();
  }

  /// Ahead dotted at an even on-screen pitch, flown solid in the live blue.
  void _paintRoute(Canvas canvas, Offset Function(double) at, double flown) {
    final Float32List dotBuf = Float32List(400);
    int dotPos = 0;
    double carry = 0;
    Offset prev = at(flown);
    for (int i = 1; i <= 200; i++) {
      final Offset q = at(flown + (1 - flown) * i / 200);
      carry += (q - prev).distance;
      prev = q;
      if (carry >= 6 && dotPos + 2 <= dotBuf.length) {
        carry = 0;
        dotBuf[dotPos++] = q.dx;
        dotBuf[dotPos++] = q.dy;
      }
    }
    if (dotPos > 0) {
      final Paint dot = Paint()
        ..color = colors.route
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(dotBuf, 0, dotPos),
        dot,
      );
    }
    if (flown <= 0) return;
    final Offset start = at(0);
    final Path path = Path()..moveTo(start.dx, start.dy);
    for (int i = 1; i <= 80; i++) {
      final Offset q = at(flown * i / 80);
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = colors.tones.blue,
    );
  }

  void _paintAirport(Canvas canvas, Offset o, String code, Size size) {
    canvas.drawCircle(o, 4.5, Paint()..color = colors.card);
    canvas.drawCircle(
      o,
      4.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colors.ink,
    );
    final TextPainter tp = _airportCodePainter(code, colors.ink);
    const double padX = 6, h = 20;
    final double w = tp.width + padX * 2;
    final bool left = o.dx + 10 + w > size.width - 6;
    final Rect r = Rect.fromLTWH(
      left ? o.dx - 10 - w : o.dx + 10,
      o.dy - h / 2,
      w,
      h,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(6)),
      Paint()..color = colors.card,
    );
    tp.paint(canvas, Offset(r.left + padX, r.center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _StaticRoutePainter old) =>
      old.pass != pass ||
      old.now.minute != now.minute ||
      old.now.hour != now.hour ||
      old.colors.isDark != colors.isDark;
}

/// Lightweight overlay painting only the live aircraft pulse & glyph.
class _PlaneOverlayPainter extends CustomPainter {
  _PlaneOverlayPainter({
    required this.geom,
    required this.colors,
    required this.pulse,
    required this.pulsing,
  }) : super(repaint: pulsing ? pulse : null);

  final _RouteGeom geom;
  final _MapColors colors;
  final Animation<double> pulse;
  final bool pulsing;

  static final Paint _pulsePaint = Paint();
  static final Paint _shadowPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.3)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);
  static final Paint _fillPaint = Paint();
  static final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.6;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset? planeDesign = geom.planeDesign;
    if (planeDesign == null) return;
    final double scale = (size.width / FlightMapLand.width) * geom.view.zoom;
    final Offset o = (planeDesign - geom.view.origin) * scale;
    if (pulsing) {
      final double v = pulse.value;
      _pulsePaint.color = colors.tones.blue.withValues(alpha: 0.3 * (1 - v));
      canvas.drawCircle(o, 10 + 16 * v, _pulsePaint);
    }
    canvas.save();
    canvas.translate(o.dx, o.dy);
    canvas.rotate(geom.planeAngle);
    canvas.scale(1.9);
    canvas.translate(-6, -6);
    canvas.drawPath(_cachedAircraftShadow, _shadowPaint);
    _fillPaint.color = colors.tones.blue;
    canvas.drawPath(_cachedAircraftGlyph, _fillPaint);
    _strokePaint.color = colors.card;
    canvas.drawPath(_cachedAircraftGlyph, _strokePaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlaneOverlayPainter old) =>
      old.geom.planeDesign != geom.planeDesign ||
      old.geom.planeAngle != geom.planeAngle ||
      old.pulsing != pulsing ||
      old.colors.isDark != colors.isDark;
}
