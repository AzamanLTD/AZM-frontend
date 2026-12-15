// =============================================================================
// FUEL: the entrance while the vertical is not open
//
// The server has no Fuel business category yet, so there are no stations to
// list. This page says so plainly instead of showing an empty list that looks
// broken. It shows no prices and no figures. The upper tone carries the Fuel
// hero (the forecourt canopy and the pump disc the user just tapped); when the
// stations arrive, the lower tone is replaced by the forecourt.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_fuel_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/visual/az_tier.dart';

class FuelEntranceScreen extends StatelessWidget {
  const FuelEntranceScreen({
    super.key,
    required this.isDark,
    this.tier = AzTier.lite,
  });

  final bool isDark;

  /// The effect tier the dive already resolved (reduced motion gives Still).
  final AzTier tier;

  @override
  Widget build(BuildContext context) {
    // Demo mode shows demo stations; the real app keeps the honest page.
    if (AppConfig.demoMode) return DemoFuelScreen(isDark: isDark, tier: tier);
    final upper = isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF14171F);
    final lower = Color.lerp(PortholeVertical.fuel.color, Colors.black, .35)!;
    return Scaffold(
      key: const ValueKey('fuel-entrance'),
      backgroundColor: lower,
      body: Column(
        children: [
          ColoredBox(
            color: upper,
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: Semantics(
                      button: true,
                      label: 'Back to the marketplace',
                      child: IconButton(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
                      ),
                    ),
                  ),
                  VerticalEntranceHero(
                    vertical: PortholeVertical.fuel,
                    isDark: isDark,
                    tier: tier,
                    ink: ink,
                    mutedInk: ink.withValues(alpha: .7),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Fuel stations are not open yet. Prices and pumps will '
                    'show here when they are, and not before.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .85),
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Price per litre: —',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .7),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
