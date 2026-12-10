import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';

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
  testWidgets('initialCategory normalises case and surrounding whitespace', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: '  Hospitality ');
    expect(notifier.searchedCategories, ['HOSPITALITY']);
  });

  testWidgets('legacy Real_Estate wire folds into HOSPITALITY Stay', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: 'Real_Estate');
    expect(notifier.searchedCategories, ['HOSPITALITY']);
  });

  testWidgets('an unknown value never maps to a nearby category', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: 'GROCERY');
    expect(notifier.searchedCategories, [null]);
  });
}
