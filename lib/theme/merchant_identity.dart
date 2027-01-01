import 'package:flutter/material.dart';

/// Choose the higher-contrast opaque label for an opaque merchant colour.
Color merchantInk(Color background) {
  final light = background.computeLuminance() + .05;
  return light / .05 > 1.05 / light ? Colors.black : Colors.white;
}

String merchantInitials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .take(2)
    .map((word) => word.characters.first.toUpperCase())
    .join();

/// Keep the same letters from the welcome through the collapsed masthead.
/// In a name such as Palm & Pepper the ampersand is not an initial.
String storefrontInitials(String name) {
  final letters = merchantInitials(
    name.split(RegExp(r'\s+')).where((part) => part != '&').join(' '),
  );
  return letters.isEmpty ? '—' : letters;
}

/// Keep the network and memory cache keys fixed as a 78 dp merchant logo
/// shrinks into its 36 dp slot. Match the usual contain-fit oversampling.
const double storefrontLogoRequestWidth = 78 * 1.5;
