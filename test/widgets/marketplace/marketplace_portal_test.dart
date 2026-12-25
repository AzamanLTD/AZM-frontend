import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// A label that is not the porthole row's or an entrance hero's own copy of
/// the same word (the portholes carry the five vertical names too).
Finder _controlText(String label) => find.byElementPredicate((e) {
  final w = e.widget;
  if (w is! Text || w.data != label) return false;
  var inPortholes = false;
  e.visitAncestorElements((a) {
    if (a.widget is PortholeRow || a.widget is VerticalEntranceHero) {
      inPortholes = true;
      return false;
    }
    return true;
  });
  return !inPortholes;
}, description: 'the control label "$label"');

/// Marketplace ONE-SCREEN guards (experience pass §11 + §12):
///   1. The bare marketplace tab is the ONE result screen — the PORTHOLES are
///      the category system (a porthole opens its vertical; the bare screen
///      is all of them), and Mix and Near you are the only controls in the
///      row under them.
///   2. The portal machinery (world deck, "choose your world", resume card,
///      explore-all, back-to-portal bar) is GONE — no duplicated interaction
///      path exists.
///   3. Opening a vertical from its porthole IMMEDIATELY changes the result
///      surface; the bare screen shows all results.
///   4. The star/featured surface is GONE — no "Featured picks near you",
///      no Featured wording, no star shortcut.
///   5. A launcher `initialCategory` still seeds the category filter
///      (TASK-010b entry contract, unchanged).

class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier([List<String?>? requests])
    : searchedCategories = requests ?? [],
      super(BusinessService());

  final List<String?> searchedCategories;
  final ownRequests = <String?>[];
  @override
  BusinessSearchNotifier newSession() =>
      _RecordingSearchNotifier(searchedCategories);

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    searchedCategories.add(category);
    ownRequests.add(category);
    // Recorded, not fired — no network in this guard.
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
  // Post-frame seeding search + one-shot child timers.
  await tester.pump(const Duration(milliseconds: 600));
  return notifier;
}

