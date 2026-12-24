// =============================================================================
// SETTINGS — the pieces every settings page is made of.
//
// The upper tone holds the title (with the doodles beside it), the person and
// the page's main control. The lower tone holds soft cards of rows. Rules held
// here:
//
//   * a row that goes nowhere has no chevron and takes no tap;
//   * an unknown value reads "—";
//   * a switch moves when the answer is in, never before: while it is being
//     saved it says so, and a save that failed says what is still true;
//   * rows are at least 60 high, controls at least 44, and at large text the
//     value moves under the title instead of squeezing it;
//   * a screen reader hears one row as one thing.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/doodles/az_doodle_band.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

ShapeBorder settingsShape(double radius) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));

/// One settings page.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.lower,
    this.upper,
    this.scrollKey,
    this.onRefresh,
  });

  final String title;
  final Widget Function(BuildContext context, AzTwoTone tone, SettingsLook look)
  lower;
  final Widget Function(
    BuildContext context,
    AzTwoTone tone,
    SettingsLook look,
  )?
  upper;
  final Key? scrollKey;
  final RefreshCallback? onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final canBack = ModalRoute.of(context)?.canPop ?? false;
    final name = TextPainter(
      text: TextSpan(
        text: title,
        style: AzText.display.copyWith(fontSize: canBack ? 26 : 30),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final titleEnd = (canBack ? 62.0 : 20.0) + name.width;
    name.dispose();
    return AzTwoToneFrame(
      title: title,
      scrollKey: scrollKey,
      onRefresh: onRefresh,
      plainChips: true,
      headerBackdrop: AzDoodleBand(
        page: DoodlePage.settings,
        ink: colors.textPrimary,
        titleWidth: titleEnd,
        opacity: colors.isDark ? 0.26 : 0.24,
      ),
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        child:
            upper?.call(context, tone, SettingsLook.of(tone)) ??
            const SizedBox(width: double.infinity),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: lower(context, tone, SettingsLook.of(tone)),
      ),
    );
  }
}

/// Above a card, straight on the lower tone.
class SettingsGroupTitle extends StatelessWidget {
  const SettingsGroupTitle(this.title, {super.key, required this.look});

  final String title;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Text(
        title,
        style: TextStyle(
          color: look.groundInk,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Under a card, straight on the lower tone.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key, required this.look});

  final String text;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
    child: Text(
      text,
      style: TextStyle(color: look.groundInk, fontSize: 12.5, height: 1.4),
    ),
  );
}

/// Rows on one soft card.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.tone,
    required this.children,
    this.dividers = true,
  });

  final AzTwoTone tone;
  final List<Widget> children;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return Material(
      color: tone.lowerCard,
      shape: settingsShape(30),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (dividers && i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 63, right: 16),
                child: Divider(height: 1, thickness: 1, color: look.divider),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// At large text the value drops under the title.
bool settingsStacks(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

class SettingsIcon extends StatelessWidget {
  const SettingsIcon(
    this.icon, {
    super.key,
    required this.look,
    this.danger = false,
  });

  final IconData icon;
  final SettingsLook look;
  final bool danger;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: ShapeDecoration(
      color: danger ? look.dangerTint : look.iconTint,
      shape: settingsShape(14),
    ),
    alignment: Alignment.center,
    child: Icon(
      icon,
      size: 20,
      color: danger ? look.danger : (look.dark ? look.accent : look.ink),
    ),
  );
}

/// One row: icon, title, a second line, a value, and a chevron only when it
/// goes somewhere.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.look,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.valueSpoken,
    this.danger = false,
    this.trailing,
    this.onTap,
  });

  final SettingsLook look;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;

  /// What a screen reader hears for [value], when the sign alone says little.
  final String? valueSpoken;
  final bool danger;

  /// In place of the value and the chevron.
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null && value!.isNotEmpty;
    final stack = settingsStacks(context);
    final valueText = !hasValue
        ? null
        : Text(
            value!,
            semanticsLabel: valueSpoken ?? (value == '—' ? 'Not known' : null),
            textAlign: stack ? TextAlign.start : TextAlign.end,
            style: TextStyle(
              color: look.quietInk,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          );
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(
          children: [
            SettingsIcon(icon, look: look, danger: danger),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        subtitle!,
                        style: TextStyle(
                          color: look.quietInk,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  if (stack && valueText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: valueText,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              trailing!,
            ] else ...[
              if (!stack && valueText != null) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: valueText,
                ),
              ],
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  color: look.quietInk,
                  size: 16,
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: body);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap!();
          },
          child: body,
        ),
      ),
    );
  }
}

