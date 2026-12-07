import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_store_header.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/theme_provider.dart';

BusinessProduct _dish(String id, {int? prep, bool soldOut = false}) =>
    BusinessProduct.fromJson({
      'id': id,
      'businessProfileId': 'biz-1',
      'name': 'Dish $id',
      'slug': id,
      'priceGhs': '50.00',
      'isActive': true,
      'soldOut': soldOut,
      'preparationMins': prep,
    });

CatalogSection _section(
  String id,
  String name,
  List<BusinessProduct> products, {
  String? from,
  String? to,
  int order = 0,
}) => CatalogSection(
  id: id,
  businessProfileId: 'biz-1',
  name: name,
  displayOrder: order,
  availableFrom: from,
  availableTo: to,
  isActive: true,
  products: products,
);

BusinessLocation _location(String hours) => BusinessLocation.fromJson({
  'id': 'loc-1',
  'businessProfileId': 'biz-1',
  'label': 'Osu',
  'address': 'Osu',
  'latitude': 0,
  'longitude': 0,
  'isPrimary': true,
  'operatingHours': {
    for (final d in ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']) d: hours,
  },
});

MenuDocument _menu(DateTime now) => MenuDocument.build(
  sections: [
    _section(
      'b',
      'Breakfast',
      [_dish('1', prep: 10)],
      from: '07:00',
      to: '11:00',
      order: 1,
    ),
    _section(
      'l',
      'Lunch',
      [_dish('2', prep: 20), _dish('3', prep: 30, soldOut: true)],
      from: '11:00',
      to: '16:00',
      order: 2,
    ),
    _section('d', 'Drinks', [_dish('4')], order: 3),
  ],
  uncategorised: const [],
  dishesById: const {},
  now: now,
);

void main() {
  final lunchtime = DateTime(2026, 12, 7, 12, 40);

  group('EatServingState', () {
    test('names the section being served and when it ends', () {
      final state = EatServingState.of(
        menu: _menu(lunchtime),
        location: _location('07:00-22:00'),
        now: lunchtime,
      );
      expect(state.headline, 'Lunch');
      expect(state.detail, 'until 16:00 · food in about 20 min');
    });

    test('a closed restaurant says so, with today\'s hours', () {
      final late = DateTime(2026, 12, 7, 23, 30);
      final state = EatServingState.of(
        menu: _menu(late),
        location: _location('07:00-22:00'),
        now: late,
      );
      expect(state.headline, 'Closed');
      expect(state.detail, 'Today 07:00 – 22:00');
    });

    test('no prep times and no hours means no invented detail', () {
      final menu = MenuDocument.build(
        sections: [
          _section('d', 'Drinks', [_dish('4')]),
        ],
        uncategorised: const [],
        dishesById: const {},
        now: lunchtime,
      );
      final state = EatServingState.of(
        menu: menu,
        location: null,
        now: lunchtime,
      );
      expect(state.headline, 'Menu');
      expect(state.detail, isNull);
    });
  });

  group('MenuDocument', () {
    test('a sold-out dish stays on the menu, marked, and not orderable', () {
      final item = _menu(lunchtime).byId('3')!;
      expect(item.availableNow, isFalse);
      expect(item.unavailableReason('11:00 – 16:00'), 'Sold out today');
    });

    test('a dish outside its serving window says when it is served', () {
      final item = _menu(lunchtime).byId('1')!;
      expect(item.availableNow, isFalse);
      expect(item.unavailableReason('07:00 – 11:00'), 'Served 07:00 – 11:00');
    });

    test('counts sold-out dishes per section', () {
      final lunch = _menu(lunchtime).chapters.firstWhere((c) => c.id == 'l');
      expect(lunch.soldOutCount, 1);
      expect(lunch.servingNow, isTrue);
    });
  });

  group('EatStoreHeader', () {
    Future<void> pump(
      WidgetTester tester, {
      DineInTab? tab,
      ValueChanged<MenuChapter>? onJump,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EatStoreHeader(
              menu: _menu(lunchtime),
              location: _location('07:00-22:00'),
              colors: ThemeProvider.getColors(AzamanTheme.dark),
              now: lunchtime,
              activeTab: tab,
              onJumpToChapter: onJump,
            ),
          ),
        ),
      );
    }

    testWidgets('shows what is served now and every section to jump to', (
      tester,
    ) async {
      MenuChapter? jumped;
      await pump(tester, onJump: (c) => jumped = c);
      expect(find.text('Lunch'), findsWidgets);
      expect(find.text('until 16:00 · 1 sold out'), findsOneWidget);
      expect(find.text('from 07:00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('eat-chapter-b')));
      expect(jumped?.id, 'b');
      expect(find.byKey(const Key('eat-table-card')), findsNothing);
    });

    testWidgets('shows the customer\'s table bill when one is open here', (
      tester,
    ) async {
      await pump(
        tester,
        tab: DineInTab.fromJson({
          'id': 'tab-1',
          'status': 'OPEN',
          'openedAt': '2026-12-07T12:00:00Z',
          'currency': 'GHS',
          'grandTotalGhs': '150.00',
          'businessProfile': {'id': 'biz-1', 'businessName': 'Kitchen'},
          'table': {'id': 't4', 'label': '4'},
        }),
      );
      expect(find.text('Table 4'), findsOneWidget);
      expect(find.textContaining('Bill so far'), findsOneWidget);
    });
  });
}
