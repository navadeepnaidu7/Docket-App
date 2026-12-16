/// Chrome shared by the MRZ, ID and payment-card scanners.
///
/// Camera chrome sits over a live preview and is therefore always light-on-dark
/// regardless of the app theme. Review inputs inherit [AppTheme] so they match
/// the rest of the wallet in both light and dark modes.
library;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// A 44x44 translucent icon button for use over a camera preview.
class ScannerGlassButton extends StatelessWidget {
  const ScannerGlassButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.dark = false,
  });

  final IconData icon;
  final VoidCallback onTap;

  /// Inverts the button for a light surface rather than the dark viewfinder.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: dark
              ? Colors.black.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.14),
          shape: BoxShape.circle,
          border: Border.all(
            color: dark
                ? Colors.black.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Icon(icon, color: dark ? AppTheme.ink(Brightness.light) : Colors.white, size: 20),
      ),
    );
  }
}

/// Minimal dark viewfinder header shared across ID, passport and card scanners.
class ScannerTopBar extends StatelessWidget {
  const ScannerTopBar({
    super.key,
    required this.title,
    required this.onBack,
    this.backIcon = Icons.close_rounded,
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
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        child: Row(
          children: <Widget>[
            ScannerGlassButton(icon: backIcon, onTap: onBack),
            Expanded(
              child: Center(
                child: Text(
                  title,
                  style: AppFonts.ui(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Align(
                alignment: Alignment.centerRight,
                child: trailing ?? const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quiet translucent status indicator over the dark scanner scrim.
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: locked ? 0.14 : 0.09),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(
          color: locked
              ? AppTheme.success.withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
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
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.90),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Deep dark borderless alignment scrim for camera viewfinders.
///
/// Replaces thick boxed borders with a clean dark mask surrounding a clear
/// rounded alignment window whose geometry matches `cardGuideRegion`.
class ScannerAlignmentScrim extends CustomPainter {
  const ScannerAlignmentScrim({
    this.aspectRatio = 1.586,
    this.horizontalInset = 24.0,
    this.cornerRadius = 18.0,
    this.locked = false,
  });

  final double aspectRatio;
  final double horizontalInset;
  final double cornerRadius;

  /// Adds a soft ambient outer halo when live frame consensus locks on.
  final bool locked;

  @override
  void paint(Canvas canvas, Size size) {
    final double frameW = (size.width - horizontalInset * 2).clamp(1.0, size.width);
    final double frameH = frameW / aspectRatio;
    final double frameTop = (size.height - frameH) / 2;
    final RRect cutout = RRect.fromRectAndRadius(
      Rect.fromLTWH(horizontalInset, frameTop, frameW, frameH),
      Radius.circular(cornerRadius),
    );

    final Path mask = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(cutout)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );

    // Subtle soft ambient lock halo — still completely borderless.
    if (locked) {
      canvas.drawRRect(
        cutout,
        Paint()
          ..color = AppTheme.success.withValues(alpha: 0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 14),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ScannerAlignmentScrim old) =>
      old.aspectRatio != aspectRatio ||
      old.horizontalInset != horizontalInset ||
      old.cornerRadius != cornerRadius ||
      old.locked != locked;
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
          color: primary ? Colors.white : Colors.white.withValues(alpha: 0.08),
          border: primary
              ? null
              : Border.all(color: Colors.white.withValues(alpha: 0.18)),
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
