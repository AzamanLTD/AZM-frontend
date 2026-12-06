// =============================================================================
// AZAMAN GLASS — THE FLOATING NAV PILL
//
// A glass pill holding a row of equal-width items, with the ACTIVE item sitting
// in a highlighted capsule that slides between items. The slide is short and
// eased (AzGlass.slide); with animations disabled it lands instantly.
//
// The nav owns no navigation logic: the host passes the row (taps, long
// presses, badges and semantics stay with the host) and the selected index.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/glass/az_glass_controls.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';

class AzGlassNav extends ConsumerWidget {
  const AzGlassNav({
    super.key,
    required this.itemCount,
    required this.selectedIndex,
    required this.child,
    this.opacity = 1,
    this.capsuleInset = 4,
    this.tier = AzGlassTier.full,
  });

  /// How many equal-width items [child] lays out.
  final int itemCount;

  /// The active item, or null to hide the capsule (a row that is not a set of
  /// items, like the focused Marketplace search row).
  final int? selectedIndex;

  /// The row. It must lay out [itemCount] equal-width items for the capsule
  /// to sit under the active one.
  final Widget child;

  /// Content opacity (the nav's scroll compression). The glass keeps its
  /// blur; only its tint and the content thin out.
  final double opacity;

  /// The gap between the capsule and the pill's edge.
  final double capsuleInset;

  final AzGlassTier tier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final animate = AzGlass.animate(context);
    final index = selectedIndex;

    return AzGlassSurface(
      tier: tier,
      opacity: opacity,
      child: Opacity(
        opacity: opacity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = itemCount > 0 ? constraints.maxWidth / itemCount : 0.0;
            final showCapsule =
                index != null && index >= 0 && index < itemCount && slot > 0;
            return Stack(
              children: [
                if (showCapsule)
                  AnimatedPositioned(
                    key: const ValueKey('glass-nav-capsule'),
                    duration: animate ? AzGlass.slide : Duration.zero,
                    curve: AzGlass.slideCurve,
                    left: slot * index + capsuleInset,
                    width: slot - capsuleInset * 2,
                    top: capsuleInset,
                    bottom: capsuleInset,
                    child: AzGlassPill(
                      tier: tier,
                      accent: colors.accent,
                      // Already on glass: tint, rim and sheen, no second blur.
                      backdrop: false,
                    ),
                  ),
                Positioned.fill(child: child),
              ],
            );
          },
        ),
      ),
    );
  }
}
