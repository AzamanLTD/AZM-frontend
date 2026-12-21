// =============================================================================
// Opening a vertical from its porthole.
//
// Eat, Shop, Stay and Ride dive into the EXISTING marketplace home, opened on
// that vertical (the entrance contract the vertical launcher already uses).
// Fuel has no category on the server yet and dives into its own honest page.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';

import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_dive_route.dart';
import 'package:azaman/marketplace/portholes/porthole_glass.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/visual/az_tier.dart';

Future<void> openPortholeVertical(
  BuildContext context, {
  required PortholeVertical vertical,
  required Rect origin,
  required AzTier tier,
  required bool isDark,
}) {
  // Normally already loaded by the row; this only covers a cold start.
  if (tier == AzTier.full) PortholeShaders.warmUp();
  final parent = vertical.wire == null
      ? null
      : ProviderScope.containerOf(context, listen: false);
  return Navigator.of(context).push<void>(
    PortholeDiveRoute<void>(
      vertical: vertical,
      origin: origin,
      tier: tier,
      isDark: isDark,
      builder: (_) => vertical.wire == null
          ? FuelEntranceScreen(isDark: isDark, tier: tier)
          : ProviderScope(
              // A category owns its query and pagination. Returning to the hub
              // must preserve its results and the scroll position beneath us.
              overrides: [
                marketplaceSearchProvider.overrideWith(
                  (ref) => MarketplaceSearchNotifier(ref),
                ),
                businessSearchProvider.overrideWith(
                  (ref) => parent!
                      .read(businessSearchProvider.notifier)
                      .newSession(),
                ),
              ],
              child: MarketplaceHomeScreen(initialCategory: vertical.wire),
            ),
    ),
  );
}
