import 'package:flutter/material.dart';

import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// The dining controls have a rounded bottom edge and no gradient strip.
/// The edge moves when the kitchen sends a banner, the guest needs an
/// extra line or somebody scrolls the booking page. Measure it in place.
Widget diningHeader(AzTwoTone tone, Widget child) => DecoratedBox(
  decoration: BoxDecoration(
    color: tone.upperFill,
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
  ),
  child: Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: ToneTide(
          upper: tone.upperFill,
          lower: tone.lowerFill,
          fromBottom: 0,
          anchor: true,
        ),
      ),
      TideArrival(child: child),
    ],
  ),
);

/// Position the lower layer against the next box so list and column
/// layouts both use the same join, without wrapping the scroll view.
Widget diningBody(AzTwoTone tone, Widget child) => Stack(
  fit: StackFit.passthrough,
  children: [
    Positioned.fill(
      child: ToneTide(upper: tone.upperFill, lower: tone.lowerFill, fromTop: 0),
    ),
    TideArrival(lower: true, child: child),
  ],
);
