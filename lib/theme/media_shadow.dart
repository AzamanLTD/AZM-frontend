import 'package:flutter/painting.dart';

/// A small downward shadow separates borderless chat photos and floating
/// notifications from the page without drawing a stroke around either one.
const mediaShadow = [
  BoxShadow(color: Color(0x1A000000), blurRadius: 5, offset: Offset(0, 2)),
];
