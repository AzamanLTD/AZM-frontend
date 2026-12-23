import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';

class _QuietSearch extends BusinessSearchNotifier {
  _QuietSearch() : super(BusinessService());

  final List<String?> categories = [];
  _QuietSearch? child;
  @override
  BusinessSearchNotifier newSession() => child = _QuietSearch();

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    categories.add(category);
  }
}

Future<_QuietSearch> _pump(WidgetTester tester, {String? category}) async {
  SharedPreferences.setMockInitialValues({});
  final search = _QuietSearch();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessSearchProvider.overrideWith((ref) => search)],
      child: MaterialApp(
        home: MarketplaceHomeScreen(initialCategory: category),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return search;
}

void main() {
  testWidgets('the bare marketplace shows the five portholes', (tester) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('marketplace-portholes')), findsOneWidget);
    for (final label in ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']) {
      expect(find.text(label), findsWidgets);
    }
    // Real Estate is not a porthole.
    expect(find.text('Real Estate'), findsNothing);
  });

  testWidgets('an entrance opened on a vertical has no porthole row', (
    tester,
  ) async {
    final search = await _pump(tester, category: 'FOOD_BEVERAGE');
    expect(find.byKey(const ValueKey('marketplace-portholes')), findsNothing);
    expect(search.categories, ['FOOD_BEVERAGE']);
  });

  testWidgets('tapping Eat dives into the marketplace opened on Eat', (
    tester,
  ) async {
    final search = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('porthole-hit-eat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(search.categories, [null]);
    expect(search.child!.categories, ['FOOD_BEVERAGE']);
    expect(find.byTooltip('Back to the marketplace'), findsNothing);
    expect(find.bySemanticsLabel('Back to the marketplace'), findsWidgets);
    // Leave the way we came in.
    await tester.tap(find.bySemanticsLabel('Back to the marketplace').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('marketplace-portholes')), findsOneWidget);
  });
}
