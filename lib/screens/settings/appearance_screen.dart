// =============================================================================
// APPEARANCE — how the app looks, moves, sounds and feels.
//
// Everything here is kept on the phone and works at once, so the controls move
// when they are touched and the page itself shows the result.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/movement_choice.dart';
import 'package:azaman/providers/launcher_habits.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/text_size_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
    title: 'Appearance',
    upper: (context, tone, look) => _Modes(tone: tone),
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle('Card colour', look: look),
        _CardColours(tone: tone, look: look),
        SettingsGroupTitle('Movement', look: look),
        _Movement(tone: tone, look: look),
        SettingsGroupTitle('Text size', look: look),
        _TextSize(tone: tone, look: look),
        SettingsGroupTitle('Sound and touch', look: look),
        _SoundAndTouch(tone: tone, look: look),
      ],
    ),
  );
}

// ── Light, dark, match phone ────────────────────────────────────────────────

class _Modes extends ConsumerWidget {
  const _Modes({required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final stack = MediaQuery.textScalerOf(context).scale(16) > 24;
    final modes = [
      _Mode(
        key: const ValueKey('appearance-light'),
        tone: tone,
        label: 'Light',
        chosen: !theme.matchesPhone && !theme.colors.isDark,
        preview: _Preview(dark: false, card: theme.cardVariant),
        onTap: () => ref.read(themeProvider).setTheme(AzamanTheme.light),
      ),
      _Mode(
        key: const ValueKey('appearance-dark'),
        tone: tone,
        label: 'Dark',
        chosen: !theme.matchesPhone && theme.colors.isDark,
        preview: _Preview(dark: true, card: theme.cardVariant),
        onTap: () => ref.read(themeProvider).setTheme(AzamanTheme.dark),
      ),
      _Mode(
        key: const ValueKey('appearance-phone'),
        tone: tone,
        label: 'Match phone',
        chosen: theme.matchesPhone,
        preview: Row(
          children: [
            Expanded(child: _Preview(dark: false, card: theme.cardVariant)),
            Expanded(child: _Preview(dark: true, card: theme.cardVariant)),
          ],
        ),
        onTap: () => ref.read(themeProvider).matchPhone(),
      ),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Light or dark',
      child: stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, m) in modes.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  m,
                ],
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, m) in modes.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: m),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Mode extends StatelessWidget {
  const _Mode({
    super.key,
    required this.tone,
    required this.label,
    required this.chosen,
    required this.preview,
    required this.onTap,
  });

  final AzTwoTone tone;
  final String label;
  final bool chosen;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: Material(
        color: tone.chipFill,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(26),
          side: chosen
              ? BorderSide(color: tone.upper.textPrimary, width: 2.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.confirm();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    height: 96,
                    width: double.infinity,
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(18),
                      child: preview,
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    heightFactor: 1,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tone.upper.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A page in small: the person's own card colour under the panel.
class _Preview extends StatelessWidget {
  const _Preview({required this.dark, required this.card});

  final bool dark;
  final BalanceCardVariant card;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PreviewPainter(
      panel: homePanelFill(dark),
      ground: homeLowerFill(dark, card),
      ink: dark ? Colors.white : const Color(0xFF15181C),
      veil: dark ? const Color(0x29FFFFFF) : const Color(0x73FFFFFF),
    ),
    child: const SizedBox.expand(),
  );
}

class _PreviewPainter extends CustomPainter {
  const _PreviewPainter({
    required this.panel,
    required this.ground,
    required this.ink,
    required this.veil,
  });

  final Color panel;
  final Color ground;
  final Color ink;
  final Color veil;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [panel, panel, ground, ground],
          stops: const [0, 0.44, 0.58, 1],
        ).createShader(all),
    );
    void line(double top, double from, double to, Color color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              size.width * from,
              size.height * top,
              size.width * to,
              size.height * (top + 0.12),
            ),
            const Radius.circular(5),
          ),
          Paint()..color = color,
        );
    line(0.12, 0.10, 0.55, ink);
    line(0.62, 0.10, 0.90, veil);
    line(0.80, 0.10, 0.90, veil);
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      old.panel != panel ||
      old.ground != ground ||
      old.ink != ink ||
      old.veil != veil;
}

// ── The twelve card colours ─────────────────────────────────────────────────

