// =============================================================================
// AZAMAN — THE EARLY-ACCESS SCREEN FOR A WAITING FEATURE
//
// In the launch edition (plan C.3) a feature that is not released simply does
// not appear anywhere in the app: no button, no pill, no tile, no card. The
// one place its name still shows is this screen, reached only by a link
// (a deep link or a notification address that lands on the feature's path) or
// from Developer options. Its single job is the "Notify me" sign-up.
//
// Nothing here can move money: there is no preview and no control other than
// the sign-up.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/launch/early_access/early_access_sheet.dart';
import 'package:azaman/launch/early_access/launch_feature_style.dart';
import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ComingSoonScreen extends ConsumerStatefulWidget {
  const ComingSoonScreen({super.key, required this.feature});

  final LaunchFeature feature;

  @override
  ConsumerState<ComingSoonScreen> createState() => _ComingSoonScreenState();
}

class _ComingSoonScreenState extends ConsumerState<ComingSoonScreen> {
  @override
  void initState() {
    super.initState();
    // Already on the list (joined on another phone)? Then say so, no re-ask.
    Future.microtask(
      () => ref.read(earlyAccessSignupProvider.notifier).refreshMine(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feature = widget.feature;
    final style = LaunchFeatureStyle.of(feature);
    final phase = ref.watch(earlyAccessSignupProvider).phaseOf(feature);
    final joined = phase == SignupPhase.joined;

    void openSheet() {
      HapticFeedback.selectionClick();
      showEarlyAccessSheet(context, feature);
    }

    return AzTwoToneFrame(
      title: feature.title,
      // A deep link has nothing to pop to, so Back always leads somewhere.
      showBack: true,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AzRoutes.shell);
        }
      },
      doodles: DoodlePage.home,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: style.accent,
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(40),
                ),
              ),
              child: Icon(style.icon, size: 28, color: Colors.white),
            ),
            const SizedBox(height: 18),
            Text(
              style.tagline,
              key: const ValueKey('coming-soon-tagline'),
              style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
            ),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              style.sheetLine,
              style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
            ),
            const SizedBox(height: 20),
            Semantics(
              button: true,
              label: joined ? EarlyAccessCopy.onTheList : 'Notify me',
              excludeSemantics: true,
              onTap: openSheet,
              child: ScaleTap(
                onTap: openSheet,
                child: Container(
                  key: const ValueKey('coming-soon-notify'),
                  constraints: const BoxConstraints(minHeight: 52),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: style.accent,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(40),
                    ),
                  ),
                  child: Text(
                    joined ? EarlyAccessCopy.onTheList : 'Notify me',
                    style: AzText.button.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
