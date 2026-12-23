// =============================================================================
// MARKETPLACE MIX — IN-PLACE MODE widget tests (Marketplace Home).
//
// Pins the in-place cross-store mode contract inside MarketplaceHomeScreen:
//   • the Mix button TOGGLES the mode in place — NO route is pushed
//   • entering Mix defaults to ALL: the gateway receives a NULL category
//     (the param is omitted — no invented server value, no silent Eat)
//   • on a vertical's entrance the Items side of Places | Items is the
//     category-limited feed; a Stay entrance (REAL_ESTATE wire) translates
//     through the ONE boundary to discovery HOSPITALITY
//   • taxonomy BUBBLES render only for a selected category (no rail in Mix)
//   • exiting restores the pre-Mix selection — the marketplace list
//     underneath never changed
//   • the Mix pill eases to its selected state once and settles; reduced
//     motion lands at once
// =============================================================================

import 'package:flutter/material.dart';
import '../../support/money_access_test_support.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/experience/gateways/marketplace_mix_gateway.dart';
import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_mix_screen.dart';
import 'package:azaman/widgets/marketplace/marketplace_status_rail.dart';
import 'package:azaman/services/business_service.dart';

class _FakeGateway implements MarketplaceMixGateway {
  Future<MixDiscoveryPage> Function(
    String? category,
    List<String> taxonomies,
    String? cursor,
  )?
  behavior;

  /// (category, taxonomies, cursor) — category NULL is the All mode.
  final calls = <(String?, List<String>, String?)>[];

  @override
  Set<MixCapability> get supportedCapabilities => const {
    MixCapability.itemStoreInteractions,
  };

  @override
  Future<MixDiscoveryPage> fetchItems({
    String? category,
    String? q,
    List<String> taxonomies = const [],
    String? city,
    String? region,
    int? limit,
    String? cursor,
  }) async {
    calls.add((category, List.of(taxonomies), cursor));
    await Future<void>.delayed(Duration.zero);
    if (behavior == null) return (offers: <MixOffer>[], nextCursor: null);
    return await behavior!(category, taxonomies, cursor);
  }
}

/// Same recording seam the home's existing harness uses (no network).
class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier() : super(BusinessService());

  final searchedCategories = <String?>[];

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    searchedCategories.add(category);
  }
}

MixOffer _offer(String productId) => MixOffer(
  productId: productId,
  businessId: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Adjoa\'s Kitchen',
  businessCategory: 'FOOD_BEVERAGE',
  name: 'Jollof Rice $productId',
  price: const MixOfferPrice.fixedGhs('12.50'),
);

Future<(_FakeGateway, _RecordingSearchNotifier)> _pumpHome(
  WidgetTester tester, {
  bool disableAnimations = false,
  bool shell = false,
  String? initialCategory,
}) async {
  final gateway = _FakeGateway()
    ..behavior = (cat, tax, cursor) async =>
        (offers: [_offer(cat ?? 'all')], nextCursor: null);
  final search = _RecordingSearchNotifier();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        unlockedMoneyAccess(),
        businessSearchProvider.overrideWith((ref) => search),
        marketplaceMixGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: MarketplaceHomeScreen(
          initialCategory: initialCategory,
          categoriesInNavigation: shell,
        ),
      ),
    ),
  );
  // initState's post-frame seeding search + one-shot timers elapse here.
  await tester.pump(const Duration(milliseconds: 600));
  return (gateway, search);
}