class _CardColours extends ConsumerWidget {
  const _CardColours({required this.tone, required this.look});

  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    return SettingsCard(
      tone: tone,
      dividers: false,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Card colour',
            child: LayoutBuilder(
              builder: (context, box) {
                // Six across where they fit at 44, fewer on a narrow phone.
                final across = (box.maxWidth / 46).floor().clamp(4, 6);
                return Wrap(
                  children: [
                    for (final card in BalanceCardVariant.values)
                      SizedBox(
                        width: box.maxWidth / across,
                        height: 54,
                        child: _Swatch(
                          card: card,
                          look: look,
                          chosen: theme.cardVariant == card,
                          onTap: () {
                            AzamanHaptics.confirm();
                            ref.read(themeProvider).setCardVariant(card);
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        SettingsControlTitle(
          theme.cardVariant.label,
          subtitle: 'Colours the lower half of every page',
          look: look,
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.card,
    required this.look,
    required this.chosen,
    required this.onTap,
  });

  final BalanceCardVariant card;
  final SettingsLook look;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      key: ValueKey('card-colour-${card.name}'),
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      label: card.label,
      child: InkWell(
        onTap: chosen ? null : onTap,
        customBorder: settingsShape(18),
        child: Center(
          child: Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(5),
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(20),
                side: chosen
                    ? BorderSide(color: look.ink, width: 2.5)
                    : BorderSide.none,
              ),
            ),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(15),
                  // A swatch the colour of its card still shows its edge.
                  side: BorderSide(color: look.divider),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    homeLowerFill(false, card),
                    homeLowerFill(false, card),
                    kCardPalettes[card]!.bright,
                    kCardPalettes[card]!.bright,
                  ],
                  stops: const [0, 0.49, 0.51, 1],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ── Movement ────────────────────────────────────────────────────────────────

class _Movement extends ConsumerWidget {
  const _Movement({required this.tone, required this.look});

  final AzTwoTone tone;
  final SettingsLook look;

  String _says(AzTierOverride choice, AzTier now) => switch (choice) {
    AzTierOverride.auto =>
      'Follows your phone. Right now: '
          '${switch (now) {
            AzTier.full => 'Full',
            AzTier.lite => 'Lite',
            AzTier.still => 'Still',
          }}.',
    AzTierOverride.full when now == AzTier.still =>
      'Full is selected. Nothing moves, because your phone asks for less movement.',
    AzTierOverride.full => 'All movement and effects.',
    AzTierOverride.lite when now == AzTier.still =>
      'Solid bars instead of glass. Nothing moves, because your phone asks '
          'for less movement.',
    AzTierOverride.lite =>
      'Short movement and solid bars instead of glass. Good for older phones.',
    AzTierOverride.still => 'No movement. Pages change at once.',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(movementProvider);
    final sensory = ref.watch(sensoryProvider);
    return SettingsCard(
      tone: tone,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsControlTitle(
              'How much moves',
              subtitle: _says(choice, azTierOf(context, ref)),
              look: look,
            ),
            SettingsSegments<AzTierOverride>(
              key: const ValueKey('appearance-movement'),
              look: look,
              name: 'How much moves',
              choices: const [
                (AzTierOverride.auto, 'Auto'),
                (AzTierOverride.full, 'Full'),
                (AzTierOverride.lite, 'Lite'),
                (AzTierOverride.still, 'Still'),
              ],
              value: choice,
              onChanged: (v) => setMovement(ref, v),
            ),
          ],
        ),
        SettingsSwitchRow(
          key: const ValueKey('appearance-doodles'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.paintBrush01,
          title: 'Doodles',
          subtitle: 'The small drawings at the top of pages',
          value: sensory.prefs.ambientMotionEnabled,
          onChanged: (v) =>
              ref.read(sensoryProvider).setAmbientMotionEnabled(v),
        ),
      ],
    );
  }
}

// ── Text size ───────────────────────────────────────────────────────────────

class _TextSize extends ConsumerWidget {
  const _TextSize({required this.tone, required this.look});

  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(textSizeProvider);
    // The phone's own size while it is followed.
    final now = MediaQuery.textScalerOf(context).scale(16) / 16;
    final notifier = ref.read(textSizeProvider.notifier);
    return SettingsCard(
      tone: tone,
      dividers: false,
      children: [
        SettingsSwitchRow(
          key: const ValueKey('appearance-text-phone'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.textFont,
          title: 'Same as my phone',
          value: chosen == null,
          // Turning it off keeps the text about as large as it is.
          onChanged: (follow) =>
              notifier.set(follow ? null : kTextSizes[nearestTextSize(now)].$1),
        ),
        SettingsSteps(
          key: const ValueKey('appearance-text-size'),
          look: look,
          name: 'Text size',
          labels: [for (final (_, name) in kTextSizes) name],
          value: nearestTextSize(chosen ?? now),
          onChanged: chosen == null
              ? null
              : (i) => notifier.set(kTextSizes[i].$1),
        ),
      ],
    );
  }
}

// ── Sound and touch ─────────────────────────────────────────────────────────

enum _Sounds { all, success, off }

class _SoundAndTouch extends ConsumerWidget {
  const _SoundAndTouch({required this.tone, required this.look});

  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(sensoryProvider).prefs;
    return SettingsCard(
      tone: tone,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsControlTitle('Sounds', look: look),
            SettingsSegments<_Sounds>(
              key: const ValueKey('appearance-sounds'),
              look: look,
              name: 'Sounds',
              choices: const [
                (_Sounds.all, 'All'),
                (_Sounds.success, 'Success only'),
                (_Sounds.off, 'Off'),
              ],
              value: !prefs.soundEnabled
                  ? _Sounds.off
                  : prefs.soundSuccessOnly
                  ? _Sounds.success
                  : _Sounds.all,
              onChanged: (v) async {
                final sensory = ref.read(sensoryProvider);
                if (v != _Sounds.off) {
                  await sensory.setSoundSuccessOnly(v == _Sounds.success);
                }
                await sensory.setSoundEnabled(v != _Sounds.off);
              },
            ),
          ],
        ),
        _ChatSoundCheck(look: look, enabled: prefs.soundEnabled),
        if (prefs.soundEnabled)
          _ChatSoundCheck(look: look, enabled: true, reaction: true),
        SettingsSwitchRow(
          key: const ValueKey('appearance-vibration'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.touch01,
          title: 'Vibration',
          value: prefs.hapticsEnabled,
          onChanged: (v) => ref.read(sensoryProvider).setHapticsEnabled(v),
        ),
        // The actions open with a hold on the middle button. Not every hand
        // can hold still.
        SettingsSwitchRow(
          key: const ValueKey('appearance-one-tap'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.tap01,
          title: 'Open actions with one tap',
          subtitle: 'A tap on the Azaman button while you are Home',
          value: ref.watch(launcherHabitsProvider.select((h) => h.oneTap)),
          onChanged: (v) =>
              ref.read(launcherHabitsProvider.notifier).setOneTap(v),
        ),
      ],
    );
  }
}

class _ChatSoundCheck extends StatefulWidget {
  const _ChatSoundCheck({
    required this.look,
    required this.enabled,
    this.reaction = false,
  });
  final bool reaction;

