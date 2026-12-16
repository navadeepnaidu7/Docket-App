import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'features/scan_preview/scan_morph_preview_screen.dart';
import 'shared/widgets/scan_morph/scan_morph_shaders.dart';

/// Standalone preview of the iridescent document scan sweep and radial
/// chromatic portal morph, with no wallet, storage, camera hardware or backend
/// behind it.
///
/// Run on an emulator, phone, or desktop with:
/// `flutter run -t lib/main_scan_morph_preview.dart`
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await ScanMorphShaders.warmUp();
  runApp(const _ScanMorphPreviewApp());
}

class _ScanMorphPreviewApp extends StatelessWidget {
  const _ScanMorphPreviewApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Docket Scan Morph Preview',
      theme: ThemeData.dark(useMaterial3: true),
      home: const ScanMorphPreviewScreen(),
    );
  }
}
