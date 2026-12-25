import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/sound/sound_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/wallet/wallet_card_metrics.dart';
import '../../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../ids/application/id_media_service.dart';
import '../../application/pass_ingest_controller.dart';
import '../../application/pass_ingest_service.dart';
import '../../domain/pass_catalog.dart';
import '../../domain/pass_status.dart';
import '../bus/bus_ticket_face.dart';
import '../flight/flight_ticket_face.dart';
import '../movie/movie_ticket_face.dart';
import '../train/train_ticket_face.dart';
import 'pass_ingest_particle_card.dart';

/// Whether [state] should be presented via the full-bleed cinematic document
/// scan & portal morph rather than the PNR particle veil.
bool passIngestUsesFileMorph(PassIngestUiState state) {
  final PassIngestRequest? request = switch (state) {
    PassIngestRunning(:final request) => request,
    PassIngestSucceeded(:final request) => request,
    _ => null,
  };
  if (request is! FilePassIngestRequest) return false;
  return _sourceExists[request] ??= _fileExists(request.path);
}

/// Checked once per request: this is asked from build, on every ingest frame.
final Expando<bool> _sourceExists = Expando<bool>();

bool _fileExists(String path) {
  if (path.trim().isEmpty) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

/// Longest side of the picture behind the scan sweep.
const int _photoLongEdge = 2048;
const int _pdfLongEdge = 1600;

/// The first page's pixels, straight from the renderer.
Future<ui.Image> _pdfPreview(Uint8List bytes) async {
  final PdfDocument pdf = await openIdPdf(bytes);
  try {
    if (pdf.pages.isEmpty) throw const FormatException('Empty PDF');
    final PdfPage page = pdf.pages.first;
    final double longEdge = math.max(page.width, page.height);
    if (page.width <= 0 || page.height <= 0) {
      throw const FormatException('Invalid page size');
    }
    final PdfImage? rendered = await page.render(
      fullWidth: math.max(1, page.width * _pdfLongEdge / longEdge),
      fullHeight: math.max(1, page.height * _pdfLongEdge / longEdge),
      backgroundColor: 0xFFFFFFFF,
    );
    if (rendered == null) throw const FormatException('Could not read PDF');
    try {
      return await rendered.createImage();
    } finally {
      rendered.dispose();
    }
  } finally {
    await pdf.dispose();
  }
}

/// A photo decoded no larger than the sweep needs; a 12 MP original would
/// otherwise hold about 48 MB for a preview.
Future<ui.Image> _photoPreview(Uint8List bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (int width, int height) {
      final double scale = math.min(
        1,
        _photoLongEdge / math.max(1, math.max(width, height)),
      );
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Human-readable extraction status shown below the document while the server
/// extracts and secures an uploaded pass file.
String passIngestStatusLabel(PassIngestPhase phase) {
  return switch (phase) {
    PassIngestPhase.readingSource => 'Reading document…',
    PassIngestPhase.submitting => 'Extraction in progress…',
    PassIngestPhase.syncingWallet => 'Securing your pass…',
  };
}

/// Full-screen cinematic scan sweep & radial chromatic portal morph for
/// uploaded ticket photos and PDFs.
///
/// Automatically stays in the smooth scanning loop for however long server
/// extraction takes, then portal-morphs the uploaded document straight into
/// the rendered Docket pass face.
class PassIngestMorphOverlay extends StatefulWidget {
  const PassIngestMorphOverlay({
    super.key,
    required this.state,
    required this.isActive,
    required this.onFinished,
    this.artworkBlend = false,
  });

  final PassIngestUiState state;
  final bool isActive;
  final VoidCallback onFinished;
  final bool artworkBlend;

  @override
  State<PassIngestMorphOverlay> createState() => _PassIngestMorphOverlayState();
}

class _PassIngestMorphOverlayState extends State<PassIngestMorphOverlay> {
  final ScanMorphController _morphController = ScanMorphController();

  String? _loadedPath;
  ui.Image? _sourceImage;
  double _aspectRatio = 0.70;
  bool _loadFailed = false;
  WalletPassItem? _resolvedItem;
  bool _readyMarked = false;
  bool _playedSuccessSound = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(ScanMorphShaders.warmUp());
    _syncState();
  }

  @override
  void didUpdateWidget(covariant PassIngestMorphOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncState();
  }

  @override
  void dispose() {
    _sourceImage?.dispose();
    _morphController.dispose();
    super.dispose();
  }

  void _syncState() {
    final PassIngestUiState state = widget.state;
    final FilePassIngestRequest? fileReq = switch (state) {
      PassIngestRunning(:final request) when request is FilePassIngestRequest =>
        request,
      PassIngestSucceeded(:final request)
          when request is FilePassIngestRequest =>
        request,
      _ => null,
    };

    if (fileReq != null && fileReq.path != _loadedPath) {
      _loadedPath = fileReq.path;
      _loadFailed = false;
      _readyMarked = false;
      _playedSuccessSound = false;
      _resolvedItem = null;
      _loadGeneration++;
      unawaited(_loadSourcePreview(fileReq.path, _loadGeneration));
    }

    if (state is PassIngestSucceeded) {
      _resolvedItem = state.item;
      if (_sourceImage != null && !_readyMarked) {
        _readyMarked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _morphController.markExtractionReady();
        });
      }
    }
  }

  Future<void> _loadSourcePreview(String path, int gen) async {
    try {
      final File file = File(path);
      final Uint8List rawBytes = await file.readAsBytes();
      final bool isPdf =
          path.toLowerCase().endsWith('.pdf') ||
          (rawBytes.length >= 5 &&
              String.fromCharCodes(rawBytes.take(5)) == '%PDF-');

      final ui.Image decoded = isPdf
          ? await _pdfPreview(rawBytes)
          : await _photoPreview(rawBytes);
      if (!mounted || gen != _loadGeneration) {
        decoded.dispose();
        return;
      }
      _sourceImage?.dispose();
      setState(() {
        _sourceImage = decoded;
        _aspectRatio = (decoded.width / decoded.height).clamp(0.55, 1.85);
      });

      if (_resolvedItem != null && !_readyMarked) {
        _readyMarked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _morphController.markExtractionReady();
        });
      }
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() => _loadFailed = true);
    }
  }

  String _currentStatusText() {
    final PassIngestUiState state = widget.state;
    if (state is PassIngestRunning) {
      return passIngestStatusLabel(state.phase);
    }
    return 'Securing your pass…';
  }

  @override
  Widget build(BuildContext context) {
    if (_loadFailed) {
      return PassIngestParticleCard(
        state: widget.state,
        isActive: widget.isActive,
        onFinished: widget.onFinished,
      );
    }

    final ui.Image? image = _sourceImage;
    if (image == null) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _currentStatusText(),
                style: AppFonts.ui(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final Brightness destBrightness = Theme.of(context).brightness;
    return ScanMorphStage(
      key: ValueKey<String>(_loadedPath ?? ''),
      controller: _morphController,
      startImmediately: true,
      waitForExternalReady: true,
      sourceImage: image,
      documentAspectRatio: _aspectRatio,
      documentWidthFactor: _aspectRatio >= 1.1 ? 0.86 : 0.68,
      documentCornerRadius: _aspectRatio >= 1.1 ? 14 : 8,
      scanningStatusText: _currentStatusText(),
      destinationBrightness: destBrightness,
      sourceDocument: RawImage(image: image, fit: BoxFit.cover),
      onSettled: () {
        if (!_playedSuccessSound) {
          _playedSuccessSound = true;
          SoundService.success();
        }
      },
      destinationBuilder: (BuildContext context, double settleProgress) {
        return _buildPassConfirmationSurface(context, settleProgress);
      },
    );
  }

  Widget _buildPassConfirmationSurface(
    BuildContext context,
    double settleProgress,
  ) {
    final Brightness b = Theme.of(context).brightness;
    final bool isDark = b == Brightness.dark;
    final Color bg = AppTheme.background(b);
    final Color ink = AppTheme.ink(b);
    final Color muted = ink.withValues(alpha: 0.56);
    final Color primary = AppTheme.primaryOf(b);
    final Color onPrimary = isDark ? const Color(0xFF111113) : Colors.white;
    final Color ctaBg = Color.lerp(
      ink.withValues(alpha: isDark ? 0.14 : 0.10),
      primary,
      settleProgress,
    )!;
    final Color ctaFg = Color.lerp(
      ink.withValues(alpha: 0.44),
      onPrimary,
      settleProgress,
    )!;

    final WalletPassItem? item = _resolvedItem;
    final bool archived = item?.status == TicketStatus.expired;

    return ColoredBox(
      color: bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  ScannerGlassButton(
                    icon: Icons.close_rounded,
                    onTap: widget.onFinished,
                    dark: !isDark,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                archived ? 'Added to archive' : 'Pass ready',
                style: AppFonts.ui(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  letterSpacing: -0.6,
                ),
              ),
              if (archived) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  'Past trip — saved in your pass history.',
                  style: AppFonts.ui(fontSize: 14, color: muted),
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: Center(
                  child: item == null
                      ? const SizedBox.shrink()
                      : _buildPassFace(item, isLight: !isDark),
                ),
              ),
              const SizedBox(height: 18),
              GestureDetector(
                onTap: widget.onFinished,
                child: Container(
                  height: AppTheme.controlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ctaBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusButton),
                  ),
                  child: Text(
                    archived ? 'Done' : 'View in wallet',
                    style: AppFonts.ui(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: ctaFg,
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

  Widget _buildPassFace(WalletPassItem item, {required bool isLight}) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return switch (item) {
          TrainPassItem(:final ticket) => _scaledCanvas(
            constraints: constraints,
            aspect: WalletCardMetrics.trainAspect,
            designSize: WalletCardMetrics.trainCanvas,
            child: TrainTicketFace(
              ticket: ticket,
              density: TrainTicketDensity.glance,
              showShadow: isLight,
            ),
          ),
          MoviePassItem(:final pass) => _scaledCanvas(
            constraints: constraints,
            aspect: WalletCardMetrics.ticketAspect,
            designSize: WalletCardMetrics.ticketCanvas,
            child: MovieTicketFace(
              pass: pass,
              density: MovieTicketDensity.glance,
              artworkBlend: widget.artworkBlend,
            ),
          ),
          BusPassItem(:final pass) => _scaledCanvas(
            constraints: constraints,
            aspect: WalletCardMetrics.trainAspect,
            designSize: WalletCardMetrics.trainCanvas,
            child: BusTicketFace(pass: pass),
          ),
          FlightPassItem(:final pass) => _scaledCanvas(
            constraints: constraints,
            aspect: WalletCardMetrics.trainAspect,
            designSize: WalletCardMetrics.trainCanvas,
            child: FlightTicketFace(pass: pass),
          ),
        };
      },
    );
  }

  Widget _scaledCanvas({
    required BoxConstraints constraints,
    required double aspect,
    required Size designSize,
    required Widget child,
  }) {
    final Size card = WalletCardMetrics.resolve(constraints, aspect);
    return SizedBox(
      width: card.width,
      height: card.height,
      child: WalletCardCanvas(designSize: designSize, child: child),
    );
  }
}