  final SettingsLook look;
  final bool enabled;

  @override
  State<_ChatSoundCheck> createState() => _ChatSoundCheckState();
}

class _ChatSoundCheckState extends State<_ChatSoundCheck> {
  bool _checking = false;
  SoundCheck? _result;

  @override
  void didUpdateWidget(_ChatSoundCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _result = null;
  }

  Future<void> _check() async {
    if (_checking || !widget.enabled) return;
    setState(() => _checking = true);
    final result = await (widget.reaction
        ? ChatSounds.checkReactionSound()
        : ChatSounds.checkSentSound());
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = widget.enabled ? result : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hint = switch (widget.enabled ? _result : SoundCheck.disabled) {
      SoundCheck.silent => 'Your phone is in silent mode.',
      SoundCheck.vibrate => 'Your phone is set to vibrate.',
      SoundCheck.muted =>
        'Notification volume is muted. Turn it up to hear chat sounds.',
      SoundCheck.interruptions =>
        'Do Not Disturb is on. It may silence chat sounds.',
      SoundCheck.disabled => 'Turn on sounds to try it.',
      SoundCheck.busy => 'Try again after a call, recording or voice note.',
      SoundCheck.unavailable => 'Could not play the sound. Tap to try again.',
      SoundCheck.requested
          when Theme.of(context).platform == TargetPlatform.android =>
        'No sound? Check notification volume, silent mode and Do Not Disturb.',
      SoundCheck.requested => 'No sound? Check your volume and silent mode.',
      null => null,
    };
    final last = _result == SoundCheck.requested && widget.enabled
        ? ChatSounds.lastOutcome(
            widget.reaction ? ChatCue.reaction : ChatCue.sent,
          )
        : null;
    return Semantics(
      liveRegion: _result != null,
      child: SettingsRow(
        key: ValueKey(
          widget.reaction
              ? 'appearance-reaction-sound'
              : 'appearance-sent-sound',
        ),
        look: widget.look,
        icon: HugeIconsStroke.playCircle,
        title: widget.reaction
            ? 'Play reaction sound'
            : 'Play sent message sound',
        subtitle: last == null
            ? hint
            : "Last ${widget.reaction ? 'reaction' : 'send'} · ${last.message}",
        trailing: const SizedBox.shrink(),
        onTap: widget.enabled && !_checking ? _check : null,
      ),
    );
  }
}
