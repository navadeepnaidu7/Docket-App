import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/widgets/scan_morph/scan_morph_stage.dart';
import 'scan_preview_documents.dart';

enum _PacingMode {
  cinematic(
    'Cinematic',
    Duration(milliseconds: 1650),
    Duration(milliseconds: 960),
    false,
  ),
  snappy(
    'Snappy',
    Duration(milliseconds: 1150),
    Duration(milliseconds: 720),
    false,
  ),
  asyncServer(
    'Async 3s',
    Duration(milliseconds: 1650),
    Duration(milliseconds: 960),
    true,
  );

  const _PacingMode(this.label, this.scan, this.morph, this.asyncWait);

  final String label;
  final Duration scan;
  final Duration morph;
  final bool asyncWait;
}

/// Interactive standalone preview for dialing in the scan sweep and radial
/// chromatic portal morph across Docket IDs and Passes before wiring into the
/// real camera/upload flows.
class ScanMorphPreviewScreen extends StatefulWidget {
  const ScanMorphPreviewScreen({
    super.key,
    this.initialScenario = ScanPreviewScenario.trainPass,
    this.initialBrightness = Brightness.dark,
    this.autoStart = true,
  });

  final ScanPreviewScenario initialScenario;
  final Brightness initialBrightness;
  final bool autoStart;

  @override
  State<ScanMorphPreviewScreen> createState() => _ScanMorphPreviewScreenState();
}

class _ScanMorphPreviewScreenState extends State<ScanMorphPreviewScreen> {
  final ScanMorphController _controller = ScanMorphController();
  final TransformationController _alignmentCtrl = TransformationController();
  final ImagePicker _picker = ImagePicker();

