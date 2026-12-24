import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The person at the top of a settings page. Unknown reads "—", never a
/// made-up name.
class PersonCard extends StatelessWidget {
  const PersonCard({
    super.key,
    required this.tone,
    required this.user,
    required this.second,
    required this.spokenAction,
    required this.onTap,
    this.showVerified = false,
    this.trailing,
  });

  final AzTwoTone tone;
  final User? user;

  /// The second line, under the name.
  final String second;
  final String spokenAction;
  final VoidCallback onTap;
  final bool showVerified;
  final Widget? trailing;

  static const double _avatar = 62;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    final name = user?.profileName ?? '';
    final shown = name.isEmpty ? '—' : name;
    final verified = showVerified && user?.kycStatus == KycStatus.verified;
    final initial = _Initial(look: look, name: name);
    return Material(
      color: tone.chipFill,
      shape: settingsShape(32),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: [
                spokenAction,
                name.isEmpty ? 'name not known' : name,
                if (verified) 'verified',
              ].join(', '),
              excludeSemantics: true,
              onTap: onTap,
              child: InkWell(
                onTap: () {
                  AzamanHaptics.nav();
                  onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Row(
                    children: [
                      ClipPath(
                        clipper: ShapeBorderClipper(shape: settingsShape(22)),
                        child: SizedBox.square(
                          dimension: _avatar,
                          child: (user?.profilePictureUrl?.isNotEmpty ?? false)
                              ? AzamanNetworkImage(
                                  imageUrl: user!.profilePictureUrl,
                                  width: _avatar,
                                  height: _avatar,
                                  fit: BoxFit.cover,
                                  placeholder: (_, _) => initial,
                                  errorWidget: (_, _, _) => initial,
                                )
                              : initial,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // One long word shrinks before it would split.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                shown,
                                maxLines: 1,
                                style: TextStyle(
                                  color: tone.upper.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    second,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: look.upperQuietInk,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                if (verified) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    HugeIconsSolid.checkmarkBadge02,
                                    size: 16,
                                    color: look.upperGood,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (trailing != null)
            Padding(padding: const EdgeInsets.only(right: 13), child: trailing),
        ],
      ),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial({required this.look, required this.name});

  final SettingsLook look;
  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: look.accent,
    child: Center(
      child: Text(
        name.isEmpty ? '—' : name.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: look.onAccent,
          fontSize: 25,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
