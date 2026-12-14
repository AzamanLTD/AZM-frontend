// =============================================================================
// AZAMAN — COMING SOON (the launch edition's calm state)
//
// What a waiting feature shows in place of itself. Two tones, a squircle icon,
// one honest sentence, and an optional "Tell me when it's ready".
//
// Honesty rules held here:
//   * the page never shows a balance, an amount or a figure;
//   * the action keeps the interest on this phone and says so; it never says
//     "joined" or "on the list" because the server has confirmed nothing;
//   * if the interest cannot be stored, the page says that instead.
//
// Motion: Full rises and fades in once, Lite fades in, Still (and reduced
// motion) shows it at rest.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/early_access_interest.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The words and icon for each waiting feature. No amounts, no balances.
({IconData icon, String line}) _copyFor(LaunchFeature f) => switch (f) {
  LaunchFeature.save => (
    icon: HugeIconsSolid.piggyBank,
    line:
        'Saving goals are not open yet. We will open them when they are '
        'ready to be done properly.',
  ),
  LaunchFeature.susu => (
    icon: HugeIconsSolid.userGroup,
    line:
        'Susu circles are not open yet. We will open them when they are '
        'ready to be done properly.',
  ),
  LaunchFeature.bills => (
    icon: HugeIconsSolid.invoice01,
    line:
        'Paying bills in Azaman is not open yet. We will open it when it '
        'is ready to be done properly.',
  ),
  LaunchFeature.send => (
    icon: HugeIconsSolid.arrowUpRight01,
    line:
        'Sending and requesting inside a chat is not open yet. Chatting, '
        'photos and voice notes work as usual.',
  ),
  LaunchFeature.walletTools => (
    icon: HugeIconsSolid.wallet01,
    line:
        'This part of the wallet is not open yet. We will open it when it '
        'is ready to be done properly.',
  ),
};

class LaunchComingSoonScreen extends ConsumerStatefulWidget {
  const LaunchComingSoonScreen({super.key, required this.feature});

  final LaunchFeature feature;

  @override
  ConsumerState<LaunchComingSoonScreen> createState() =>
      _LaunchComingSoonScreenState();
}

class _LaunchComingSoonScreenState
    extends ConsumerState<LaunchComingSoonScreen> {
  bool _saving = false;
  bool _failed = false;

  Future<void> _tellMe() async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _saving = true;
      _failed = false;
    });
    final ok = await ref
        .read(earlyAccessInterestProvider.notifier)
        .save(widget.feature);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _failed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final feature = widget.feature;
    final copy = _copyFor(feature);
    final interest = ref.watch(earlyAccessInterestProvider);
    final saved = interest.isSavedOnPhone(feature);
    final tier = azTierOf(context, ref);

    return AzTwoToneFrame(
      title: feature.title,
      titleKey: const ValueKey('coming-soon-title'),
      scrollKey: const ValueKey('coming-soon-scroll'),
      doodles: DoodlePage.home,
      upper: (context, tone) => _Reveal(
        tier: tier,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  key: const ValueKey('coming-soon-icon'),
                  width: 72,
                  height: 72,
                  decoration: ShapeDecoration(
                    color: tone.chipFill,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(44),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    copy.icon,
                    size: 30,
                    color: tone.upper.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Coming soon',
                key: const ValueKey('coming-soon-headline'),
                style: AzText.display.copyWith(
                  color: tone.upper.textPrimary,
                  fontSize: 30,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                copy.line,
                key: const ValueKey('coming-soon-line'),
                style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
              ),
            ],
          ),
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AzFrameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Open today',
                    style: AzText.title.copyWith(color: tone.lowerInk),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Chat, follow stores, then order or book across Eat, '
                    'Shop, Stay, Ride and Fuel. You pay with a mobile money '
                    'prompt on your phone.',
                    style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (saved)
              _SavedNote(key: const ValueKey('coming-soon-saved'), tone: tone)
            else
              _TellMeButton(tone: tone, busy: _saving, onTap: _tellMe),
            if (_failed) ...[
              const SizedBox(height: 10),
              Text(
                'We could not keep that on this phone. Please try again.',
                key: const ValueKey('coming-soon-failed'),
                style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.center,
              child: _HomeLink(tone: tone),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({required this.tier, required this.child});

  final AzTier tier;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (tier == AzTier.still) return child;
    final full = tier == AzTier.full;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: full ? 360 : 160),
      curve: Curves.easeOutCubic,
      builder: (context, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, full ? (1 - t) * 8 : 0),
          child: c,
        ),
      ),
      child: child,
    );
  }
}

class _TellMeButton extends StatelessWidget {
  const _TellMeButton({
    required this.tone,
    required this.busy,
    required this.onTap,
  });

  final AzTwoTone tone;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    return Semantics(
      button: true,
      enabled: !busy,
      label: "Tell me when it's ready",
      excludeSemantics: true,
      child: ScaleTap(
        onTap: busy ? null : onTap,
        child: Container(
          key: const ValueKey('coming-soon-tell-me'),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: ShapeDecoration(
            color: ink,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(40),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            "Tell me when it's ready",
            textAlign: TextAlign.center,
            style: AzText.button.copyWith(color: tone.lowerFill),
          ),
        ),
      ),
    );
  }
}

/// Shown once the interest is stored. It says where it is kept, and that
/// nothing has gone to Azaman, because nothing has.
class _SavedNote extends StatelessWidget {
  const _SavedNote({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    return AzFrameCard(
      semanticLabel: 'Noted on this phone. Not sent to Azaman yet.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(HugeIconsStroke.checkmarkCircle02, color: tone.lowerInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Noted on this phone',
                  style: AzText.title.copyWith(color: tone.lowerInk),
                ),
                const SizedBox(height: 4),
                Text(
                  'It has not been sent to Azaman yet. Early-access sign-up '
                  'is not open, and we will not say you are on a list until '
                  'we can confirm it.',
                  style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeLink extends StatelessWidget {
  const _HomeLink({required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back to Home',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () => context.go(AzRoutes.shell),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Back to Home',
                key: const ValueKey('coming-soon-home'),
                style: AzText.button.copyWith(color: tone.lowerSecondaryInk),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
