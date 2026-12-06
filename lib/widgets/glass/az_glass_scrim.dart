// =============================================================================
// AZAMAN GLASS — THE DE-EMPHASIS SCRIM
//
// The full-screen layer behind an open + launcher: the content behind it goes
// slightly out of focus and dims. [progress] (0..1) is the launcher's own
// open animation.
//
// full / frosted: a modest blur (sigma 5 at full progress) plus a dim.
// solid:          no blur at all; a slightly stronger dim keeps the actions
//                 just as readable over the page.
// =============================================================================

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';

class AzGlassScrim extends ConsumerWidget {
  const AzGlassScrim({
    super.key,
    required this.progress,
    this.tier = AzGlassTier.full,
  });

  /// 0 = invisible, 1 = fully applied.
  final double progress;
  final AzGlassTier tier;

  /// Blur at full progress. Kept modest so the page stays recognisable.
  static const double maxBlur = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final resolved = AzGlass.tierOf(context, ref, requested: tier);
    final t = progress.clamp(0.0, 1.0);
    final solid = resolved == AzGlassTier.solid;
    final dim = ColoredBox(
      color: colors.background.withValues(alpha: (solid ? 0.62 : 0.50) * t),
      child: const SizedBox.expand(),
    );
    if (solid || t == 0) return dim;
    final sigma = maxBlur * t;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: dim,
    );
  }
}
