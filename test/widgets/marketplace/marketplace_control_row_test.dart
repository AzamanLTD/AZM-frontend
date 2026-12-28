// =============================================================================
// The Marketplace control row (replaces the old category dial row).
//
// Laws pinned here (the intents of the former category dial identity test,
// moved to the controls that took its place):
//   - a selected control keeps its own state colour; an unselected one stays
//     the neutral card pill
//   - TYPOGRAPHY INVARIANCE: selecting changes only colour and border, never
//     font, weight, spacing, family or size
//   - Near you sits at the FAR END of the row, past the left cluster, separated
//     by free row width (spaceBetween), not hugging it
//   - each control is announced exactly once and is a 48 dp target
//   - Places | Items exists on a vertical's entrance only
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/marketplace_control_row.dart';

class _QuietSearchNotifier extends BusinessSearchNotifier {
  _QuietSearchNotifier() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

AzamanColors get _colors => ThemeProvider.getColors(AzamanTheme.dark);

Widget _row({
  PortholeVertical? vertical,
  bool itemsOn = false,
  bool mixOn = false,
  bool nearYouOn = false,
  AzTier tier = AzTier.still,
  VoidCallback? onItems,
  VoidCallback? onPlaces,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: MarketplaceControlRow(
        colors: _colors,
        tier: tier,
        vertical: vertical,
        itemsOn: itemsOn,
        mixOn: mixOn,
        nearYouOn: nearYouOn,
        onPlaces: onPlaces ?? () {},
        onItems: onItems ?? () {},
        onMix: () {},
        onNearYou: () {},
      ),
    ),
  ),
);

BoxDecoration _pillDecoration(WidgetTester tester, String key) {
  final box = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(AnimatedContainer),
  );
  return (tester.widget<AnimatedContainer>(box).decoration! as BoxDecoration);
}

TextStyle _pillText(WidgetTester tester, String key, String label) {
  final t = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.text(label),
  );
  return tester.widget<Text>(t).style!;
}

void main() {
  testWidgets('a selected pill keeps its own state colour; an unselected one '
      'is the neutral card pill', (tester) async {
    await tester.pumpWidget(_row(mixOn: true));
    final on = _pillDecoration(tester, 'marketplace-mix-entry');
    final off = _pillDecoration(tester, 'marketplace-near-you');
    expect(off.color, _colors.card, reason: 'unselected is the neutral base');
    expect(
      (on.border! as Border).top.color,
      _colors.accent,
      reason: 'the selected pill takes the accent, not the neutral card',
    );
    expect(
      _pillText(tester, 'marketplace-mix-entry', 'Mix').color,
      _colors.accent,
    );
  });

  testWidgets('TYPOGRAPHY INVARIANCE: selection changes only colour, never '
      'font, weight, spacing, family or size', (tester) async {
    await tester.pumpWidget(_row(mixOn: false));
    final off = _pillText(tester, 'marketplace-mix-entry', 'Mix');
    await tester.pumpWidget(_row(mixOn: true));
    final on = _pillText(tester, 'marketplace-mix-entry', 'Mix');
    expect(on.fontSize, off.fontSize);
    expect(on.fontWeight, off.fontWeight);
    expect(on.letterSpacing, off.letterSpacing);
    expect(on.fontFamily, off.fontFamily);
    expect(on.height, off.height);
    expect(on.decoration, off.decoration);
  });

  testWidgets('Near you sits at the FAR END of the row, past the left '
      'cluster, not hugging it', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_row());
    final mix = tester.getRect(
      find.byKey(const ValueKey('marketplace-mix-entry')),
    );
    final near = tester.getRect(
      find.byKey(const ValueKey('marketplace-near-you')),
    );
    expect(mix.left, lessThan(30), reason: 'Mix opens the left cluster');
    expect(near.left, greaterThan(mix.right + 8));
    expect(near.right, greaterThan(390 - 40));
  });

  testWidgets('on an entrance Places | Items leads the left cluster, then '
      'Mix', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_row(vertical: PortholeVertical.eat));
    final places = tester.getRect(
      find.byKey(const ValueKey('marketplace-places-items')),
    );
    final mix = tester.getRect(
      find.byKey(const ValueKey('marketplace-mix-entry')),
    );
    expect(places.left, lessThan(30));
    expect(mix.left, greaterThanOrEqualTo(places.right));
  });

  testWidgets('every control is a 48 dp target', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_row(vertical: PortholeVertical.stay));
    for (final k in [
      'marketplace-places',
      'marketplace-items',
      'marketplace-mix-entry',
      'marketplace-near-you',
    ]) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(r.height, greaterThanOrEqualTo(48), reason: k);
      expect(r.width, greaterThanOrEqualTo(48), reason: k);
    }
  });

  testWidgets('each control is announced exactly once', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_row(vertical: PortholeVertical.eat, mixOn: true));
    expect(find.bySemanticsLabel(RegExp('^Mix:')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Near you:')), findsOneWidget);
    expect(find.text('Restaurants'), findsOneWidget);
    expect(find.text('Dishes'), findsOneWidget);
    expect(find.bySemanticsLabel('Places: Restaurants'), findsOneWidget);
    expect(find.bySemanticsLabel('Items: Dishes'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Places | Items names its vertical and only exists on an '
      'entrance', (tester) async {
    await tester.pumpWidget(_row());
    expect(
      find.byKey(const ValueKey('marketplace-places-items')),
      findsNothing,
    );
    await tester.pumpWidget(_row(vertical: PortholeVertical.shop));
    expect(
      find.byKey(const ValueKey('marketplace-places-items')),
      findsOneWidget,
    );
    expect(placesItemsWords(PortholeVertical.eat).items, 'Dishes');
    expect(placesItemsWords(PortholeVertical.shop).items, 'Products');
    expect(placesItemsWords(PortholeVertical.stay).items, 'Events');
    expect(placesItemsWords(PortholeVertical.ride).items, 'Trips');
  });

  testWidgets('Still switches at once; Full and Lite ease', (tester) async {
    await tester.pumpWidget(_row(mixOn: false, tier: AzTier.still));
    var box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('marketplace-mix-entry')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(box.duration, Duration.zero);
    await tester.pumpWidget(_row(mixOn: false, tier: AzTier.full));
    box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('marketplace-mix-entry')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(box.duration, greaterThan(Duration.zero));
  });

  testWidgets('on the real screen the row replaces the dial: no dial, '
      'Mix and Near you present', (tester) async {
    final notifier = _QuietSearchNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: MarketplaceHomeScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byKey(const ValueKey('marketplace-category-dial')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('marketplace-control-row')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsOneWidget);
    expect(find.byKey(const ValueKey('marketplace-near-you')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marketplace-places-items')),
      findsNothing,
    );
  });
}
