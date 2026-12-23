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
