import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme/app_theme.dart';
import 'scanner_chrome.dart';

/// A scanner's full-screen message: close button on top, [children] centred.
class ScannerMessageView extends StatelessWidget {
  const ScannerMessageView({
    super.key,
    required this.onClose,
    required this.children,
    this.closeLabel,
  });

  final VoidCallback onClose;
  final String? closeLabel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: CupertinoIcons.xmark,
                semanticLabel: closeLabel,
                onTap: onClose,
              ),
            ),
            const Spacer(),
            ...children,
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// Camera access was refused: open settings, pick a photo, or type it in.
class ScannerPermissionView extends StatelessWidget {
  const ScannerPermissionView({
    super.key,
    required this.message,
    required this.onClose,
    required this.onPickMedia,
    required this.onManual,
    this.closeLabel,
    this.settingsLabel = 'Open settings',
    this.manualLabel = 'Enter manually',
  });

  final String message;
  final VoidCallback onClose;
  final VoidCallback onPickMedia;
  final VoidCallback onManual;
  final String? closeLabel;
  final String settingsLabel;
  final String manualLabel;

  @override
  Widget build(BuildContext context) => ScannerMessageView(
    onClose: onClose,
    closeLabel: closeLabel,
    children: <Widget>[
      Icon(
        CupertinoIcons.camera,
        color: Colors.white.withValues(alpha: 0.56),
        size: 56,
      ),
      const SizedBox(height: 22),
      Text(
        'Camera access needed',
        textAlign: TextAlign.center,
        style: AppFonts.ui(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        message,
        textAlign: TextAlign.center,
        style: AppFonts.ui(
          color: Colors.white.withValues(alpha: 0.64),
          fontSize: 15,
          height: 1.4,
        ),
      ),
      ..._actions(
        primaryLabel: settingsLabel,
        onPrimary: openAppSettings,
        onPickMedia: onPickMedia,
        manualLabel: manualLabel,
        onManual: onManual,
      ),
    ],
  );
}

/// The scan did not read: try again, pick a photo, or type it in.
class ScannerErrorView extends StatelessWidget {
  const ScannerErrorView({
    super.key,
    required this.title,
    required this.message,
    required this.onClose,
    required this.onRetry,
    required this.onPickMedia,
  });

  final String title;
  final String message;
  final VoidCallback onClose;
  final VoidCallback onRetry;
  final VoidCallback onPickMedia;

  @override
  Widget build(BuildContext context) => ScannerMessageView(
    onClose: onClose,
    children: <Widget>[
      Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          color: AppTheme.danger.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.close_rounded,
          color: AppTheme.danger,
          size: 38,
        ),
      ),
      const SizedBox(height: 22),
      Text(
        title,
        style: AppFonts.ui(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        message,
        textAlign: TextAlign.center,
        style: AppFonts.ui(
          color: Colors.white.withValues(alpha: 0.62),
          fontSize: 15,
          height: 1.45,
        ),
      ),
      ..._actions(
        primaryLabel: 'Try again',
        onPrimary: onRetry,
        onPickMedia: onPickMedia,
        manualLabel: 'Enter manually',
        onManual: onClose,
      ),
    ],
  );
}

List<Widget> _actions({
  required String primaryLabel,
  required VoidCallback onPrimary,
  required VoidCallback onPickMedia,
  required String manualLabel,
  required VoidCallback onManual,
}) => <Widget>[
  const SizedBox(height: 28),
  ScannerOutlineButton(label: primaryLabel, primary: true, onTap: onPrimary),
  const SizedBox(height: 12),
  ScannerOutlineButton(label: 'Choose from Photos', onTap: onPickMedia),
  const SizedBox(height: 12),
  CupertinoButton(
    onPressed: onManual,
    child: Text(
      manualLabel,
      style: AppFonts.ui(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: Colors.white.withValues(alpha: 0.84),
      ),
    ),
  ),
];
