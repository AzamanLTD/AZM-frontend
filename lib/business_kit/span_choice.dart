// lib/business_kit/span_choice.dart
// How many days a page counts: two or three choices side by side.

import 'package:flutter/material.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SpanChoice extends StatelessWidget {
  const SpanChoice({
    super.key,
    required this.tone,
    required this.look,
    required this.name,
    required this.spans,
    required this.days,
    required this.onDays,
  });

  final AzTwoTone tone;
  final SettingsLook look;

  /// The page it stands on, for the keys: "sales" gives `sales-days-7`.
  final String name;

  /// The number of days, and what it is called.
  final Map<int, String> spans;
  final int days;
  final ValueChanged<int> onDays;

  @override
  Widget build(BuildContext context) {
    Widget one(int value, String words) {
      final chosen = value == days;
      return Expanded(
        child: Semantics(
          button: true,
          selected: chosen,
          child: Material(
            color: chosen ? look.solid : Colors.transparent,
            shape: settingsShape(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('$name-days-$value'),
              onTap: chosen ? null : () => onDays(value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  child: Text(
                    words,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: chosen ? look.onSolid : look.upperQuietInk,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: tone.chipFill,
      shape: settingsShape(20),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [for (final s in spans.entries) one(s.key, s.value)],
        ),
      ),
    );
  }
}
