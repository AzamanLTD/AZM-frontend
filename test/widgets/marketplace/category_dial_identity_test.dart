import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/liquid/category_speed_dial.dart';

const _eatAccent = Color(0xFFF59E0B);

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

Widget _wrap(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: ThemeProvider.getThemeData(AzamanTheme.dark),
    home: Scaffold(body: Center(child: child)),
  ),
);

Future<void> _pumpDial(WidgetTester tester, {String? selectedWire}) async {
  await tester.pumpWidget(
    _wrap(
      CategorySpeedDial(
        key: const ValueKey('marketplace-category-dial'),
        categories: const [
          CategoryDialItem(wire: null, icon: Icons.apps_rounded, label: 'All'),
          CategoryDialItem(
            wire: 'FOOD_BEVERAGE',
            icon: Icons.restaurant_rounded,
            label: 'Eat',
            accent: _eatAccent,
          ),
          CategoryDialItem(
            wire: 'RETAIL',
            icon: Icons.shopping_bag_rounded,
            label: 'Shop',
            accent: Color(0xFF00D97E),
          ),
        ],
        selectedWire: selectedWire,
        colors: ThemeProvider.getColors(AzamanTheme.dark),
        onSelected: (_) {},
      ),
    ),
  );
  await tester.pump();
}

BoxDecoration _anchorDecoration(WidgetTester tester, String label) {
  final container = tester.widget<Container>(
    find.ancestor(of: find.text(label), matching: find.byType(Container)).first,
  );
  return container.decoration! as BoxDecoration;
}

Text _anchorText(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label));

void main() {
  testWidgets('CategorySpeedDial All selected stays neutral', (tester) async {
    await _pumpDial(tester, selectedWire: null);
    final deco = _anchorDecoration(tester, 'All');
    final colors = ThemeProvider.getColors(AzamanTheme.dark);
    expect(deco.color, colors.card);
    expect(_anchorText(tester, 'All').style!.color, colors.textPrimary);
  });

  testWidgets('MarketplaceHomeScreen category pills paint vertical accent when selected', (
    tester,
  ) async {
    final notifier = _RecordingSearchNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.dark),
          home: const MarketplaceHomeScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Eat')));
    await tester.pumpAndSettle();

    final pill = find.byKey(const ValueKey('marketplace-category-Eat'));
    final deco = tester
        .widget<AnimatedContainer>(
          find.descendant(
            of: pill,
            matching: find.byType(AnimatedContainer),
          ),
        )
        .decoration! as BoxDecoration;
    expect(deco.color, verticalAccentFor(MarketplaceVertical.eat, true).accent);

    final mixEntry = tester.getRect(
      find.byKey(const ValueKey('marketplace-mix-entry')),
    );
    final nearYou = tester.getRect(
      find.byKey(const ValueKey('marketplace-near-you')),
    );
    expect(nearYou.left, greaterThan(mixEntry.right));
  });
}
