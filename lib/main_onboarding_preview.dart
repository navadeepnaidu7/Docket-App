import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'features/onboarding/presentation/paper/paper_onboarding.dart';

/// Standalone preview of the paper onboarding, with no wallet, storage or
/// account behind it. Run with `flutter run -t lib/main_onboarding_preview.dart`.
/// Finishing the flow replays it from the start.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const _PreviewApp());
}

class _PreviewApp extends StatefulWidget {
  const _PreviewApp();

  @override
  State<_PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<_PreviewApp> {
  int _run = 0;

  void _replay() => setState(() => _run++);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Docket onboarding',
      home: PaperOnboarding(
        key: ValueKey<int>(_run),
        onSignIn: _replay,
        onSkipSignIn: _replay,
      ),
    );
  }
}
