// What the steps of the sign-in page share: its headings, and the printed card
// as a panel to put a picture or the mark on.

import 'package:flutter/material.dart';

import 'package:azaman/screens/settings/settings_kit.dart' show settingsShape;

/// The page's headings, in the bundled display serif. Large text still grows
/// them, up to the point where a single word would no longer fit a phone.
class WelcomeHeading extends StatelessWidget {
  const WelcomeHeading(
    this.text, {
    super.key,
    required this.size,
    required this.ink,
  });
  final String text;
  final double size;
  final Color ink;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textAlign: TextAlign.center,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: TextStyle(
        fontFamily: 'DMSerifDisplay',
        fontSize: size,
        height: 1.02,
        letterSpacing: -0.8,
        fontWeight: FontWeight.w400,
        color: ink,
      ),
    ),
  );
}

/// Whether the step has to save room: a short phone, or a keyboard.
bool welcomeIsSmall(BuildContext context) {
  final view = MediaQuery.of(context);
  return view.size.height - view.viewInsets.bottom < 760;
}

/// The person's printed card, as wide as the page.
class WelcomePanel extends StatelessWidget {
  const WelcomePanel({super.key, required this.print, required this.child});
  final Widget print;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipPath(
      clipper: ShapeBorderClipper(shape: settingsShape(44)),
      child: SizedBox(
        height: welcomeIsSmall(context) ? 104 : 148,
        child: Stack(
          fit: StackFit.expand,
          children: [
            print,
            Center(child: child),
          ],
        ),
      ),
    ),
  );
}
