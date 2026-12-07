// HOME FIT — how much vertical air the resting Home can afford.
//
// Owner direction (7 Dec 2026): on a common 360x800 phone the resting Home
// must show the whole reminder deck above the floating nav, and the top of
// Recent, without a scroll. The gaps between the header icons and the
// greeting, the greeting and the cards, and the Balance/Visa pills and the
// curvy lines are therefore tight on compact phones and open back up on
// tall ones, so a tall phone keeps the airy composition it had.
//
// [HomeFit.of] reads the screen height once per build: 0 on a compact phone
// (800dp tall or less), 1 on a tall one (915dp or more), linear between.
// Each spacing then lerps between its compact and its roomy value. The
// cards, the pills and the reminder deck keep their own sizes; only the air
// between them moves.
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

abstract final class HomeFit {
  /// At or below this screen height every gap takes its compact value.
  static const double compactHeight = 800;

  /// At or above this screen height every gap takes its roomy value.
  static const double roomyHeight = 915;

  /// 0 (compact) .. 1 (roomy) for a screen [height] tall.
  static double forHeight(double height) =>
      ((height - compactHeight) / (roomyHeight - compactHeight)).clamp(
        0.0,
        1.0,
      );

  /// 0 (compact) .. 1 (roomy) for the current screen.
  static double of(BuildContext context) =>
      forHeight(MediaQuery.sizeOf(context).height);

  /// [compact] on a compact phone, [roomy] on a tall one, linear between.
  static double gap(BuildContext context, double compact, double roomy) =>
      lerpDouble(compact, roomy, of(context))!;
}
