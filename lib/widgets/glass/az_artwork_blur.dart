import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'az_glass_tier.dart';

/// Softens one decorative layer without sampling anything behind it.
class AzArtworkBlur extends ConsumerWidget {
  const AzArtworkBlur({super.key, required this.sigma, required this.child});

  final double sigma;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (sigma <= 0 || AzGlass.tierOf(context, ref) == AzGlassTier.solid) {
      return child;
    }
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }
}
