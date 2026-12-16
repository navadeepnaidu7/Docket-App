import 'package:flutter/widgets.dart';

/// One cut-out from the paper sky, with the pixel size of its WebP so layout
/// can place it before the image decodes. Every file already carries its own
/// baked soft shadow, padded by [pad] pixels on each side.
class PaperPiece {
  const PaperPiece(this.path, this.width, this.height, {this.pad = 0});

  final String path;
  final double width;
  final double height;
  final double pad;

  double get aspect => height / width;

  /// Width of the drawn image when the paper itself (without the shadow
  /// padding) should span [paperWidth].
  double drawnWidthFor(double paperWidth) =>
      paperWidth * width / (width - pad * 2);
}

/// Handmade torn-paper artwork for the onboarding sky. Generated as separate
/// layers so each one can move at its own depth; sources live in
/// tool/design_src/onboarding/paper/.
abstract final class PaperAssets {
  static const String _dir = 'assets/onboarding/paper';

  static const PaperPiece sky = PaperPiece('$_dir/sky.webp', 1315, 1591);
  static const PaperPiece sun = PaperPiece('$_dir/sun.webp', 880, 884, pad: 42);
  static const PaperPiece cloudFar =
      PaperPiece('$_dir/cloudfar.webp', 1395, 533, pad: 30);
  static const PaperPiece cloudBack =
      PaperPiece('$_dir/cloud3.webp', 1349, 444, pad: 30);
  static const PaperPiece cloudMid =
      PaperPiece('$_dir/cloud2.webp', 1426, 533, pad: 33);
  static const PaperPiece cloudFront =
      PaperPiece('$_dir/cloud1.webp', 1416, 568, pad: 33);
  static const PaperPiece cloudWisp =
      PaperPiece('$_dir/cloud4.webp', 1428, 459, pad: 33);
  static const PaperPiece ground =
      PaperPiece('$_dir/ground.webp', 1378, 1688, pad: 44);
  static const PaperPiece door = PaperPiece('$_dir/door.webp', 595, 897, pad: 44);
  static const PaperPiece passport =
      PaperPiece('$_dir/passport.webp', 710, 806, pad: 66);
  static const PaperPiece lock = PaperPiece('$_dir/lock.webp', 593, 812, pad: 56);
  static const PaperPiece train =
      PaperPiece('$_dir/train.webp', 1386, 313, pad: 30);
  static const PaperPiece plane =
      PaperPiece('$_dir/plane.webp', 1136, 506, pad: 68);
  static const PaperPiece phone =
      PaperPiece('$_dir/phone.webp', 1039, 918, pad: 56);
  static const PaperPiece ticketBlue =
      PaperPiece('$_dir/ticket1.webp', 454, 389, pad: 40);
  static const PaperPiece ticketAmber =
      PaperPiece('$_dir/ticket2.webp', 457, 291, pad: 40);
  static const PaperPiece ticketRed =
      PaperPiece('$_dir/ticket3.webp', 463, 349, pad: 40);

  static const String appIcon = 'assets/branding/docket_icon.png';

  static const List<PaperPiece> all = <PaperPiece>[
    sky,
    sun,
    cloudFar,
    cloudBack,
    cloudMid,
    cloudFront,
    cloudWisp,
    ground,
    door,
    passport,
    lock,
    train,
    plane,
    phone,
    ticketBlue,
    ticketAmber,
    ticketRed,
  ];

  /// Decodes every layer so the first frame of the intro has all of them.
  static Future<void> precache(BuildContext context) {
    return Future.wait(<Future<void>>[
      for (final PaperPiece piece in all)
        precacheImage(AssetImage(piece.path), context),
      precacheImage(const AssetImage(appIcon), context),
    ]);
  }
}
