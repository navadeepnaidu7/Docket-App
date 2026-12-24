import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/assets/app_assets.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/bounce_tap.dart';
import '../../../dashboard/presentation/settings/about_screens.dart'
    show mailToDeveloper, openDeveloperLink;
import 'graphite_kit.dart';
import 'graphite_pages.dart';

TextStyle get graphiteHeading => AppFonts.ui(
  fontSize: 29,
  height: 1.15,
  letterSpacing: -0.8,
  fontWeight: FontWeight.w700,
  color: Graphite.title,
);

/// A quiet pause between the feature illustrations and the completion ring.
class GraphiteAccount extends StatelessWidget {
  const GraphiteAccount({
    super.key,
    required this.page,
    required this.busy,
    required this.onSignIn,
    required this.onGuest,
  });

  final GraphitePage page;
  final bool busy;
  final VoidCallback onSignIn;
  final VoidCallback onGuest;

  static const String _terms =
      'https://docket.navadeepnaidu.com/terms-of-service';

  @override
  Widget build(BuildContext context) {
    final bool compact = MediaQuery.sizeOf(context).height < 680;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 424),
        child: CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: <Widget>[
                    const Spacer(flex: 4),
                    const SizedBox(height: 16),
                    CustomPaint(
                      size: Size.square(compact ? 64 : 96),
                      painter: const _AccountMark(),
                    ),
                    SizedBox(height: compact ? 16 : 26),
                    Semantics(
                      header: true,
                      child: Text(
                        page.title,
                        style: graphiteHeading,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 304),
                      child: Text(
                        page.body.single.text,
                        textAlign: TextAlign.center,
                        style: AppFonts.ui(
                          fontSize: 17,
                          height: 1.4,
                          letterSpacing: -0.2,
                          color: Graphite.body,
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 24 : 40),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 318),
                      child: GraphiteButton(
                        onTap: busy ? null : onSignIn,
                        child: busy
                            ? Semantics(
                                liveRegion: true,
                                label: 'Signing in',
                                child: const CupertinoActivityIndicator(
                                  color: Graphite.page,
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  SvgPicture.asset(
                                    AppAssets.googleMark,
                                    width: 20,
                                    height: 20,
                                    excludeFromSemantics: true,
                                  ),
                                  const SizedBox(width: 10),
                                  const Text('Continue with Google'),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    GraphiteTextAction(
                      label: 'Continue without an account',
                      onTap: busy ? null : onGuest,
                    ),
                    SizedBox(height: compact ? 8 : 24),
                    const Spacer(flex: 5),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: <Widget>[
                        GraphiteTextAction(
                          label: 'Contact support',
                          link: true,
                          onTap: () => mailToDeveloper(context),
                        ),
                        GraphiteTextAction(
                          label: 'Terms of Service',
                          link: true,
                          onTap: () => openDeveloperLink(context, _terms),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountMark extends CustomPainter {
  const _AccountMark();

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final GraphitePen pen = GraphitePen(
      canvas,
      view: Offset.zero & size,
      origin: center,
      scale: 1,
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(size.width / 96);
    pen.glow(Offset.zero, 114, 3.7, 0.56);
    pen.docketMark(graphitePose(ry: -0.24, rx: 0.08), 72);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AccountMark oldDelegate) => false;
}

class GraphiteButton extends StatelessWidget {
  const GraphiteButton({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: BounceTap(
        onTap: onTap,
        child: Container(
          height: 52,
          width: double.infinity,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const ShapeDecoration(
            shape: StadiumBorder(),
            color: Graphite.title,
          ),
          child: DefaultTextStyle(
            style: AppFonts.ui(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: Graphite.page,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        ),
      ),
    );
  }
}

class GraphiteTextAction extends StatelessWidget {
  const GraphiteTextAction({
    super.key,
    required this.label,
    required this.onTap,
    this.link = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool link;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: !link,
      link: link,
      enabled: onTap != null,
      child: BounceTap(
        onTap: onTap,
        hapticFeedback: !link,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 72),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                fontSize: link ? 13 : 15,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.1,
                color: Graphite.body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
