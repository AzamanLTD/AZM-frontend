// Home and the Marketplace redraw only what follows the finger.
//
// Each case scrolls a page a few pixels a frame and counts, per frame, how
// many widgets were rebuilt and how many render objects were painted again.
// The numbers are printed, so a change here can be compared with the last
// one, and capped, so a page that starts rebuilding itself on every scroll
// step fails.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/home_summary_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/home_summary_service.dart';

class _NullApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Search extends BusinessSearchNotifier {
  _Search(String category) : super(BusinessService()) {
    state = state.copyWith(
      results: [
        for (var i = 0; i < 24; i++)
          BusinessProfile(
            id: 'biz-$i',
            bizId: 'BIZ-$i',
            businessName: 'Business $i',
            category: category,
            isVerified: true,
            isSuspended: false,
            kybStatus: 'VERIFIED',
            totalEscrows: 4,
            completedEscrows: 4,
            userId: 1,
            totalVolume: 0,
            averageRating: 0,
            username: 'biz-$i',
            createdAt: DateTime(2026, 10, 25).subtract(Duration(days: i)),
          ),
      ],
    );
  }

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

class _Ads extends AdFeedNotifier {
  _Ads() : super(_NullApiClient());
  @override
  Future<void> load() async {}
}

class _Following extends FollowingListNotifier {
  _Following() : super(_NullApiClient());
  @override
  Future<void> load() async {
    state = AsyncValue.data([
      for (var i = 0; i < 6; i++)
        {
          'id': 'b$i',
          'businessName': 'Store $i',
          'logoUrl': null,
          'isVerified': true,
          'lastStoryAt': '2026-10-20T10:00:00Z',
          'lastViewedAt': null,
        },
    ]);
  }
}

class _History extends TransactionHistoryNotifier {
  @override
  Future<void> loadMore() async {}
  @override
  Future<void> refresh() async {}
}

class _Summary extends HomeSummaryNotifier {
  _Summary(super.ref, super.service);
  @override
  Future<void> refresh() async => state = state.copyWith(loading: false);
}

/// What a scripted scroll cost, per frame.
class _Cost {
  _Cost(this.rebuilds, this.paints, this.screenBuilds);
  final double rebuilds;
  final double paints;

  /// Times the page's own widget was rebuilt, over the whole scroll.
  final int screenBuilds;
}

Future<_Cost> _measure(
  WidgetTester tester,
  String label,
  Type screen,
  int frames,
  Future<void> Function(int frame) step,
) async {
  var rebuilds = 0;
  var paints = 0;
  var screenBuilds = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    rebuilds++;
    if (element.widget.runtimeType == screen) screenBuilds++;
  };
  debugOnProfilePaint = (_) => paints++;
  try {
    for (var i = 0; i < frames; i++) {
      await step(i);
      await tester.pump(const Duration(milliseconds: 16));
    }
  } finally {
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
  }
  final cost = _Cost(rebuilds / frames, paints / frames, screenBuilds);
  // ignore: avoid_print
  print(
    'REDRAW $label: ${cost.rebuilds.toStringAsFixed(1)} rebuilds, '
    '${cost.paints.toStringAsFixed(1)} paints a frame; '
    'page rebuilt $screenBuilds times in $frames frames',
  );
  return cost;
}

/// The page itself is never rebuilt by a scroll, and the parts that follow it
/// stay few. The ceilings leave room for a widget or two more, not for a page.
void _expectWithin(
  _Cost cost, {
  required double rebuilds,
  required double paints,
}) {
  expect(cost.screenBuilds, 0, reason: 'a scroll step rebuilt the whole page');
  expect(cost.rebuilds, lessThan(rebuilds));
  expect(cost.paints, lessThan(paints));
}

Future<ScrollPosition> _pumpMarket(
  WidgetTester tester, {
  String? category,
}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessSearchProvider.overrideWith(
          (ref) => _Search(category ?? 'RETAIL'),
        ),
        followingListProvider.overrideWith((ref) => _Following()..load()),
        adFeedProvider.overrideWith((ref) => _Ads()),
      ],
      child: MaterialApp(
        home: Scaffold(body: MarketplaceHomeScreen(initialCategory: category)),
      ),
    ),
  );
  for (var i = 0; i < 26; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final list = find.byKey(const ValueKey('marketplace_results_list'));
  return tester.widget<ListView>(list).controller!.position;
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _pumpHome(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => AuthProvider()),
        transactionHistoryProvider.overrideWith((ref) => _History()),
        unreadCountProvider.overrideWith((ref) => 0),
        balanceDataProvider.overrideWith(
          (ref) => const BalanceData(availableBalance: 100),
        ),
        oracleRateProvider.overrideWith((ref) => 1.0),
        homeSummaryProvider.overrideWith(
          (ref) => _Summary(ref, HomeSummaryService()),
        ),
      ],
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: const Scaffold(body: AzamanHomePage()),
      ),
    ),
  );
  // Past the entrance, the greeting's typing and the Recent arrow's two dips.
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Marketplace: the story row folding away', (tester) async {
    final pos = await _pumpMarket(tester);
    final cost = await _measure(
      tester,
      'marketplace, story row folding',
      MarketplaceHomeScreen,
      12,
      (i) async => pos.jumpTo((i + 1) * 7),
    );
    _expectWithin(cost, rebuilds: 120, paints: 220);
    await _leave(tester);
  });

  testWidgets('Marketplace: listings past the story row', (tester) async {
    final pos = await _pumpMarket(tester);
    pos.jumpTo(300);
    await tester.pump(const Duration(milliseconds: 100));
    final cost = await _measure(
      tester,
      'marketplace, listings',
      MarketplaceHomeScreen,
      12,
      (i) async => pos.jumpTo(300 + (i + 1) * 7),
    );
    _expectWithin(cost, rebuilds: 30, paints: 40);
    await _leave(tester);
  });

  testWidgets('Marketplace: a category hero folding away', (tester) async {
    final pos = await _pumpMarket(tester, category: 'FOOD_BEVERAGE');
    final cost = await _measure(
      tester,
      'category, hero folding',
      MarketplaceHomeScreen,
      12,
      (i) async => pos.jumpTo((i + 1) * 9),
    );
    _expectWithin(cost, rebuilds: 40, paints: 130);
    await _leave(tester);
  });

  testWidgets('Home: an ordinary scroll', (tester) async {
    await _pumpHome(tester);
    final pos = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    final stepPx = pos.maxScrollExtent / 10;
    final cost = await _measure(
      tester,
      'home, ordinary scroll',
      AzamanHomePage,
      8,
      (i) async => pos.jumpTo((i + 1) * stepPx),
    );
    _expectWithin(cost, rebuilds: 25, paints: 70);
    await _leave(tester);
  });

  testWidgets('Home: the hand-off to Recent', (tester) async {
    await _pumpHome(tester);
    final scroll = find.byType(SingleChildScrollView).first;
    final pos = tester
        .state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        )
        .position;
    pos.jumpTo(pos.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 100));
    final finger = await tester.startGesture(tester.getCenter(scroll));
    await finger.moveBy(const Offset(0, -24));
    await tester.pump(const Duration(milliseconds: 16));
    final cost = await _measure(
      tester,
      'home, hand-off to Recent',
      AzamanHomePage,
      8,
      (i) async => finger.moveBy(const Offset(0, -12)),
    );
    _expectWithin(cost, rebuilds: 60, paints: 140);
    await finger.up();
    await _leave(tester);
  });
}
