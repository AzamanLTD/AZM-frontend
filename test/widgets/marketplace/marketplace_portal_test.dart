import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';

/// Marketplace ONE-SCREEN guards:
///   1. The bare marketplace tab is the ONE result screen — visible
///      category pills (All / Eat / Shop / Ride / Stay) sit at the top
///      of the lower area, with Mix and Near You in the utility row below.
///   2. Tapping a category pill immediately changes the result surface;
///      tapping All clears back to all results.
///   3. The star/featured surface is GONE — no "Featured picks near you",
///      no Featured wording, no star shortcut.
///   4. A launcher `initialCategory` still seeds the category filter
///      (TASK-010b entry contract, unchanged).

class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier() : super(BusinessService());

  final List<String?> searchedCategories = [];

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

Future<_RecordingSearchNotifier> _pumpHome(
  WidgetTester tester, {
  String? initialCategory,
}) async {
  final notifier = _RecordingSearchNotifier();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        home: MarketplaceHomeScreen(initialCategory: initialCategory),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return notifier;
}

void main() {
  testWidgets('the bare tab opens with visible category pills', (
    tester,
  ) async {
    await _pumpHome(tester);

    expect(
      find.byKey(const ValueKey('marketplace-category-pills')),
      findsOneWidget,
    );
    for (final label in ['All', 'Eat', 'Shop', 'Ride', 'Stay']) {
      expect(
        find.byKey(ValueKey('marketplace-category-$label')),
        findsOneWidget,
      );
    }
    expect(find.byKey(const ValueKey('marketplace-near-you')), findsOneWidget);
    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsOneWidget);

    // Portal machinery is gone.
    expect(find.text('Discover'), findsNothing);
    expect(find.text('Choose your world'), findsNothing);
    expect(find.byKey(const ValueKey('marketplace_explore_all')), findsNothing);
    expect(
      find.byKey(const ValueKey('marketplace_back_to_portal')),
      findsNothing,
    );
  });

  testWidgets('tapping Eat pill immediately changes the result '
      'surface; tapping All clears back', (tester) async {
    final notifier = await _pumpHome(tester);
    final baseline = notifier.searchedCategories.length;

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Eat')));
    await tester.pumpAndSettle();

    expect(notifier.searchedCategories.length, baseline + 1);
    expect(notifier.searchedCategories.last, 'FOOD_BEVERAGE');

    await tester.tap(find.byKey(const ValueKey('marketplace-category-All')));
    await tester.pumpAndSettle();
    expect(notifier.searchedCategories.last, isNull);
  });

  testWidgets('the star/featured surface is gone entirely (§12)', (
    tester,
  ) async {
    await _pumpHome(tester);
    expect(find.text('Featured picks near you'), findsNothing);
    expect(find.textContaining('Featured'), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });

  testWidgets('initialCategory still seeds the category filter', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: 'retail');
    expect(notifier.searchedCategories.first, 'RETAIL');
    expect(
      tester
          .widget<Semantics>(
            find.bySemanticsLabel(RegExp('Category: Shop')).first,
          )
          .properties
          .selected,
      isTrue,
    );
  });

  testWidgets('results render on the one screen — no second marketplace '
      'screen before them', (tester) async {
    final notifier = _RecordingSearchNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: MarketplaceHomeScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(ListView), findsWidgets);
  });
}