/// A choice that is on or off.
///
/// [value] is the last thing known to be true. While [saving] it does not
/// move; when a save failed, [problem] says so under the title and
/// [onRetry] tries the same choice again.
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.look,
    required this.tone,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.saving = false,
    this.problem,
    this.onRetry,
  });

  final SettingsLook look;
  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String? subtitle;

  /// Null when it is not known.
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final bool saving;
  final String? problem;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final can = value != null && !saving && onChanged != null;
    final second = saving ? 'Saving…' : (problem ?? subtitle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            toggled: value,
            enabled: can,
            liveRegion: saving || problem != null,
            child: InkWell(
              onTap: can
                  ? () {
                      AzamanHaptics.toggle();
                      onChanged!(!value!);
                    }
                  : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
                  child: Row(
                    children: [
                      SettingsIcon(icon, look: look),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: look.ink,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (second != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Text(
                                  second,
                                  style: TextStyle(
                                    color: problem != null && !saving
                                        ? look.danger
                                        : look.quietInk,
                                    fontSize: 12.5,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (value == null)
                        Text(
                          '—',
                          semanticsLabel: 'Not known',
                          style: TextStyle(
                            color: look.quietInk,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else
                        ExcludeSemantics(
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: can ? 1 : 0.55,
                              child: AzToggle(
                                value: value!,
                                colors: tone.lower.copyWith(
                                  accent: look.accent,
                                ),
                                onChanged: can ? onChanged : null,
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
        ),
        if (problem != null && onRetry != null && !saving)
          Padding(
            padding: const EdgeInsets.fromLTRB(63, 0, 16, 10),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SettingsButton(
                look: look,
                label: 'Try again',
                onTap: onRetry,
              ),
            ),
          ),
      ],
    );
  }
}

/// A button on a card or on the lower tone.
class SettingsButton extends StatelessWidget {
  const SettingsButton({
    super.key,
    required this.look,
    required this.label,
    required this.onTap,
    this.icon,
    this.solid = false,
    this.fill,
    this.ink,
    this.busy = false,
  });

  final SettingsLook look;
  final String label;
  final IconData? icon;

  /// The one thing the page is for.
  final bool solid;
  final Color? fill;
  final Color? ink;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = ink ?? (solid ? look.onSolid : look.ink);
    return Semantics(
      button: true,
      enabled: onTap != null && !busy,
      child: Material(
        color: fill ?? (solid ? look.solid : look.iconTint),
        shape: settingsShape(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy || onTap == null
              ? null
              : () {
                  AzamanHaptics.nav();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46, minWidth: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy) ...[
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: text,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else if (icon != null) ...[
                    Icon(icon, size: 18, color: text),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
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
}

/// The page could not be read: what happened, and one way on.
class SettingsProblem extends StatelessWidget {
  const SettingsProblem({
    super.key,
    required this.tone,
    required this.text,
    required this.onRetry,
  });

  final AzTwoTone tone;
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.alert02,
          title: 'We could not load this',
          subtitle: text,
          trailing: SettingsButton(
            look: look,
            label: 'Try again',
            onTap: onRetry,
          ),
        ),
      ],
    );
  }
}

/// The one reminder above the rows, when something needs the person.
class SettingsReminder extends StatelessWidget {
  const SettingsReminder({
    super.key,
    required this.look,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final SettingsLook look;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: Material(
        color: look.solid,
        shape: settingsShape(30),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: ShapeDecoration(
                      color: look.onSolid.withValues(alpha: 0.14),
                      shape: settingsShape(14),
                    ),
                    child: Icon(icon, size: 20, color: look.onSolid),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: look.onSolid,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: look.onSolidQuiet,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 16,
                    color: look.onSolidQuiet,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
