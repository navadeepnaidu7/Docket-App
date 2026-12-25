import 'package:flutter/material.dart';

import '../../../core/wallet/wallet_card_metrics.dart';
import '../../../shared/widgets/flip_tilt_card.dart';
import '../domain/id_document.dart';
import 'cards/id_card_registry.dart';
import 'cards/id_wallet_shared.dart';

/// Horizontal wallet shell for ID documents with 3D tilt + tap-flip.
/// Card faces are resolved per document type via [IdCardRegistry].
class WalletIdCard extends FlipTiltCard {
  WalletIdCard({
    super.key,
    required this.document,
    super.onLongPress,
    super.backdropTilt,
  }) : super(
         aspect: WalletCardMetrics.idAspect,
         content: document,
         identity: (document.id, document.type),
         front: () => IdCardRegistry.buildFront(document),
         back: () => IdCardRegistry.buildBack(document),
         sheen: _sheen,
         lazyBack: true,
       );

  final IdDocument document;

  static Widget _sheen(double tiltX, double tiltY) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const <Color>[
          Colors.transparent,
          Color(0x14FFFFFF),
          Colors.transparent,
        ],
        transform: IdCardSlideGradient(tiltY * 800),
      ),
    ),
  );
}
