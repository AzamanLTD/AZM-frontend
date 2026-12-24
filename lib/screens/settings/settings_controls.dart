// =============================================================================
// SETTINGS — controls that offer more than on and off.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';

/// One of a few, side by side; under each other when the text is large.
class SettingsSegments<T> extends StatelessWidget {
  const SettingsSegments({
    super.key,
    required this.look,
    required this.name,
    required this.choices,
    required this.value,
    required this.onChanged,
  });

  final SettingsLook look;

  /// What is being chosen, for a screen reader.
  final String name;
  final List<(T, String)> choices;

  /// Null when it is not known: none is marked.
  final T? value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final stack = settingsStacks(context);
    final parts = [
      for (final (choice, label) in choices)
        _Part(
          look: look,
          label: label,
          chosen: choice == value,
          onTap: onChanged == null || choice == value
              ? null
              : () {
                  AzamanHaptics.toggle();
                  onChanged!(choice);
                },
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: name,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: look.iconTint,
            shape: settingsShape(17),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: stack
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: parts,
                  )
                : Row(children: [for (final p in parts) Expanded(child: p)]),
          ),
        ),
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part({
    required this.look,
    required this.label,
    required this.chosen,
    required this.onTap,
  });

  final SettingsLook look;
  final String label;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      enabled: chosen || onTap != null,
      child: Material(
        color: chosen ? look.accent : Colors.transparent,
        shape: settingsShape(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Center(
                heightFactor: 1,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: chosen ? look.onAccent : look.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A title and a line above a control on a card.
class SettingsControlTitle extends StatelessWidget {
  const SettingsControlTitle(
    this.title, {
    super.key,
    this.subtitle,
    required this.look,
  });

  final String title;
  final String? subtitle;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 13, 16, 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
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
      ],
    ),
  );
}

/// Steps from small to large. Null [onChanged]: shown, not moved.
class SettingsSteps extends StatelessWidget {
  const SettingsSteps({
    super.key,
    required this.look,
    required this.name,
    required this.labels,
    required this.value,
    required this.onChanged,
  });

  final SettingsLook look;
  final String name;
  final List<String> labels;
  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = onChanged == null ? look.quietInk : look.ink;
    Widget letter(double size) => ExcludeSemantics(
      child: Text(
        'A',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: ink,
          fontSize: size,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          letter(13),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: name,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    activeTrackColor: look.accent,
                    inactiveTrackColor: look.accent.withValues(alpha: 0.24),
                    disabledActiveTrackColor: look.accent.withValues(
                      alpha: 0.4,
                    ),
                    disabledInactiveTrackColor: look.accent.withValues(
                      alpha: 0.16,
                    ),
                    thumbColor: look.accent,
                    disabledThumbColor: look.quietInk,
                    overlayColor: look.accent.withValues(alpha: 0.12),
                    activeTickMarkColor: look.onAccent.withValues(alpha: 0.6),
                    inactiveTickMarkColor: look.accent.withValues(alpha: 0.6),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 11,
                      disabledThumbRadius: 9,
                      elevation: 0,
                      pressedElevation: 0,
                    ),
                  ),
                  child: Slider(
                    max: (labels.length - 1).toDouble(),
                    divisions: labels.length - 1,
                    value: value.toDouble(),
                    semanticFormatterCallback: (v) => labels[v.round()],
                    onChanged: onChanged == null
                        ? null
                        : (v) {
                            if (v.round() == value) return;
                            AzamanHaptics.selection();
                            onChanged!(v.round());
                          },
                  ),
                ),
              ),
            ),
          ),
          letter(21),
        ],
      ),
    );
  }
}
