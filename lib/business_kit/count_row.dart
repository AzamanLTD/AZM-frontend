// lib/business_kit/count_row.dart
// =============================================================================
// HOW MANY OF ONE THING: its picture, its name, and one less or one more.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';

class CountRow extends StatelessWidget {
  const CountRow({
    super.key,
    required this.look,
    required this.name,
    required this.count,
    required this.onChanged,
    this.most = 999,
    this.words,
    this.picture,
    this.id = '',
  });

  final SettingsLook look;
  final String name;
  final int count;
  final int most;
  final String? words;
  final String? picture;

  /// Ends the keys of the two buttons: `less-<id>`, `more-<id>`.
  final String id;
  final ValueChanged<int> onChanged;

  Widget _one(IconData icon, String key, String spoken, int to) {
    final can = to >= 0 && to <= most;
    return Semantics(
      button: true,
      enabled: can,
      label: spoken,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey(key),
        radius: 26,
        onTap: can
            ? () {
                AzamanHaptics.toggle();
                onChanged(to);
              }
            : null,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: Opacity(
              opacity: can ? 1 : 0.3,
              child: Container(
                width: 34,
                height: 34,
                decoration: ShapeDecoration(
                  color: look.iconTint,
                  shape: settingsShape(13),
                ),
                child: Icon(icon, size: 17, color: look.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _one(
          HugeIconsStroke.minusSign,
          'less-$id',
          'One less $name',
          count - 1,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 24),
          child: Text(
            '$count',
            key: ValueKey('count-$id'),
            semanticsLabel: '$count of $name',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        _one(HugeIconsStroke.plusSign, 'more-$id', 'One more $name', count + 1),
      ],
    );
    final stack = settingsStacks(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: OnePicture(
                  url: picture,
                  look: look,
                  side: 44,
                  icon: HugeIconsStroke.package,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: look.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (words != null)
                      Text(
                        words!,
                        style: TextStyle(color: look.quietInk, fontSize: 12.5),
                      ),
                  ],
                ),
              ),
              if (!stack) buttons,
            ],
          ),
          if (stack) buttons,
        ],
      ),
    );
  }
}
