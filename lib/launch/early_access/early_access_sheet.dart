// =============================================================================
// AZAMAN — THE "GET EARLY ACCESS" SHEET
//
// What the early-access screen opens. One simple form:
//
//   [Notify me]  ->  Saving…  ->  You're on the list
//                             ->  Could not save. Try again.
//
// Someone who is not signed in gives an email or a phone number in one plain
// field above the button (a signed-in member's account is the contact, so the
// field is not shown). The text is sent once and never kept or logged.
//
// "You're on the list" appears only after the server confirmed (see
// early_access_signup.dart). Two tones: the mode's upper tone, the feature's
// colour on the button, a squircle tile, no glow.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/early_access/launch_feature_style.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Opens the early-access sheet for [feature]. Completes when it is closed.
Future<void> showEarlyAccessSheet(BuildContext context, LaunchFeature feature) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x66000000),
    builder: (_) => EarlyAccessSheet(feature: feature),
  );
}

class EarlyAccessSheet extends ConsumerStatefulWidget {
  const EarlyAccessSheet({super.key, required this.feature});

  final LaunchFeature feature;

  @override
  ConsumerState<EarlyAccessSheet> createState() => _EarlyAccessSheetState();
}

class _EarlyAccessSheetState extends ConsumerState<EarlyAccessSheet> {
  final TextEditingController _contact = TextEditingController();

  LaunchFeature get feature => widget.feature;

  @override
  void initState() {
    super.initState();
    // A signed-in member who joined on another phone is on the list already.
    Future.microtask(
      () => ref.read(earlyAccessSignupProvider.notifier).refreshMine(),
    );
  }

  @override
  void dispose() {
    _contact.dispose();
    super.dispose();
  }

  void _join() {
    HapticFeedback.selectionClick();
    ref
        .read(earlyAccessSignupProvider.notifier)
        .join(feature, contactText: _contact.text);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(earlyAccessSignedInProvider);
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final style = LaunchFeatureStyle.of(feature);
    final phase = ref.watch(earlyAccessSignupProvider).phaseOf(feature);
    final ink = tone.upper.textPrimary;
    final second = tone.upper.textSecondary;
    // A modal safe area protects the top and sides, but not the bottom.
    final bottom = math.max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewInsetsOf(context).bottom,
    );
    void close() => Navigator.of(context).maybePop();

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: 'Get early access to ${feature.title}',
      child: Container(
        key: const ValueKey('early-access-sheet'),
        margin: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
        decoration: ShapeDecoration(
          color: tone.upperFill,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(64),
          ),
          shadows: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 28,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keep the secondary action reachable while the form scrolls.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ExcludeSemantics(
                      child: Container(
                        width: 56,
                        height: 56,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: style.accent,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(36),
                          ),
                        ),
                        child: Icon(style.icon, size: 26, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Get early access',
                      key: const ValueKey('early-access-title'),
                      style: AzText.display.copyWith(color: ink, fontSize: 28),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      style.sheetLine,
                      key: const ValueKey('early-access-line'),
                      style: AzText.body.copyWith(color: second),
                    ),
                    const SizedBox(height: 18),
                    if (phase == SignupPhase.joined)
                      _OnTheList(feature: feature, ink: ink, second: second)
                    else ...[
                      if (!signedIn || phase == SignupPhase.badContact) ...[
                        _ContactField(
                          controller: _contact,
                          ink: ink,
                          second: second,
                          enabled: phase != SignupPhase.saving,
                          onSubmit: _join,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _NotifyButton(
                        accent: style.accent,
                        busy: phase == SignupPhase.saving,
                        onTap: _join,
                      ),
                      if (phase == SignupPhase.badContact) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            EarlyAccessCopy.badContact,
                            key: const ValueKey('early-access-bad-contact'),
                            textAlign: TextAlign.center,
                            style: AzText.body.copyWith(color: ink),
                          ),
                        ),
                      ],
                      if (phase == SignupPhase.failed) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            EarlyAccessCopy.failed,
                            key: const ValueKey('early-access-failed'),
                            textAlign: TextAlign.center,
                            style: AzText.body.copyWith(color: ink),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.center,
              child: Semantics(
                button: true,
                label: phase == SignupPhase.joined ? 'Done' : 'Not now',
                onTap: close,
                excludeSemantics: true,
                child: ScaleTap(
                  onTap: close,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          phase == SignupPhase.joined ? 'Done' : 'Not now',
                          key: const ValueKey('early-access-close'),
                          style: AzText.button.copyWith(color: ink),
                        ),
                      ),
                    ),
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

class _ContactField extends StatelessWidget {
  const _ContactField({
    required this.controller,
    required this.ink,
    required this.second,
    required this.enabled,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final Color ink;
  final Color second;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ShapeDecoration(
        color: ink.withValues(alpha: 0.08),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: TextField(
        key: const ValueKey('early-access-contact'),
        controller: controller,
        enabled: enabled,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [
          AutofillHints.email,
          AutofillHints.telephoneNumber,
        ],
        onSubmitted: (_) => onSubmit(),
        style: AzText.body.copyWith(color: ink),
        cursorColor: ink,
        decoration: InputDecoration(
          border: InputBorder.none,
          labelText: EarlyAccessCopy.contactLabel,
          labelStyle: AzText.body.copyWith(color: second),
          hintText: EarlyAccessCopy.contactHint,
          hintStyle: AzText.body.copyWith(color: second.withValues(alpha: 0.7)),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

class _NotifyButton extends StatelessWidget {
  const _NotifyButton({
    required this.accent,
    required this.busy,
    required this.onTap,
  });

  final Color accent;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = busy ? EarlyAccessCopy.saving : EarlyAccessCopy.notifyMe;
    return Semantics(
      button: true,
      enabled: !busy,
      onTap: busy ? null : onTap,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: busy ? null : onTap,
        child: Container(
          key: const ValueKey('early-access-notify'),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: ShapeDecoration(
            color: busy ? accent.withValues(alpha: 0.6) : accent,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(40),
            ),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!busy) ...[
                const Icon(
                  HugeIconsStroke.notification01,
                  size: 20,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AzText.button.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown only after the server confirmed.
class _OnTheList extends StatelessWidget {
  const _OnTheList({
    required this.feature,
    required this.ink,
    required this.second,
  });

  final LaunchFeature feature;
  final Color ink;
  final Color second;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      label:
          '${EarlyAccessCopy.onTheList}. We will tell you when '
          '${feature.title} opens.',
      excludeSemantics: true,
      child: Row(
        key: const ValueKey('early-access-joined'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(HugeIconsStroke.checkmarkCircle02, color: ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  EarlyAccessCopy.onTheList,
                  style: AzText.title.copyWith(color: ink),
                ),
                const SizedBox(height: 4),
                Text(
                  'We will tell you when ${feature.title} opens.',
                  style: AzText.body.copyWith(color: second),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
