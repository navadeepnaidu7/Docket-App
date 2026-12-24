/// Chrome shared by the MRZ, ID and payment-card scanners.
///
/// Designed after Apple Wallet / native iOS camera scanners: pure dark matte
/// scrim with a borderless rounded card window, crisp typography directly on
/// the canvas (zero translucent circle buttons or frosted status pills), and
/// clean borderless flanking icon controls beside the shutter.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../scanner_capture_button.dart';
import 'scanner_cropper.dart';

/// Clean borderless 44x44 icon button with iOS-style pressed fade.
///
/// Replaces translucent circles over camera previews and light review surfaces.
class ScannerGlassButton extends StatefulWidget {
  const ScannerGlassButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.dark = false,
    this.color,
    this.iconSize = 24,
    this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onTap;

  /// Uses dark ink for a light surface rather than crisp white over camera.
  final bool dark;
  final Color? color;
  final double iconSize;
  final String? semanticLabel;

  @override
  State<ScannerGlassButton> createState() => _ScannerGlassButtonState();
}

class _ScannerGlassButtonState extends State<ScannerGlassButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    final Color fg =
        widget.color ??
        (widget.dark ? AppTheme.ink(Brightness.light) : Colors.white);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: !enabled
              ? 0.32
              : _pressed
              ? 0.48
              : 1.0,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Icon(widget.icon, color: fg, size: widget.iconSize),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal top navigation bar pinned strictly to the top safe area.
