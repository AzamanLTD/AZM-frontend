import 'package:flutter/material.dart';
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
}) async {
  final gateway = _FakeGateway()
    ..behavior = (cat, tax, cursor) async =>
        (offers: [_offer(cat ?? 'all')], nextCursor: null);
  final search = _RecordingSearchNotifier();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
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
        home: const MarketplaceHomeScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return (gateway, search);
}

AnimationController _dieController(WidgetTester tester) {
  final ctx = tester.element(find.byKey(const ValueKey('mix_die')));
  AnimationController? controller;
  ctx.visitAncestorElements((el) {
    final w = el.widget;
    if (w is AnimatedBuilder) {
      controller = w.animation as AnimationController;
      return false;
    }
    return true;
  });
  return controller!;
}

void main() {
  testWidgets('the Mix button toggles the mode IN PLACE — no route is pushed', (
    tester,
  ) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    expect(find.byType(MarketplaceMixScreen), findsNothing);
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsOneWidget);
    expect(find.byKey(const ValueKey('mix_feed')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    expect(find.byType(MarketplaceMixScreen), findsNothing);
  });

  testWidgets('entering Mix defaults to ALL: a null category', (tester) async {
    final (gateway, search) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    expect(gateway.calls, hasLength(1));
    expect(gateway.calls.single.$1, isNull);
    expect(gateway.calls.single.$2, isEmpty);
    expect(search.searchedCategories, hasLength(1));
  });

  testWidgets('inside Mix the Stay pill sends canonical HOSPITALITY', (
    tester,
  ) async {
    final (gateway, _) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Stay')));
    await tester.pumpAndSettle();

    expect(gateway.calls, hasLength(2));
    expect(gateway.calls.last.$1, 'HOSPITALITY');
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_ROOMS')),
      findsOneWidget,
    );
  });

  testWidgets('taxonomy bubbles appear only for a selected category', (
    tester,
  ) async {
    final (gateway, _) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Eat')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, 'FOOD_BEVERAGE');
    expect(gateway.calls.last.$2, ['MEALS']);
  });

  testWidgets('exiting Mix restores the pre-Mix category selection', (
    tester,
  ) async {
    final (gateway, _) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Shop')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('marketplace-category-Stay')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    final countAfterExit = gateway.calls.length;
    await tester.pump(const Duration(milliseconds: 100));
    expect(gateway.calls.length, countAfterExit);
  });

  testWidgets('the die plays ONE short grow+twist on activation', (
    tester,
  ) async {
    await _pumpHome(tester);

    expect(_dieController(tester).isAnimating, isFalse);
    expect(_dieController(tester).value, 1.0);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 60));

    expect(_dieController(tester).isAnimating, isTrue);

    await tester.pumpAndSettle();
    expect(_dieController(tester).isAnimating, isFalse);
    expect(_dieController(tester).value, 1.0);
  });

  testWidgets('reduced motion: the die lands settled with NO animation', (
    tester,
  ) async {
    await _pumpHome(tester, disableAnimations: true);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 60));

    expect(_dieController(tester).isAnimating, isFalse);
    expect(_dieController(tester).value, 1.0);
    await tester.pumpAndSettle();
  });

  testWidgets('Stories stay in their normal position while Mix is active', (
    tester,
  ) async {
    await _pumpHome(tester);
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsOneWidget);
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);
  });
}
