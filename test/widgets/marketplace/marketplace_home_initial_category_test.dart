import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';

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
  testWidgets('initialCategory seeds the starting search category', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: 'retail');
    expect(notifier.searchedCategories, ['RETAIL']);
  });

  testWidgets('initialCategory accepts FOOD_BEVERAGE', (tester) async {
    final notifier = await _pumpHome(tester, initialCategory: 'FOOD_BEVERAGE');
    expect(notifier.searchedCategories, ['FOOD_BEVERAGE']);
  });

  testWidgets('initialCategory accepts LOGISTICS', (tester) async {
    final notifier = await _pumpHome(tester, initialCategory: 'LOGISTICS');
    expect(notifier.searchedCategories, ['LOGISTICS']);
  });

  testWidgets('initialCategory accepts HOSPITALITY', (tester) async {
    final notifier = await _pumpHome(tester, initialCategory: 'HOSPITALITY');
    expect(notifier.searchedCategories, ['HOSPITALITY']);
  });

  testWidgets('legacy REAL_ESTATE folds into HOSPITALITY', (tester) async {
    final notifier = await _pumpHome(tester, initialCategory: 'REAL_ESTATE');
    expect(notifier.searchedCategories, ['HOSPITALITY']);
  });

  testWidgets('null initialCategory opens unfiltered', (tester) async {
    final notifier = await _pumpHome(tester);
    expect(notifier.searchedCategories, [null]);
  });
}