///
/// Uses a fixed 48px row height so it never expands vertically inside a `Stack`.
class ScannerTopBar extends StatelessWidget {
  const ScannerTopBar({
    super.key,
    this.title = '',
    required this.onBack,
    this.backIcon = CupertinoIcons.xmark,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final IconData backIcon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: SizedBox(
          height: 48,
          child: Row(
            children: <Widget>[
              ScannerGlassButton(
                icon: backIcon,
                iconSize: backIcon == CupertinoIcons.chevron_back ? 26 : 22,
                semanticLabel: 'Back',
                onTap: onBack,
              ),
              Expanded(
                child: title.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.ui(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
              ),
              SizedBox(
                width: 44,
                height: 44,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: trailing ?? const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple Wallet-style centered headline + concise instruction sitting directly
/// above the borderless card alignment window on the dark scrim.
class ScannerInstructionHeader extends StatelessWidget {
  const ScannerInstructionHeader({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (Widget child, Animation<double> animation) {
        final Animation<Offset> slide = Tween<Offset>(
          begin: const Offset(0, 0.14),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: Column(
        key: ValueKey<String>('$title|$subtitle'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppFonts.ui(
              fontSize: 25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.55,
              height: 1.15,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppFonts.ui(
              fontSize: 14.5,
              fontWeight: FontWeight.w400,
              height: 1.35,
              color: Colors.white.withValues(alpha: 0.68),
            ),
          ),
        ],
      ),
    );
  }
}

/// Plain Apple-style status line directly on the dark scrim — zero translucent
/// pill background or border.
class ScannerStatusPill extends StatelessWidget {
  const ScannerStatusPill({
    super.key,
    required this.text,
    this.locked = false,
  });

  final String text;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Row(
        key: ValueKey<String>('$locked|$text'),
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (locked) ...<Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: AppTheme.success,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                fontSize: 14,
                fontWeight: locked ? FontWeight.w600 : FontWeight.w500,
                color: Colors.white.withValues(alpha: locked ? 0.96 : 0.66),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Apple Camera / Wallet-style bottom control dock:
///   [Left: Media upload]  [Center: Shutter]  [Right: Flashlight toggle]
/// with an optional plain text action underneath. Zero translucent circles.
class ScannerActionDock extends StatelessWidget {
  const ScannerActionDock({
    super.key,
    required this.onCapture,
    this.onPickMedia,
    this.onToggleFlash,
    this.flashOn = false,
    this.flashAvailable = true,
    this.busy = false,
    this.secondaryLabel,
    this.onSecondaryTap,
  });

  final VoidCallback onCapture;
  final VoidCallback? onPickMedia;
  final VoidCallback? onToggleFlash;
  final bool flashOn;
  final bool flashAvailable;
  final bool busy;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final Color amber = AppTheme.accentOf(Brightness.dark);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 64,
                  height: 56,
                  child: onPickMedia != null
                      ? _DockIconControl(
                          icon: CupertinoIcons.photo_on_rectangle,
                          label: 'Photos',
                          semanticLabel: 'Upload photo from library',
                          onTap: busy ? null : onPickMedia,
                        )
                      : const SizedBox.shrink(),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 160),
                  opacity: busy ? 0.45 : 1.0,
                  child: IgnorePointer(
                    ignoring: busy,
                    child: ScannerCaptureButton(onTap: onCapture),
                  ),
                ),
                SizedBox(
                  width: 64,
                  height: 56,
                  child: (onToggleFlash != null && flashAvailable)
                      ? _DockIconControl(
                          icon: flashOn
                              ? Icons.flashlight_on_rounded
                              : Icons.flashlight_off_outlined,
                          label: flashOn ? 'On' : 'Flash',
                          semanticLabel: flashOn
                              ? 'Turn flashlight off'
                              : 'Turn flashlight on',
                          color: flashOn ? amber : Colors.white,
                          onTap: busy ? null : onToggleFlash,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            if (secondaryLabel != null && onSecondaryTap != null) ...<Widget>[
              const SizedBox(height: 16),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                minimumSize: const Size(44, 40),
                onPressed: busy ? null : onSecondaryTap,
                child: Text(
                  secondaryLabel!,
                  style: AppFonts.ui(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DockIconControl extends StatefulWidget {
  const _DockIconControl({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback? onTap;
  final Color color;

  @override
  State<_DockIconControl> createState() => _DockIconControlState();
}

class _DockIconControlState extends State<_DockIconControl> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: !enabled
              ? 0.32
              : _pressed
              ? 0.48
              : 1.0,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(widget.icon, color: widget.color, size: 25),
              const SizedBox(height: 4),
              Text(
                widget.label,
                style: AppFonts.ui(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: widget.color.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Deep dark borderless alignment scrim for camera viewfinders.
///
/// Uses [scannerGuideRect] so scrim cutout, live OCR region, card-only
/// cropper, and iridescent bloom overlay share identical coordinates.
class ScannerAlignmentScrim extends CustomPainter {
  const ScannerAlignmentScrim({
    this.aspectRatio = 1.586,
    this.horizontalInset = 24.0,
    this.verticalCenterFactor = 0.47,
    this.cornerRadius = 18.0,
    this.scrimOpacity = 0.82,
  });

  final double aspectRatio;
  final double horizontalInset;
  final double verticalCenterFactor;
  final double cornerRadius;
  final double scrimOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect frame = scannerGuideRect(
      size,
      aspectRatio: aspectRatio,
      horizontalInset: horizontalInset,
      verticalCenterFactor: verticalCenterFactor,
    );
    final RRect cutout = RRect.fromRectAndRadius(
      frame,
      Radius.circular(cornerRadius),
    );

    final Path mask = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(cutout)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: scrimOpacity),
    );
  }

  @override
  bool shouldRepaint(covariant ScannerAlignmentScrim old) =>
      old.aspectRatio != aspectRatio ||
      old.horizontalInset != horizontalInset ||
      old.verticalCenterFactor != verticalCenterFactor ||
      old.cornerRadius != cornerRadius ||
      old.scrimOpacity != scrimOpacity;
}

/// A full-width pill action for the scanner's error and permission states.
class ScannerOutlineButton extends StatelessWidget {
  const ScannerOutlineButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: AppTheme.controlHeight,
        decoration: BoxDecoration(
          color: primary ? Colors.white : Colors.transparent,
          border: primary
              ? null
              : Border.all(color: Colors.white.withValues(alpha: 0.24)),
          borderRadius: BorderRadius.circular(AppTheme.radiusButton),
        ),
        child: Center(
          child: Text(
            label,
            style: AppFonts.ui(
              color: primary ? const Color(0xFF111113) : Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
        ),
      ),
    );
  }
}

/// A theme-aware editable row on a scanner's review step.
class ScannerPreviewField extends StatelessWidget {
  const ScannerPreviewField({
    super.key,
    required this.label,
    required this.controller,
    required this.icon,
    this.maxLines = 1,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final Brightness b = Theme.of(context).brightness;
    final bool isDark = b == Brightness.dark;
    final Color ink = AppTheme.ink(b);
    final Color muted = ink.withValues(alpha: 0.56);
    final Color surface = AppTheme.surface(b);
    final Color border = ink.withValues(alpha: isDark ? 0.09 : 0.07);
    final bool multiline = maxLines > 1;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusInput),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: multiline
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(top: multiline ? 14 : 0),
            child: Icon(icon, color: muted, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              maxLines: maxLines,
              onChanged: onChanged,
              style: AppFonts.ui(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
              decoration: InputDecoration(
                labelText: label,
                labelStyle: AppFonts.ui(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: muted,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
