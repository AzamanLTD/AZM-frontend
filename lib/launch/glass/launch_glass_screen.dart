// =============================================================================
// AZAMAN — A LOCKED FEATURE, BEHIND THE BREAKABLE GLASS
//
// The route a waiting feature lands on in the launch edition (plan C.3). It
// replaces the plain "Coming soon" page: the feature's own layout sits behind
// frosted glass, three taps break it, and a clean "Get early access" sheet
// rises. Nothing here can move money: the preview has no controls.
//
// When the feature ships the launch-edition switch goes off and this screen is
// simply never reached; the feature code underneath was never removed.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/glass/breakable_glass.dart';
import 'package:azaman/launch/glass/early_access_sheet.dart';
import 'package:azaman/launch/glass/glass_feature_style.dart';
import 'package:azaman/launch/glass/glass_preview.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class LaunchGlassScreen extends ConsumerStatefulWidget {
  const LaunchGlassScreen({super.key, required this.feature});

  final LaunchFeature feature;

  @override
  ConsumerState<LaunchGlassScreen> createState() => _LaunchGlassScreenState();
}

class _LaunchGlassScreenState extends ConsumerState<LaunchGlassScreen> {
  bool _glassGone = false;

  @override
  void initState() {
    super.initState();
    // Already on the list (joined on another phone)? Then say so, no re-ask.
    Future.microtask(
      () => ref.read(earlyAccessSignupProvider.notifier).refreshMine(),
    );
  }

  void _onBroken() {
    if (!mounted) return;
    setState(() => _glassGone = true);
    showEarlyAccessSheet(context, widget.feature);
  }

  void _back() {
    HapticFeedback.selectionClick();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AzRoutes.shell);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feature = widget.feature;
    final style = GlassFeatureStyle.of(feature);
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    // A screen reader gets the one-activation path, never the animation.
    final tier = MediaQuery.maybeAccessibleNavigationOf(context) == true
        ? AzTier.still
        : azTierOf(context, ref);
    final phase = ref.watch(earlyAccessSignupProvider).phaseOf(feature);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Material(
      color: tone.upperFill,
      child: Stack(
        fit: StackFit.expand,
        children: [
          BreakableGlass(
            tint: style.accent,
            tier: tier,
            dark: tone.upper.isDark,
            semanticLabel:
                '${feature.title} is locked. Activate to see early access.',
            chipLabel: style.lockLabel,
            onBroken: _onBroken,
            child: GlassPreview(feature: feature),
          ),
          Positioned(
            top: top + 8,
            left: 12,
            child: Semantics(
              button: true,
              label: 'Back',
              excludeSemantics: true,
              child: ScaleTap(
                onTap: _back,
                child: Container(
                  key: const ValueKey('glass-back'),
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: const Color(0x59000000),
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: const Icon(
                    HugeIconsStroke.arrowLeft01,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
          if (_glassGone)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16 + bottom,
              child: Semantics(
                button: true,
                label: phase == SignupPhase.joined
                    ? EarlyAccessCopy.onTheList
                    : 'Get early access',
                excludeSemantics: true,
                child: ScaleTap(
                  onTap: () => showEarlyAccessSheet(context, feature),
                  child: Container(
                    key: const ValueKey('glass-open-sheet'),
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: style.accent,
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(40),
                      ),
                      shadows: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 18,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Text(
                      phase == SignupPhase.joined
                          ? EarlyAccessCopy.onTheList
                          : 'Get early access',
                      style: AzText.button.copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
