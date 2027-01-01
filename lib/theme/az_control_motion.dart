import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';

/// One rhythm for a press, its release and a change of selection.
/// Still mode keeps immediate colour feedback and the original target size.
class AzControlMotion {
  const AzControlMotion._(this.tier, this.tokens);
  factory AzControlMotion.of(BuildContext context, WidgetRef ref) =>
      AzControlMotion._(azTierOf(context, ref), AzMotion.tokens(context));

  final AzTier tier;
  final AzMotionTokens tokens;
  bool get full => tier == AzTier.full;
  bool get moving => tier != AzTier.still;
  Duration get press => moving ? tokens.fast ~/ 2 : Duration.zero;
  Duration get release => moving ? tokens.fast : Duration.zero;
  Duration get selection => full ? tokens.base : release;
  Curve get curve => tokens.decelerate;
  double get pressedScale => full
      ? .96
      : moving
      ? .98
      : 1;
}
