// =============================================================================
// Opening a vertical from its porthole.
//
// Eat, Shop, Stay and Ride dive into the EXISTING marketplace home, opened on
// that vertical (the entrance contract the vertical launcher already uses).
// Fuel has no category on the server yet and dives into its own honest page.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'porthole_row.dart';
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

/// Keep the shell route mounted while the customer chooses a vertical.
Future<void> showMarketplaceCategories(
  BuildContext context,
  WidgetRef ref,
) async {
  final colors = ref.read(themeProvider).colors;
  final tier = azTierOf(context, ref);
  FocusScope.of(context).unfocus();
  final pick = await showModalBottomSheet<(PortholeVertical, Rect)>(
    context: context,
    backgroundColor: colors.surface,
    useSafeArea: true,
    isScrollControlled: true,
    sheetAnimationStyle: tier == AzTier.still
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: Duration(milliseconds: tier == AzTier.full ? 260 : 150),
            reverseDuration: const Duration(milliseconds: 140),
          ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheet) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('marketplace-category-menu'),
        padding: const EdgeInsets.only(top: 12, bottom: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Explore Marketplace',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  CloseButton(color: colors.textPrimary),
                ],
              ),
            ),
            const SizedBox(height: 8),
            PortholeRow(
              illustrated: true,
              ink: colors.textPrimary,
              mutedInk: colors.textSecondary,
              accent: colors.accent,
              isDark: colors.isDark,
              tierOverride: tier,
              onOpen: (vertical, rect) {
                if (ModalRoute.isCurrentOf(sheet) == true) {
                  Navigator.pop(sheet, (vertical, rect));
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  openPortholeVertical(
    context,
    vertical: pick.$1,
    origin: pick.$2,
    tier: tier,
    isDark: colors.isDark,
  );
}
