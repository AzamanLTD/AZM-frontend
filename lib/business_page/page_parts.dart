// lib/business_page/page_parts.dart
// =============================================================================
// What the tools of "Your page" are made of: a drawing to tap, a word to tap,
// groups of words, and one answer with a button that opens its question.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A small sheet with its name under it.
class PageTile extends StatelessWidget {
  const PageTile({
    super.key,
    required this.look,
    required this.name,
    required this.chosen,
    required this.onTap,
    required this.child,
  });

  final SettingsLook look;
  final String name;
  final bool chosen;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    label: name,
    onTap: onTap,
    excludeSemantics: true,
    child: InkWell(
      customBorder: settingsShape(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Column(
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: AzMotion.duration(
                  context,
                  const Duration(milliseconds: 180),
                ),
                padding: const EdgeInsets.all(3),
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: chosen ? look.solid : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: 60 / 84,
                  child: ClipPath(
                    clipper: ShapeBorderClipper(shape: settingsShape(12)),
                    child: child,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              style: AzText.bodyS.copyWith(
                color: chosen ? look.ink : look.groundInk,
                fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The tiles in a row that opens where the chosen one stands.
class PageStrip extends StatefulWidget {
  const PageStrip({super.key, required this.tiles});

  final List<PageTile> tiles;

  @override
  State<PageStrip> createState() => _PageStripState();
}

class _PageStripState extends State<PageStrip> {
  final _chosen = GlobalKey();
  late final int _at = widget.tiles.indexWhere((t) => t.chosen);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _chosen.currentContext;
      if (at != null) Scrollable.ensureVisible(at, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        for (final (i, tile) in widget.tiles.indexed)
          KeyedSubtree(key: i == _at ? _chosen : null, child: tile),
      ],
    ),
  );
}

/// The colour of words and buttons over the pale one behind them.
class PageColours extends StatelessWidget {
  const PageColours({super.key, required this.ink, required this.pale});

  final Color ink;
  final Color pale;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(flex: 3, child: ColoredBox(color: ink)),
      Expanded(flex: 2, child: ColoredBox(color: pale)),
    ],
  );
}

class PagePick extends StatelessWidget {
  const PagePick({
    super.key,
    required this.tone,
    required this.label,
    required this.chosen,
    required this.onTap,
    this.icon,
  });

  final AzTwoTone tone;
  final IconData? icon;
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    final ink = chosen ? look.onSolid : look.ink;
    return Semantics(
      button: true,
      selected: chosen,
      child: Material(
        color: chosen ? look.solid : tone.lowerCard,
        shape: settingsShape(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.toggle();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: ink),
                    const SizedBox(width: 7),
                  ],
                  Text(label, style: AzText.button.copyWith(color: ink)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef PageGroup = (
  String name,
  List<(String word, bool chosen, VoidCallback act)> all,
);

/// Questions with a few words each, side by side.
class PageGroups extends StatelessWidget {
  const PageGroups({super.key, required this.tone, required this.groups});

  final AzTwoTone tone;
  final List<PageGroup> groups;

  @override
  Widget build(BuildContext context) => ListView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    children: [
      for (final (name, all) in groups)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 22),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
                child: Text(
                  name,
                  style: AzText.body.copyWith(
                    color: SettingsLook.of(tone).groundInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (word, chosen, act) in all)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: PagePick(
                        key: ValueKey('page-$name-$word'),
                        tone: tone,
                        label: word,
                        chosen: chosen,
                        onTap: act,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

/// What it is now, and the button that asks.
class PageAnswer extends StatelessWidget {
  const PageAnswer({
    super.key,
    required this.look,
    required this.title,
    required this.under,
    required this.button,
    required this.buttonKey,
    required this.onTap,
  });

  final SettingsLook look;
  final String title;
  final String under;
  final String button;
  final Key buttonKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 22),
    child: Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.title.copyWith(color: look.ink),
              ),
              const SizedBox(height: 3),
              Text(
                under,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AzText.body.copyWith(color: look.groundInk),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        SettingsButton(
          key: buttonKey,
          look: look,
          solid: true,
          label: button,
          onTap: onTap,
        ),
      ],
    ),
  );
}
