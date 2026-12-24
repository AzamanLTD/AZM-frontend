// =============================================================================
// Opening a vertical from its porthole.
//
// Eat, Shop, Stay and Ride dive into the EXISTING marketplace home, opened on
// that vertical (the entrance contract the vertical launcher already uses).
// Fuel has no category on the server yet and dives into its own honest page.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/providers/theme_provider.dart';

import 'porthole_row.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';

import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_dive_route.dart';
import 'package:azaman/marketplace/portholes/porthole_glass.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';

/// Keep one selection in memory and forget it on sign-out or account change.
final lastMarketplaceVertical = StateProvider<PortholeVertical?>((ref) {
  ref.watch(authProvider.select((a) => a.isAuthenticated ? a.user?.id : null));
  return null;
});

class ResumeMarketplaceVertical extends ConsumerWidget {
  const ResumeMarketplaceVertical({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastMarketplaceVertical);
    if (last == null) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    return ListTile(
      title: Text(
        'Return to ${last.label}',
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      trailing: IconButton(
        icon: const Icon(HugeIconsStroke.cancel01),
        tooltip: 'Forget last category',
        color: colors.textSecondary,
        onPressed: () =>
            ref.read(lastMarketplaceVertical.notifier).state = null,
      ),
      onTap: () {
        final box = context.findRenderObject() as RenderBox;
        openPortholeVertical(
          context,
          vertical: last,
          tier: azTierOf(context, ref),
          isDark: colors.isDark,
          origin: Rect.fromCenter(
            center: box.localToGlobal(box.size.center(Offset.zero)),
            width: 48,
            height: 48,
          ),
        );
      },
    );
  }
}

Future<void> openPortholeVertical(
  BuildContext context, {
  required PortholeVertical vertical,
  required Rect origin,
  required AzTier tier,
  required bool isDark,
}) {
  // Normally already loaded by the row; this only covers a cold start.
  if (tier == AzTier.full) PortholeShaders.warmUp();
  // Read before constructing the override. A cold hub has never searched,
  // so resolving the same provider inside its factory creates a cycle.
  final search = vertical.wire == null
      ? null
      : ProviderScope.containerOf(
          context,
          listen: false,
        ).read(businessSearchProvider.notifier);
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
                  (ref) => search!.newSession(),
                ),
              ],
              child: MarketplaceHomeScreen(
                categoriesInNavigation: true,
                initialCategory: vertical.wire,
              ),
            ),
    ),
  );
}

/// Close the category and store pages that are open, so the next category
/// replaces them instead of piling up on top.
void _leaveCurrentVertical(NavigatorState navigator) {
  for (final route in topRouteObserver.marketRoutes) {
    if (!identical(route.navigator, navigator)) continue;
    if (route.settings is Page) {
      // The router owns its pages; removing one behind its back would leave
      // the address and the screen out of step.
      final router = GoRouter.maybeOf(navigator.context);
      if (router == null || !router.canPop()) return;
      router.pop();
    } else {
      navigator.removeRoute(route);
    }
  }
}

/// Keep the shell route mounted while the customer chooses a vertical.
///
/// Works from the Marketplace tab and from inside a category or store. From
/// inside, the pick replaces what is open and back returns to the Marketplace.
Future<void> showMarketplaceCategories(
  BuildContext context,
  WidgetRef ref,
) async {
  final colors = ref.read(themeProvider).colors;
  final tier = azTierOf(context, ref);
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final current = topRouteObserver.marketRoutes.firstOrNull;
  FocusManager.instance.primaryFocus?.unfocus();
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
  if (pick == null || !navigator.mounted) return;
  // Already on that category's front page: closing the sheet is enough.
  if (current is PortholeDiveRoute &&
      current.isCurrent &&
      current.vertical == pick.$1) {
    return;
  }
  container.read(lastMarketplaceVertical.notifier).state = pick.$1;
  if (current != null) {
    _leaveCurrentVertical(navigator);
    appShellBus.requestTab(AppShellBus.marketplaceTab);
  }
  openPortholeVertical(
    navigator.context,
    vertical: pick.$1,
    origin: pick.$2,
    tier: tier,
    isDark: colors.isDark,
  );
}
