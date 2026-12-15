// lib/widgets/home/home_vertical_entrances.dart
// =============================================================================
// AZAMAN — HOME: THE FIVE WORLDS
//
// Eat, Shop, Stay, Ride, Fuel: one squircle tile each, in that world's own
// colour, side by side. A tap dives into the world (the same entrance the
// Marketplace uses); Fuel opens its own honest page.
//
// The tiles are flat colour with one icon, so they cost nothing to draw and
// read at a glance. Nothing here is locked at launch: every world is open to
// look at.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// The icon for each world, shared with the Recently viewed cards.
IconData homeVerticalIcon(PortholeVertical v) => switch (v) {
  PortholeVertical.eat => HugeIconsSolid.restaurant01,
  PortholeVertical.shop => HugeIconsSolid.shoppingBag01,
  PortholeVertical.stay => HugeIconsSolid.hotel01,
  PortholeVertical.ride => HugeIconsSolid.bus01,
  PortholeVertical.fuel => HugeIconsSolid.fuelStation,
};

/// Which world a business category belongs to, or null when it belongs to
/// none of the five (it then keeps a neutral look).
PortholeVertical? homeVerticalForCategory(String category) {
  for (final v in PortholeVertical.values) {
    if (v.wire != null && v.wire == category) return v;
  }
  return null;
}

class HomeVerticalEntrances extends ConsumerWidget {
  const HomeVerticalEntrances({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    return Column(
      key: const ValueKey('home-vertical-entrances'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Text(
            'Explore',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
        const SizedBox(height: AzSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Row(
            children: [
              for (final v in PortholeVertical.defaultOrder) ...[
                if (v != PortholeVertical.defaultOrder.first)
                  const SizedBox(width: AzSpace.sm),
                Expanded(
                  child: _VerticalTile(vertical: v, colors: colors),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _VerticalTile extends ConsumerWidget {
  const _VerticalTile({required this.vertical, required this.colors});

  final PortholeVertical vertical;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = vertical.color;
    final deep = Color.lerp(base, Colors.black, 0.28)!;
    return Semantics(
      button: true,
      label: '${vertical.label}. ${vertical.description}',
      excludeSemantics: true,
      child: ScaleTap(
        key: ValueKey('home-vertical-${vertical.name}'),
        onTap: () => _open(context, ref),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [base, deep],
                  ),
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(34),
                  ),
                  shadows: [
                    BoxShadow(
                      color: deep.withValues(alpha: colors.isDark ? 0.5 : 0.32),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    homeVerticalIcon(vertical),
                    size: 26,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              vertical.label,
              maxLines: 1,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    AzamanHaptics.nav();
    final box = context.findRenderObject();
    final origin = box is RenderBox && box.attached
        ? box.localToGlobal(Offset.zero) & box.size
        : Rect.zero;
    openPortholeVertical(
      context,
      vertical: vertical,
      origin: origin,
      tier: azTierOf(context, ref),
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
  }
}
