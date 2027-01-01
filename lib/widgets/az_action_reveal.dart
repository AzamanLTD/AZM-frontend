import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';

/// Small control trays rise from their anchor without affecting layout or
/// shrinking their hit targets. Changing a choice does not restart the reveal.
class AzActionReveal extends ConsumerWidget {
  const AzActionReveal({super.key, this.transformKey, required this.child});
  final Key? transformKey;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    if (tier == AzTier.still || !AzMotion.of(context).travel) return child;
    final tokens = AzMotion.tokens(context);
    final full = tier == AzTier.full;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: full ? tokens.base : tokens.fast,
      curve: tokens.decelerate,
      child: child,
      builder: (context, t, child) => Transform.scale(
        key: transformKey,
        scale: 1 - (full ? .04 : .02) * (1 - t),
        alignment: Alignment.bottomCenter,
        transformHitTests: false,
        child: child,
      ),
    );
  }
}