  late ScanPreviewScenario _scenario = widget.initialScenario;
  late Brightness _destBrightness = widget.initialBrightness;
  _PacingMode _pacing = _PacingMode.cinematic;
  RealPhotoFrameMode _photoFrameMode = RealPhotoFrameMode.card;
  PickedPreviewPhoto? _pickedPhoto;
  bool _slowMo = false;
  double? _scrub;
  Timer? _mockServerTimer;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _mockServerTimer?.cancel();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _alignmentCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_controller.phase == ScanMorphPhase.scanning &&
        _pacing.asyncWait &&
        !_controller.extractionReady &&
        _mockServerTimer == null) {
      _mockServerTimer = Timer(
        Duration(milliseconds: _slowMo ? 5000 : 2800),
        () {
          _mockServerTimer = null;
          if (mounted) _controller.markExtractionReady();
        },
      );
    }
    if (mounted) setState(() {});
  }

  void _replay({bool fromViewfinder = false}) {
    _mockServerTimer?.cancel();
    _mockServerTimer = null;
    setState(() => _scrub = null);
    if (fromViewfinder) {
      _controller.resetToViewfinder(autoCapture: false);
    } else {
      _controller.replayFromCapture(waitForExternalReady: _pacing.asyncWait);
    }
  }

  void _selectScenario(ScanPreviewScenario next) {
    if (_scenario == next) return;
    _mockServerTimer?.cancel();
    _mockServerTimer = null;
    setState(() {
      _scenario = next;
      _scrub = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (next == ScanPreviewScenario.realPhoto) {
        // Stay on viewfinder so the user can align their photo/card before capture.
        _controller.resetToViewfinder(autoCapture: false);
        if (_pickedPhoto == null) {
          unawaited(_pickRealPhoto(ImageSource.gallery));
        }
      } else {
        _controller.replayFromCapture(waitForExternalReady: _pacing.asyncWait);
      }
    });
  }

  Future<void> _pickRealPhoto(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (picked == null || !mounted) return;
      final File file = File(picked.path);
      final bytes = await file.readAsBytes();
      final ui.Image decoded = await decodeImageFromList(bytes);
      final int w = decoded.width;
      final int h = decoded.height;
      decoded.dispose();
      if (!mounted) return;

      _alignmentCtrl.value = Matrix4.identity();
      final bool isLandscape = w >= h;
      setState(() {
        _pickedPhoto = PickedPreviewPhoto(
          path: picked.path,
          fileName: picked.name,
          width: w,
          height: h,
          bytesLength: bytes.length,
        );
        _photoFrameMode = isLandscape
            ? RealPhotoFrameMode.card
            : RealPhotoFrameMode.autoFit;
        _scenario = ScanPreviewScenario.realPhoto;
        _scrub = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.resetToViewfinder(autoCapture: false);
      });
    } catch (_) {
      // Picker cancelled or unavailable on desktop.
    }
  }

  void _selectFrameMode(RealPhotoFrameMode next) {
    if (_photoFrameMode == next) return;
    _alignmentCtrl.value = Matrix4.identity();
    setState(() {
      _photoFrameMode = next;
      _scrub = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.resetToViewfinder(autoCapture: false);
    });
  }

  void _selectBrightness(Brightness next) {
    if (_destBrightness == next) return;
    setState(() {
      _destBrightness = next;
      _scrub = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _controller.replayFromCapture(waitForExternalReady: _pacing.asyncWait);
      }
    });
  }

  void _selectPacing(_PacingMode next) {
    if (_pacing == next) return;
    _mockServerTimer?.cancel();
    _mockServerTimer = null;
    setState(() {
      _pacing = next;
      _scrub = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _controller.replayFromCapture(waitForExternalReady: next.asyncWait);
      }
    });
  }

  void _updateScrub(double value) {
    _mockServerTimer?.cancel();
    _mockServerTimer = null;
    setState(() => _scrub = value);
    _controller.setScrub(value);
  }

  void _openMobileLabSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141418),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            void sync(VoidCallback fn) {
              fn();
              setSheetState(() {});
            }

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: _buildControlPanel(
                  compact: true,
                  onSelectScenario: (s) => sync(() => _selectScenario(s)),
                  onSelectBrightness: (b) => sync(() => _selectBrightness(b)),
                  onSelectPacing: (p) => sync(() => _selectPacing(p)),
                  onSelectFrameMode: (m) => sync(() => _selectFrameMode(m)),
                  onPickGallery: () {
                    Navigator.of(ctx).pop();
                    unawaited(_pickRealPhoto(ImageSource.gallery));
                  },
                  onPickCamera: () {
                    Navigator.of(ctx).pop();
                    unawaited(_pickRealPhoto(ImageSource.camera));
                  },
                  onToggleSlowMo: (v) =>
                      sync(() => setState(() => _slowMo = v)),
                  onScrub: (v) => sync(() => _updateScrub(v)),
                  onReplay: () {
                    Navigator.of(ctx).pop();
                    _replay();
                  },
                  onViewfinder: () {
                    Navigator.of(ctx).pop();
                    _replay(fromViewfinder: true);
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    final bool wideStudio = screen.width >= 760;

    final Widget stage = _buildStage(showMobileLabButton: !wideStudio);

    if (!wideStudio) {
      return Scaffold(backgroundColor: Colors.black, body: stage);
    }

    // Desktop / tablet layout: sleek phone-proportioned preview alongside live lab controls.
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0D),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              // Phone frame
              Container(
                width: 390,
                height: (screen.height - 56).clamp(640.0, 844.0),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(44),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 2.5,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.6),
                      blurRadius: 48,
                      offset: const Offset(0, 24),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(top: 16, bottom: 16),
                  ),
                  child: stage,
                ),
              ),
              const SizedBox(width: 32),
              // Live tuning sidebar
              Container(
                width: 320,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                  ),
                ),
                child: _buildControlPanel(
                  compact: false,
                  onSelectScenario: _selectScenario,
                  onSelectBrightness: _selectBrightness,
                  onSelectPacing: _selectPacing,
                  onSelectFrameMode: _selectFrameMode,
                  onPickGallery: () =>
                      unawaited(_pickRealPhoto(ImageSource.gallery)),
                  onPickCamera: () =>
                      unawaited(_pickRealPhoto(ImageSource.camera)),
                  onToggleSlowMo: (bool v) => setState(() => _slowMo = v),
                  onScrub: _updateScrub,
                  onReplay: () => _replay(),
                  onViewfinder: () => _replay(fromViewfinder: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage({required bool showMobileLabButton}) {
    final ScanScenarioSpec spec = ScanScenarioSpec.of(
      _scenario,
      photo: _pickedPhoto,
      frameMode: _photoFrameMode,
    );
    final Widget? mobileTuneButton = showMobileLabButton
        ? GestureDetector(
            onTap: _openMobileLabSheet,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.ink(_destBrightness).withValues(
                  alpha: _destBrightness == Brightness.dark ? 0.12 : 0.08,
                ),
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: AppTheme.ink(_destBrightness),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Tune',
                    style: AppFonts.ui(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.ink(_destBrightness),
                    ),
                  ),
                ],
              ),
            ),
          )
        : null;

    final Widget photoPickButton = GestureDetector(
      onTap: () => unawaited(_pickRealPhoto(ImageSource.gallery)),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Text(
          'Photo',
          style: AppFonts.ui(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ScanMorphStage(
          key: ValueKey<String>(
            '${_scenario.name}_${_destBrightness.name}_${_photoFrameMode.name}_${_pickedPhoto?.path ?? ''}',
          ),
          controller: _controller,
          documentAspectRatio: spec.documentAspectRatio,
          documentWidthFactor: spec.documentWidthFactor,
          documentCornerRadius: spec.documentCornerRadius,
          highlightBoxes: spec.highlightBoxes,
          viewfinderTitle: spec.viewfinderTitle,
          viewfinderBadge: spec.viewfinderBadge,
          scanningStatusText: spec.scanningStatusText,
          destinationBrightness: _destBrightness,
          scanDuration: _pacing.scan,
          morphDuration: _pacing.morph,
          timeScale: _slowMo ? 0.35 : 1.0,
          waitForExternalReady: _pacing.asyncWait,
          autoCaptureDelay:
              widget.autoStart && _scenario != ScanPreviewScenario.realPhoto
              ? const Duration(milliseconds: 700)
              : null,
          viewfinderLeadingControl: photoPickButton,
          sourceDocument: buildPreviewSourceDocument(
            _scenario,
            photo: _pickedPhoto,
            frameMode: _photoFrameMode,
            alignmentController: _alignmentCtrl,
            onPickPhoto: () => unawaited(_pickRealPhoto(ImageSource.gallery)),
          ),
          onClose: showMobileLabButton ? _openMobileLabSheet : () => _replay(),
          destinationBuilder: (BuildContext context, double settleProgress) {
            return buildPreviewDestination(
              context: context,
              scenario: _scenario,
              brightness: _destBrightness,
              settleProgress: settleProgress,
              photo: _pickedPhoto,
              frameMode: _photoFrameMode,
              alignmentController: _alignmentCtrl,
              onRetake: () => _replay(fromViewfinder: true),
              onPrimaryAction: () => _replay(
                fromViewfinder: _scenario == ScanPreviewScenario.realPhoto,
              ),
              headerTrailingExtra: mobileTuneButton,
            );
          },
        ),
        // Discreet mobile Tune trigger while on viewfinder.
        if (showMobileLabButton &&
            _controller.phase == ScanMorphPhase.viewfinder)
          Positioned(
            top: 0,
            right: 18,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GestureDetector(
                  onTap: _openMobileLabSheet,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                      ),
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildControlPanel({
    required bool compact,
    required ValueChanged<ScanPreviewScenario> onSelectScenario,
    required ValueChanged<Brightness> onSelectBrightness,
    required ValueChanged<_PacingMode> onSelectPacing,
    required ValueChanged<RealPhotoFrameMode> onSelectFrameMode,
    required VoidCallback onPickGallery,
    required VoidCallback onPickCamera,
    required ValueChanged<bool> onToggleSlowMo,
    required ValueChanged<double> onScrub,
    required VoidCallback onReplay,
    required VoidCallback onViewfinder,
  }) {
    final String phaseLabel = _scrub != null
        ? 'Scrubbing (${(_scrub! * 100).round()}%)'
        : _controller.phase.name.toUpperCase();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              'Scan Morph Lab',
              style: AppFonts.ui(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                phaseLabel,
                style: AppFonts.ui(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.78),
                  fontFeatures: AppFonts.tabular,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SectionLabel('SCENARIO'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ScanPreviewScenario.values.map((ScanPreviewScenario s) {
            final bool active = _scenario == s;
            return _LabChip(
              label: ScanScenarioSpec.of(s).label,
              active: active,
              onTap: () => onSelectScenario(s),
            );
          }).toList(),
        ),
        if (_scenario == ScanPreviewScenario.realPhoto) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _LabChip(
                  label: 'Pick Gallery',
                  active: false,
                  onTap: onPickGallery,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _LabChip(
                  label: 'Take Photo',
                  active: false,
                  onTap: onPickCamera,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: RealPhotoFrameMode.values.map((RealPhotoFrameMode m) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: m == RealPhotoFrameMode.card ? 8 : 0,
                  ),
                  child: _LabChip(
                    label: m == RealPhotoFrameMode.card
                        ? 'Card 1.586:1'
                        : 'Auto-fit',
                    active: _photoFrameMode == m,
                    onTap: () => onSelectFrameMode(m),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 16),
        _SectionLabel('DESTINATION THEME'),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: _LabChip(
                label: 'Dark',
                active: _destBrightness == Brightness.dark,
                onTap: () => onSelectBrightness(Brightness.dark),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _LabChip(
                label: 'Light',
                active: _destBrightness == Brightness.light,
                onTap: () => onSelectBrightness(Brightness.light),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SectionLabel('PACING'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _PacingMode.values.map((_PacingMode p) {
            return _LabChip(
              label: p.label,
              active: _pacing == p,
              onTap: () => onSelectPacing(p),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Text(
              'Slow motion (0.35x)',
              style: AppFonts.ui(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.86),
              ),
            ),
            const Spacer(),
            Switch.adaptive(value: _slowMo, onChanged: onToggleSlowMo),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            _SectionLabel('TIMELINE SCRUBBER'),
            const Spacer(),
            if (_scrub != null)
              GestureDetector(
                onTap: onReplay,
                child: Text(
                  'Live',
                  style: AppFonts.ui(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF7DD3FC),
                  ),
                ),
              ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
            thumbColor: Colors.white,
            overlayColor: Colors.white.withValues(alpha: 0.12),
          ),
          child: Slider(
            value: _scrub ?? _estimatedTimeline(),
            onChanged: onScrub,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: GestureDetector(
                onTap: onReplay,
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Replay Morph',
                    style: AppFonts.ui(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF111113),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onViewfinder,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Camera',
                  style: AppFonts.ui(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (!compact &&
            _pacing.asyncWait &&
            _controller.phase == ScanMorphPhase.scanning &&
            !_controller.extractionReady) ...<Widget>[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () {
              _mockServerTimer?.cancel();
              _mockServerTimer = null;
              _controller.markExtractionReady();
            },
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF30D158).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFF30D158).withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                'Resolve Server Now',
                style: AppFonts.ui(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF30D158),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  double _estimatedTimeline() {
    return switch (_controller.phase) {
      ScanMorphPhase.viewfinder => 0.0,
      ScanMorphPhase.flash => 0.05,
      ScanMorphPhase.scanning => 0.35,
      ScanMorphPhase.morphing => 0.74,
      ScanMorphPhase.settled => 1.0,
    };
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppFonts.ui(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: Colors.white.withValues(alpha: 0.45),
      ),
    );
  }
}

class _LabChip extends StatelessWidget {
  const _LabChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: AppFonts.ui(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active
                ? const Color(0xFF111113)
                : Colors.white.withValues(alpha: 0.86),
          ),
        ),
      ),
    );
  }
}
