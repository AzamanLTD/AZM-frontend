// lib/business_kit/face_row.dart
// One person on a card: a face, a name, a line under it, and what is said about
// them at the end. With large text the end moves under the name.

import 'package:flutter/material.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/chat_avatar.dart';

class FaceRow extends StatelessWidget {
  const FaceRow({
    super.key,
    required this.look,
    required this.name,
    this.picture,
    this.detail,
    this.value,
    this.trailing,
    this.onTap,
  });

  final SettingsLook look;
  final String name;
  final String? picture;
  final String? detail;
  final String? value;
  final IconData? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final stack = settingsStacks(context);
    final amount = value == null
        ? null
        : Text(
            value!,
            style: TextStyle(
              color: look.ink,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AzamanHaptics.nav();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ChatAvatar(name: name, imageUrl: picture, size: 42),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (detail != null)
                          Text(
                            detail!,
                            style: TextStyle(
                              color: look.quietInk,
                              fontSize: 13.5,
                            ),
                          ),
                        if (stack) ?amount,
                      ],
                    ),
                  ),
                  if (!stack && amount != null) ...[
                    const SizedBox(width: 10),
                    amount,
                  ],
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    Icon(trailing, size: 17, color: look.quietInk),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
