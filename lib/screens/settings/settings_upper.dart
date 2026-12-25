// =============================================================================
// SETTINGS — what sits on the upper tone of a page: its main control, or a few
// numbers that lead somewhere.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The page's main control. With [onChanged] or a [value] it is a switch; the
/// switch keeps its place until the answer is in.
class SettingsUpperCard extends StatelessWidget {
  const SettingsUpperCard({
    super.key,
    required this.tone,
    required this.look,
    required this.icon,
    required this.title,
    required this.second,
    this.good = false,
    this.value,
    this.saving = false,
    this.problem,
    this.onChanged,
    this.onRetry,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final IconData icon;
  final String title;
  final String second;

  /// [second] is good news and gets a tick.
  final bool good;
  final bool? value;
  final bool saving;
  final String? problem;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final can = value != null && !saving && onChanged != null;
    final line = saving ? 'Saving…' : (problem ?? second);
    final ink = tone.upper.textPrimary;
    return Material(
      color: tone.chipFill,
      shape: settingsShape(30),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              toggled: value,
              enabled: value == null ? null : can,
              liveRegion: saving || problem != null,
              child: InkWell(
                onTap: can
                    ? () {
                        AzamanHaptics.toggle();
                        onChanged!(!value!);
                      }
                    : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: ShapeDecoration(
                            color: tone.upperFill,
                            shape: settingsShape(15),
                          ),
                          child: Icon(icon, size: 21, color: ink),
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
                                  color: ink,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Row(
                                children: [
                                  if (good && !saving && problem == null) ...[
                                    Icon(
                                      HugeIconsSolid.checkmarkCircle02,
                                      size: 15,
                                      color: look.upperGood,
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Expanded(
                                    child: Text(
                                      line,
                                      style: TextStyle(
                                        color: problem != null && !saving
                                            ? readableInk(
                                                look.danger,
                                                tone.chipFill,
                                              )
                                            : look.upperQuietInk,
                                        fontSize: 13,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (value != null) ...[
                          const SizedBox(width: 10),
                          ExcludeSemantics(
                            child: IgnorePointer(
                              child: Opacity(
                                opacity: can ? 1 : 0.55,
                                child: AzToggle(
                                  value: value!,
                                  colors: tone.upper.copyWith(
                                    accent: look.accent,
                                  ),
                                  onChanged: can ? onChanged : null,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (problem != null && onRetry != null && !saving)
            Padding(
              padding: const EdgeInsets.fromLTRB(67, 0, 14, 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SettingsButton(
                  look: look,
                  label: 'Try again',
                  fill: tone.upperFill,
                  ink: ink,
                  onTap: onRetry,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A number and what it counts, leading to the list of them.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.tone,
    required this.look,
    required this.icon,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final IconData icon;
  final String label;

  /// Null when it is not known.
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return Semantics(
      button: true,
      label: '$label chats, ${count ?? 'number not known'}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: tone.chipFill,
        shape: settingsShape(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 21, color: ink),
                    const Spacer(),
                    Icon(
                      HugeIconsStroke.arrowRight01,
                      size: 16,
                      color: look.upperQuietInk,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${count ?? '—'}',
                      style: TextStyle(
                        color: ink,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