void main() {
  testWidgets(
    'shell opens personal activity without a mixed feed or a catalogue fetch',
    (tester) async {
      final (gateway, search) = await _pumpHome(tester, shell: true);
      expect(
        find.byKey(const ValueKey('personal-marketplace')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('market-presence')), findsOneWidget);
      expect(find.text('Scan a store code'), findsNothing);
      expect(find.byKey(const Key('market-store-scan')), findsNothing);
      expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsNothing);
      expect(
        find.byKey(const ValueKey('marketplace_results_list')),
        findsNothing,
      );
      expect(find.byType(MarketplaceExpandedStories), findsOneWidget);
      expect(search.searchedCategories, isEmpty);
      expect(gateway.calls, isEmpty);
      final input = find.byType(EditableText).first;
      await tester.enterText(input, 'Kofi');
      await tester.pump(const Duration(milliseconds: 450));
      expect(search.searchedCategories, [null]);
      expect(find.byKey(const ValueKey('personal-marketplace')), findsNothing);
      await tester.enterText(input, '');
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.byKey(const ValueKey('personal-marketplace')),
        findsOneWidget,
      );
      expect(search.searchedCategories, [null]);
    },
  );

  testWidgets('the Mix button toggles the mode IN PLACE — no route is pushed', (
    tester,
  ) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // The mode is active INSIDE the home — the old pushed screen never
    // appears, and the shell's navigator never gained a route.
    expect(find.byType(MarketplaceMixScreen), findsNothing);
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('mix_feed')),
      findsOneWidget,
      reason: 'the shared state-honest feed surface renders',
    );

    // Toggling OFF restores the normal marketplace view in place too.
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    expect(find.byType(MarketplaceMixScreen), findsNothing);
  });

  testWidgets('entering Mix defaults to ALL: a null category, no invented '
      'server value, and never a silent Eat', (tester) async {
    final (gateway, search) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // One feed request since entering: category NULL (the gateway omits
    // the param entirely — the server's own default page).
    expect(gateway.calls, hasLength(1));
    expect(gateway.calls.single.$1, isNull);
    expect(gateway.calls.single.$2, isEmpty);

    // Entering Mix must NOT disturb the marketplace search provider.
    expect(search.searchedCategories, hasLength(1));
  });

  testWidgets('on a Stay entrance Items is the category feed: REAL_ESTATE '
      'translates through the boundary to HOSPITALITY', (tester) async {
    final (gateway, _) = await _pumpHome(
      tester,
      initialCategory: 'REAL_ESTATE',
    );

    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();

    // The discovery wire is HOSPITALITY — REAL_ESTATE would be a 422 at the
    // canonical endpoint.
    expect(gateway.calls.last.$1, 'HOSPITALITY');

    // The taxonomy bubbles for Stay render (ROOMS is Hospitality-scoped).
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_ROOMS')),
      findsOneWidget,
    );
  });

  testWidgets('taxonomy bubbles appear only for a selected category — '
      'the Mix shuffle across every vertical has NO rail', (tester) async {
    final (gateway, _) = await _pumpHome(
      tester,
      initialCategory: 'FOOD_BEVERAGE',
    );

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // Mix (every vertical): no bubbles at all.
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')),
      findsNothing,
    );

    // Items on the Eat entrance: the five food chips (+ Services) appear.
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')),
      findsOneWidget,
    );

    // Toggling a bubble refetches with the canonical taxonomy filter.
    await tester.tap(find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, 'FOOD_BEVERAGE');
    expect(gateway.calls.last.$2, ['MEALS']);
  });

  testWidgets('exiting Mix restores the pre-Mix selection exactly', (
    tester,
  ) async {
    final (gateway, _) = await _pumpHome(tester, initialCategory: 'RETAIL');

    // Items on the Shop entrance, widen to the Mix shuffle, then leave.
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, 'RETAIL');
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, isNull);
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    // The entrance hero animates for ever, so the page never "settles".
    await tester.pump(const Duration(milliseconds: 500));

    // The normal Shop list is back.
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    // The mix feed state survives underneath (provider is app-scoped) but
    // no more discovery requests fired after exiting.
    final countAfterExit = gateway.calls.length;
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      gateway.calls.length,
      countAfterExit,
      reason: 'exiting Mix must not fire any request',
    );
  });

  Color pillBorder(WidgetTester tester) {
    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('marketplace-mix-entry')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    return ((box.decoration! as BoxDecoration).border! as Border).top.color;
  }

  testWidgets('the Mix pill eases to its selected state once, then '
      'settles — and never animates while idle', (tester) async {
    await _pumpHome(tester);
    final idle = pillBorder(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(pillBorder(tester), isNot(idle));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion: the Mix pill lands selected at once', (
    tester,
  ) async {
    await _pumpHome(tester, disableAnimations: true);
    final idle = pillBorder(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 1));
    expect(pillBorder(tester), isNot(idle));
    await tester.pumpAndSettle();
  });

  // ── 2026-10-20 discovery refinement ────────────────────────────────────────

  testWidgets('Stories stay in their normal position while Mix is active', (
    tester,
  ) async {
    await _pumpHome(tester);

    // Stories visible in normal (non-Mix) mode.
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // Mix mode is active IN PLACE (feed surface present)...
    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsOneWidget);
    // ...and the story rail is STILL there above the selectors/feed.
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);
  });

  testWidgets('Mix sits in the left cluster and Near you at the far end, '
      'with free row width between them', (tester) async {
    await _pumpHome(tester);

    final mix = tester.getRect(
      find.byKey(const ValueKey('marketplace-mix-entry')),
    );
    final near = tester.getRect(
      find.byKey(const ValueKey('marketplace-near-you')),
    );
    final row = tester.getRect(
      find.byKey(const ValueKey('marketplace-control-row')),
    );
    final viewport = tester.getRect(find.byType(MarketplaceHomeScreen));
    expect(row.center.dx, closeTo(viewport.center.dx, 0.1));
    expect(row.width, viewport.width.clamp(0, 720));
    expect(mix.left - row.left, 16);
    expect(row.right - near.right, 16);
    expect(near.left, greaterThan(mix.right + 8));
  });

  testWidgets(
    'the whole Mix button dips on press and springs back on release',
    (tester) async {
      await _pumpHome(tester);

      final entry = find.byKey(const ValueKey('marketplace-mix-entry'));
      AnimatedScale scaleOf() => tester.widget<AnimatedScale>(
        find.descendant(of: entry, matching: find.byType(AnimatedScale)),
      );

      expect(scaleOf().scale, 1.0);

      // Hold: the whole pill (icon + label) dips.
      final gesture = await tester.startGesture(tester.getCenter(entry));
      await tester.pumpAndSettle();
      expect(scaleOf().scale, lessThan(1.0));

      // Release: springs back; the completed tap still toggles the mode.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scaleOf().scale, 1.0);
    },
  );
}
