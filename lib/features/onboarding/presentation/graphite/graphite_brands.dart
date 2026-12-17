import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/assets/app_assets.dart';

/// Brand colour as a finish on the graphite card: an anodised body, a foil
/// stub and the brand's own mark in one colour. Deliberately not the real
/// pass faces, which the wallet itself shows.
enum GraphiteBrand {
  emirates(
    asset: AppAssets.onboardingEmirates,
    mark: Size(70, 48.5),
    deep: Color(0xFF42070F),
    body: Color(0xFF921222),
    foil: Color(0xFFD9B878),
    glow: Color(0xFFC8102E),
  ),
  district(
    asset: AppAssets.districtLogo,
    mark: Size(96, 38.7),
    deep: Color(0xFF1E0D50),
    body: Color(0xFF4A2BB2),
    foil: Color(0xFFB18CF0),
    glow: Color(0xFF6B42F6),
  ),
  bookMyShow(
    asset: AppAssets.bookMyShowLogo,
    mark: Size(48, 48),
    deep: Color(0xFF4E081D),
    body: Color(0xFFB51F3B),
    foil: Color(0xFFE27C8A),
    glow: Color(0xFFE22636),
  ),
  indigo(
    asset: AppAssets.onboardingIndigo,
    mark: Size(88, 24.1),
    deep: Color(0xFF060D40),
    body: Color(0xFF182E96),
    foil: Color(0xFF8299EA),
    glow: Color(0xFF2A46D8),
  );

  const GraphiteBrand({
    required this.asset,
    required this.mark,
    required this.deep,
    required this.body,
    required this.foil,
    required this.glow,
  });

  final String asset;

  /// Size of the mark on a card, in stage units.
  final Size mark;
  final Color deep;
  final Color body;
  final Color foil;
  final Color glow;

  static final Map<GraphiteBrand, ui.Image> _marks =
      <GraphiteBrand, ui.Image>{};

  /// Null until [precache] has run; the card keeps its plain glyph instead.
  ui.Image? get image => _marks[this];

  /// Rasterises the marks once, so the painter only ever draws images. A mark
  /// that fails to load is left out.
  static Future<void> precache() => Future.wait(<Future<void>>[
    for (final GraphiteBrand brand in values)
      if (brand.image == null) brand._load(),
  ]);

  Future<void> _load() async {
    try {
      final PictureInfo svg = await vg.loadPicture(SvgAssetLoader(asset), null);
      const double density = 4;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..scale(
          mark.width * density / svg.size.width,
          mark.height * density / svg.size.height,
        )
        ..drawPicture(svg.picture);
      final ui.Picture picture = recorder.endRecording();
      _marks[this] = await picture.toImage(
        (mark.width * density).ceil(),
        (mark.height * density).ceil(),
      );
      picture.dispose();
      svg.picture.dispose();
    } catch (_) {
      // Decoration only.
    }
  }
}