void main() {
  testWidgets('shell discovery opens all five categories from the navigation', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final notifier = _RecordingSearchNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: const MarketplaceHomeScreen(categoriesInNavigation: true),
              bottomNavigationBar: TextButton(
                onPressed: () => showMarketplaceCategories(context, ref),
                child: const Text('Open categories'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(PortholeRow), findsNothing);
    await tester.tap(find.text('Open categories'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final row = find.byType(PortholeRow);
    expect(row, findsOneWidget);
    for (final label in ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']) {
      expect(
        find.descendant(of: row, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.descendant(of: row, matching: find.text('Ride')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Find trips'), findsOneWidget);
    expect(notifier.searchedCategories.last, 'LOGISTICS');
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Open categories'), findsOneWidget);
    expect(find.byType(PortholeRow), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [360.0, 390.0, 1280.0]) {
    testWidgets('discovery at $width keeps controls aligned with results', (
      tester,
    ) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      await _pumpHome(tester);
      final panel = tester.getRect(
        find.byKey(const ValueKey('marketplace-upper-panel')),
      );
      final feed = tester.getRect(
        find.byKey(const ValueKey('marketplace-lower-area')),
      );
      expect(panel.width, width > 720 ? 720 : width);
      expect(panel.center.dx, width / 2);
      expect(feed.left, panel.left);
      expect(feed.right, panel.right);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('the bare tab opens the ONE result screen', (tester) async {
    await _pumpHome(tester);

    // The portholes are the selector (§11): there is no category dial and
    // no "All" pill; the bare screen IS all of them.
    expect(find.byKey(const ValueKey('marketplace-portholes')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marketplace-category-dial')),
      findsNothing,
    );
    expect(_controlText('All'), findsNothing);
    // Mix and Near you are the only controls in the row (no Places | Items
    // on the bare screen, which has no single vertical).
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
    // No flat row of standalone category buttons.
    for (final label in ['Eat', 'Shop', 'Ride', 'Stay']) {
      expect(find.byKey(ValueKey('marketplace-category-$label')), findsNothing);
    }

    // The portal machinery is GONE — every old duplicated interaction path.
    expect(find.text('Discover'), findsNothing);
    expect(find.text('Choose your world'), findsNothing);
    expect(find.byKey(const ValueKey('marketplace_explore_all')), findsNothing);
    expect(
      find.byKey(const ValueKey('marketplace_back_to_portal')),
      findsNothing,
    );
    for (final wire in [
      'LOGISTICS',
      'FOOD_BEVERAGE',
      'HOSPITALITY',
      'RETAIL',
    ]) {
      expect(find.byKey(ValueKey('marketplace_world_$wire')), findsNothing);
    }

    // The old world-dial labels are gone (the verticals use the
    // four-word language: Eat / Shop / Ride / Stay, plus Fuel).
    expect(find.text('Restaurants'), findsNothing);
    expect(find.text('Hotels'), findsNothing);
    expect(find.text('Transit'), findsNothing);
    expect(find.text('Retail'), findsNothing);
  });

  testWidgets('opening Eat from its porthole immediately changes the result '
      'surface; the bare screen shows all results', (tester) async {
    final notifier = await _pumpHome(tester);
    // The bare screen searches every category.
    expect(notifier.searchedCategories.first, isNull);
    final baseline = notifier.searchedCategories.length;

    // The Eat porthole opens the Eat entrance through the existing
    // plumbing — no second portal screen.
    await tester.tap(
      find.descendant(of: find.byType(PortholeRow), matching: find.text('Eat')),
    );
    // The dive route and the porthole scenes animate for ever, so pump
    // until the entrance has arrived instead of settling.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if (find.byType(VerticalEntranceHero).evaluate().isNotEmpty) break;
    }

    expect(notifier.searchedCategories.length, greaterThan(baseline));
    expect(notifier.searchedCategories.last, 'FOOD_BEVERAGE');
    expect(notifier.ownRequests, everyElement(isNull));
    final field = find.byKey(const ValueKey('marketplace-top-search')).last;
    for (final query in ['rice', '']) {
      final count = notifier.searchedCategories.length;
      await tester.enterText(field, query);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(notifier.searchedCategories.length, greaterThan(count));
      expect(notifier.searchedCategories.last, 'FOOD_BEVERAGE');
      expect(notifier.ownRequests, hasLength(baseline));
    }
    // The opened screen announces its vertical and offers Places | Items.
    expect(find.byType(VerticalEntranceHero), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marketplace-places-items')),
      findsOneWidget,
    );
  });

  testWidgets('the star/featured surface is gone entirely (§12)', (
    tester,
  ) async {
    await _pumpHome(tester);
    expect(find.text('Featured picks near you'), findsNothing);
    expect(find.textContaining('Featured'), findsNothing);
    // No star shortcut on the composition.
    expect(find.byIcon(HugeIconsSolid.star), findsNothing);
  });

  testWidgets('initialCategory still seeds the category filter', (
    tester,
  ) async {
    final notifier = await _pumpHome(tester, initialCategory: 'retail');
    // TASK-010b entry contract: the seeding search fires with the
    // normalised wire — unchanged by the one-screen correction.
    expect(notifier.searchedCategories.first, 'RETAIL');
    // The entrance hero names Shop (RETAIL) as the active vertical.
    expect(find.byType(VerticalEntranceHero), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marketplace-places-items')),
      findsOneWidget,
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

    // The list/map area exists immediately on the bare tab.
    expect(find.byType(ListView), findsWidgets);
  });

  group('UX-CORRECTION §1 — the category set is the five portholes', () {
    testWidgets('the porthole row is the EXACT five-vertical set — Services '
        'and Wellness do not exist', (tester) async {
      await _pumpHome(tester);
      for (final label in ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']) {
        expect(
          find.descendant(
            of: find.byType(PortholeRow),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: 'category set is exactly Eat/Shop/Stay/Ride/Fuel',
        );
      }
      expect(find.text('Services'), findsNothing);
      expect(find.text('Wellness'), findsNothing);
    });

    testWidgets('no control pill overlaps another or the portholes above', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpHome(tester, initialCategory: 'FOOD_BEVERAGE');
      expect(find.byKey(const ValueKey('marketplace-near-you')), findsNothing);
      expect(find.bySemanticsLabel('Your stores'), findsNothing);
      final rects = [
        for (final k in [
          'marketplace-places',
          'marketplace-items',
          'marketplace-mix-entry',
          'marketplace-top-search-box',
        ])
          tester.getRect(find.byKey(ValueKey(k))),
      ];
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(
            rects[i].deflate(1).overlaps(rects[j].deflate(1)),
            isFalse,
            reason: 'controls $i and $j overlap',
          );
        }
      }
    });
  });

  group('UX-CORRECTION §2 — control labels always fully readable', () {
    testWidgets('every control label paints complete — no clipping, no '
        'fade, no truncation', (tester) async {
      await _pumpHome(tester);
      const style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
      for (final label in ['Mix', 'Near you']) {
        final painter = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        final rendered = tester.renderObject<RenderParagraph>(
          _controlText(label),
        );
        // The pill has no width constraint on its label: the paragraph is
        // exactly the full intrinsic text size. Any clip/fade workaround
        // would shrink it below the painter's full width.
        expect(
          rendered.size.width,
          greaterThanOrEqualTo(painter.width),
          reason: 'label "$label" is clipped',
        );
        expect(rendered.size.height, greaterThanOrEqualTo(painter.height));
      }
    });
  });
}
