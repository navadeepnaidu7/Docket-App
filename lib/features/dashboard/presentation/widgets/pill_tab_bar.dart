import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/assets/app_assets.dart';
import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/motion/smooth_curves.dart';

import '../../application/nav_labels_provider.dart';
import 'nav_bar_svg_icon.dart';

class PillTabBar extends StatefulWidget {
  const PillTabBar({super.key, required this.controller});
  final TabController controller;

  @override
  State<PillTabBar> createState() => _PillTabBarState();
}

class _PillTabBarState extends State<PillTabBar> {
  @override
  void initState() {
    super.initState();
    widget.controller.animation!.addListener(_onTabAnim);
  }

  @override
  void dispose() {
    widget.controller.animation!.removeListener(_onTabAnim);
    super.dispose();
  }

  void _onTabAnim() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final double t = (widget.controller.animation!.value).clamp(0.0, 1.0);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      // 7% narrower than the original 250. Kept even so the active-tab
      // highlight, which is a widthFactor of 0.5, still lands on whole pixels.
      width: 232,
      height: 82,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141416) : Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: isDark
            ? Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.5,
              )
            : Border.all(
                color: Colors.black.withValues(alpha: 0.06),
                width: 0.5,
              ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          ActiveTabHighlight(t: t),
          // Labels
          Row(
            children: [
              TabLabel(
                label: 'IDs',
                iconBuilder:
                    (
                      context,
                      progress,
                      activeColor,
                      inactiveColor,
                      showLabels,
                    ) {
                      return NavBarSvgIcon(
                        filledAsset: AppAssets.navIdsFilled,
                        unfilledAsset: AppAssets.navIdsUnfilled,
                        activeColor: activeColor,
                        inactiveColor: inactiveColor,
                        width: showLabels ? 42 : 52,
                        height: showLabels ? 36 : 44,
                        progress: progress,
                      );
                    },
                index: 0,
                controller: widget.controller,
                t: t,
              ),
              TabLabel(
                label: 'Passes',
                iconBuilder:
                    (
                      context,
                      progress,
                      activeColor,
                      inactiveColor,
                      showLabels,
                    ) {
                      return NavBarSvgIcon(
                        filledAsset: AppAssets.navPassesFilled,
                        unfilledAsset: AppAssets.navPassesUnfilled,
                        activeColor: activeColor,
                        inactiveColor: inactiveColor,
                        width: showLabels ? 36 : 44,
                        height: showLabels ? 36 : 44,
                        progress: progress,
                        offsetX: 3.5,
                      );
                    },
                index: 1,
                controller: widget.controller,
                t: t,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ActiveTabHighlight extends StatelessWidget {
  const ActiveTabHighlight({super.key, required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color pillColor = isDark
        ? const Color(0xFF2C2C2E)
        : const Color(0xFFE5E5EA);

    return Align(
      alignment: Alignment(t * 2 - 1, 0),
      child: FractionallySizedBox(
        widthFactor: 0.5,
        heightFactor: 1.0,
        child: Padding(
          padding: const EdgeInsets.all(5.0),
          child: Container(
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
      ),
    );
  }
}

class TabLabel extends ConsumerWidget {
  const TabLabel({
    super.key,
    required this.label,
    required this.iconBuilder,
    required this.index,
    required this.controller,
    required this.t,
  });

  final String label;
  final Widget Function(
    BuildContext context,
    double progress,
    Color activeColor,
    Color inactiveColor,
    bool showLabels,
  )
  iconBuilder;
  final int index;
  final TabController controller;
  final double t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double progress = index == 0 ? 1 - t : t;
    final bool showLabels = ref.watch(showNavLabelsProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    final Color activeIconColor = isDark
        ? Colors.white
        : const Color(0xFF1C1C1E);
    final Color inactiveIconColor = const Color(0xFF8E8E93);
    final Color activeTextColor = isDark
        ? Colors.white
        : const Color(0xFF1C1C1E);
    final Color inactiveTextColor = const Color(0xFF8E8E93);
    final Color labelColor = Color.lerp(
      inactiveTextColor,
      activeTextColor,
      progress,
    )!;

    void select() {
      HapticService.select();
      controller.animateTo(
        index,
        duration: MediaQuery.disableAnimationsOf(context)
            ? reducedSwitchDuration
            : stepSwitchDuration,
        curve: strongEaseOut,
      );
    }

    // What a platform tab bar tells a screen reader: the tab's name even when
    // labels are hidden, that it is one of a set, and which one is selected.
    return Expanded(
      child: Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: controller.index == index,
        label: label,
        onTap: select,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: select,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOutCubic,
                child: iconBuilder(
                  context,
                  progress,
                  activeIconColor,
                  inactiveIconColor,
                  showLabels,
                ),
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: showLabels ? 1.0 : 0.0,
                curve: Curves.easeInOutCubic,
                child: showLabels
                    ? Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: SizedBox(
                          width: double.infinity,
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: progress >= 0.5
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              letterSpacing: -0.1,
                              color: labelColor,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
