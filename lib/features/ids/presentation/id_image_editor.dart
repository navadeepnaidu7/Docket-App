import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../application/id_media_service.dart';
import 'id_document_ui.dart';

class IdImageEditor extends StatefulWidget {
  const IdImageEditor({super.key, required this.bytes});
  final Uint8List bytes;
  @override
  State<IdImageEditor> createState() => _IdImageEditorState();
}

class _IdImageEditorState extends State<IdImageEditor> {
  late Uint8List _bytes = widget.bytes;
  late Future<String> _quality = idImageQualityFast(_bytes);
  late Future<double> _ratio = _readRatio(_bytes);
  List<Offset> _corners = [
    Offset.zero,
    const Offset(1, 0),
    const Offset(1, 1),
    const Offset(0, 1),
  ];
  int? _dragging;
  bool _busy = false;

  Future<double> _readRatio(Uint8List bytes) async {
    final image = await decodeImageFromList(bytes);
    try {
      return image.width / image.height;
    } finally {
      image.dispose();
    }
  }

  bool _valid(List<Offset> points) {
    for (var i = 0; i < 4; i++) {
      final a = points[(i + 1) % 4] - points[i];
      final b = points[(i + 2) % 4] - points[(i + 1) % 4];
      if (a.dx * b.dy - a.dy * b.dx < .025) return false;
    }
    return true;
  }

  Future<void> _rotate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await _rotateImageGpu(_bytes);
      if (!mounted) return;
      setState(() {
        _bytes = next;
        _ratio = _readRatio(next);
        _quality = idImageQualityFast(next);
        _corners = [
          Offset.zero,
          const Offset(1, 0),
          const Offset(1, 1),
          const Offset(0, 1),
        ];
      });
    } catch (_) {
      if (mounted) {
        await showIdMessage(
          context,
          'Could not rotate',
          'Please choose another image.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _use() async {
    if (_busy) return;
    if (isIdentityRectifyCorners(_corners)) {
      if (mounted) Navigator.of(context).pop(_bytes);
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await compute(rectifyIdImage, (_bytes, _corners));
      if (mounted) Navigator.of(context).pop(result);
    } catch (_) {
      if (mounted) {
        await showIdMessage(
          context,
          'Could not adjust image',
          'Try resetting the corners.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      backgroundColor: const Color(0xFF070709),
      body: SafeArea(
        child: Column(
          children: [
            ScannerTopBar(
              title: 'Align document',
              onBack: () {
                if (!_busy) Navigator.of(context).pop();
              },
              trailing: ScannerGlassButton(
                icon: CupertinoIcons.rotate_right,
                semanticLabel: 'Rotate 90 degrees',
                onTap: _busy ? null : _rotate,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
              child: Text(
                'Drag the corners to align the document edges.',
                textAlign: TextAlign.center,
                style: AppFonts.ui(
                  fontSize: 13.5,
                  color: Colors.white.withValues(alpha: 0.62),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 20,
                ),
                child: FutureBuilder<double>(
                  future: _ratio,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(
                        child: CupertinoActivityIndicator(color: Colors.white),
                      );
                    }
                    return Center(
                      child: AspectRatio(
                        aspectRatio: snapshot.data!,
                        child: LayoutBuilder(
                          builder: (context, box) => GestureDetector(
                            dragStartBehavior: DragStartBehavior.down,
                            onPanStart: _busy
                                ? null
                                : (details) {
                                    var closest = 0;
                                    var distance = double.infinity;
                                    for (var i = 0; i < 4; i++) {
                                      final d =
                                          (Offset(
                                                    _corners[i].dx *
                                                        box.maxWidth,
                                                    _corners[i].dy *
                                                        box.maxHeight,
                                                  ) -
                                                  details.localPosition)
                                              .distance;
                                      if (d < distance) {
                                        distance = d;
                                        closest = i;
                                      }
                                    }
                                    _dragging = distance < 60 ? closest : null;
                                  },
                            onPanUpdate: (details) {
                              final index = _dragging;
                              if (_busy || index == null) return;
                              final next = [..._corners];
                              next[index] = Offset(
                                (details.localPosition.dx / box.maxWidth).clamp(
                                  0,
                                  1,
                                ),
                                (details.localPosition.dy / box.maxHeight)
                                    .clamp(0, 1),
                              );
                              if (_valid(next)) setState(() => _corners = next);
                            },
                            onPanEnd: (_) => _dragging = null,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: CustomPaint(
                                foregroundPainter: _CropGuide(_corners),
                                child: Image.memory(
                                  _bytes,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            FutureBuilder<String>(
              future: _quality,
              builder: (context, snapshot) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 6,
                ),
                child: Text(
                  snapshot.data ?? 'Checking readability…',
                  textAlign: TextAlign.center,
                  style: AppFonts.ui(
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.56),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: GestureDetector(
                onTap: _busy ? null : _use,
                child: Container(
                  width: double.infinity,
                  height: AppTheme.controlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _busy
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(AppTheme.radiusButton),
                  ),
                  child: Text(
                    _busy ? 'Preparing…' : 'Confirm & scan',
                    style: AppFonts.ui(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: _busy
                          ? Colors.white.withValues(alpha: 0.54)
                          : const Color(0xFF111113),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<Uint8List> _rotateImageGpu(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final int w = image.width;
      final int h = image.height;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.translate(h.toDouble(), 0);
      canvas.rotate(math.pi / 2);
      canvas.drawImage(image, Offset.zero, Paint());
      final picture = recorder.endRecording();
      final ui.Image rotated;
      try {
        rotated = await picture.toImage(h, w);
      } finally {
        picture.dispose();
      }
      try {
        return (await rotated.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
      } finally {
        rotated.dispose();
      }
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class _CropGuide extends CustomPainter {
  _CropGuide(this.corners);
  final List<Offset> corners;
  @override
  void paint(Canvas canvas, Size size) {
    final points = corners
        .map((p) => Offset(p.dx * size.width, p.dy * size.height))
        .toList();
    final scrim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPolygon(points, true);
    // Dark borderless scrim outside the selected quad — no harsh colored box.
    canvas.drawPath(scrim, Paint()..color = const Color(0xAA000000));
    for (final point in points) {
      canvas.drawCircle(
        point,
        11,
        Paint()..color = Colors.black.withValues(alpha: 0.45),
      );
      canvas.drawCircle(point, 6.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CropGuide old) => old.corners != corners;
}
