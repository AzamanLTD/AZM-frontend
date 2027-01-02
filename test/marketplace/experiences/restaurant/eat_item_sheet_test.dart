// The Eat item sheet: size and add-on groups as the restaurant set them
// (required blocks Add, a limit stops at its number), a quantity stepper, and
// a line total from the server's cedi prices only, "—" when unknown. Also the
// dish photo: the Photo Studio cut-out leads, an unavailable dish goes grey
// and says why.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart'
    show EatSection;

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_item_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/az_money.dart';

BusinessProduct _product({
  String? priceGhs = '50.00',
  double? priceUsdc = 3.25,
  Map<String, dynamic>? media,
  List<String> images = const [],
}) => BusinessProduct.fromJson({
  'id': 'p1',
  'businessProfileId': 'biz-1',
  'name': 'Jollof',
  'slug': 'jollof',
  'description': 'Smoky, with shito',
  'priceUsdc': priceUsdc,
  'priceGhs': priceGhs,
  'isActive': true,
  'imageUrls': images,
  'media': ?media,
});

RestaurantDish _dish({bool requireSide = true}) => RestaurantDish.fromJson({
  'id': 'p1',
  'name': 'Jollof',
  'variants': [
    {'id': 's', 'name': 'Small', 'priceDelta': 0, 'priceDeltaGhs': '0.00'},
    {'id': 'l', 'name': 'Large', 'priceDelta': 1, 'priceDeltaGhs': '15.00'},
  ],
  'modifierGroups': [
    {
      'id': 'side',
      'name': 'Side',
      'required': requireSide,
      'maxSelection': 1,
      'options': [
        {'id': 'plantain', 'name': 'Plantain', 'priceDelta': 0},
        {'id': 'salad', 'name': 'Salad', 'priceDelta': 0},
      ],
    },
    {
      'id': 'extras',
      'name': 'Extras',
      'maxSelection': 2,
      'options': [
        {
          'id': 'egg',
          'name': 'Egg',
          'priceDelta': 0.5,
          'priceDeltaGhs': '5.00',
        },
        {
          'id': 'fish',
          'name': 'Fish',
          'priceDelta': 1,
          'priceDeltaGhs': '10.00',
        },
        {
          'id': 'meat',
          'name': 'Meat',
          'priceDelta': 1,
          'priceDeltaGhs': '12.00',
        },
      ],
    },
  ],
});

String _g(String v) => AzMoney.ghsExact(v)!;

void main() {
  testWidgets(
    'shortlisting preserves choices and checks today’s prices before adding',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final colors = ThemeProvider.getColors(AzamanTheme.light);
      late BuildContext host;
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  host = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      Future<EatDishResult?> show({
        EatDishDraft? saved,
        bool guided = false,
        bool available = true,
        bool canStartOrder = true,
      }) {
        final item = MenuItemView(
          product: _product(priceGhs: guided ? '55.00' : '50.00'),
          dish: _dish(),
          availableNow: available,
        );
        return showEatDishDetail(
          host,
          item: item,
          section: EatSection(
            id: 'rice',
            title: 'Rice',
            icon: Icons.restaurant_rounded,
            items: [item],
          ),
          colors: colors,
          guided: guided,
          canStartOrder: canStartOrder,
          saved: saved,
        );
      }

      Future<void> tap(String key) async {
        final target = find.byKey(Key(key));
        await t.scrollUntilVisible(
          target,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      final readOnly = show(canStartOrder: false);
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('eat-start-order')))
            .onPressed,
        isNull,
      );
      expect(
        t.widget<TextButton>(find.byKey(const Key('eat-save-dish'))).onPressed,
        isNotNull,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(await readOnly, isNull);

      final browsing = show();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('eat-dish-add')), findsNothing);
      await tap('eat-size-l');
      await tap('eat-option-side-salad');
      await tap('eat-option-extras-egg');
      await tap('eat-qty-plus');
      final field = find.byKey(const Key('eat-item-note'));
      await t.scrollUntilVisible(
        field,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(field, 'No pepper');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('eat-save-dish')));
      await t.pumpAndSettle();
      final saved = (await browsing)!;
      expect(saved.action, EatDishAction.shortlist);
      expect(saved.draft.selections, {
        'size': 'Large',
        'Side': 'Salad',
        'Extras': 'Egg',
      });
      expect(saved.draft.quantity, 2);
      expect(saved.draft.note, 'No pepper');
      expect(saved.draft.total, _g('140.00'));

      expect(
        saved.draft.currentTotal(
          MenuItemView(
            product: _product(priceGhs: '55.00'),
            dish: _dish(),
            availableNow: true,
          ),
        ),
        _g('150.00'),
      );
      expect(
        saved.draft.currentTotal(
          MenuItemView(product: _product(), dish: _dish(), availableNow: false),
        ),
        '—',
      );
      expect(
        saved.draft.currentTotal(
          MenuItemView(product: _product(), dish: null, availableNow: true),
        ),
        '—',
      );
      final reviewing = show(saved: saved.draft, guided: true);
      await t.pumpAndSettle();
      expect(find.text('Add · ${_g('150.00')}'), findsOneWidget);
      await t.tap(find.byKey(const Key('eat-dish-add')));
      await t.pumpAndSettle();
      final added = (await reviewing)!;
      expect(added.action, EatDishAction.add);
      expect(added.draft.selections, saved.draft.selections);
      expect(added.draft.quantity, 2);
      expect(added.draft.note, 'No pepper');
      expect(added.draft.total, _g('150.00'));

      final closed = show(saved: saved.draft, available: false);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('eat-start-order')), findsNothing);
      expect(find.byKey(const Key('eat-save-dish')), findsNothing);
      await t.tap(find.byKey(const Key('eat-remove-dish')));
      await t.pumpAndSettle();
      expect((await closed)?.action, EatDishAction.remove);
      expect(t.takeException(), isNull);
    },
  );

  group('EatItemQuote', () {
    test('cedi unit plus stored cedi deltas, times quantity, exact', () {
      final q = EatItemQuote.of(
        product: _product(),
        dish: _dish(),
        selections: {'size': 'Large', 'Extras': 'Egg, Fish'},
      );
      expect(q.unitGhs, '80.00');
      expect(q.total(3), _g('240.00'));
    });

    test('no server price at all is "—", never 0', () {
      final q = EatItemQuote.of(
        product: _product(priceGhs: null, priceUsdc: null),
        dish: null,
        selections: const {},
      );
      expect(q.known, isFalse);
      expect(q.total(2), '—');
    });

    test('USDC only stays USDC, unconverted', () {
      final q = EatItemQuote.of(
        product: _product(priceGhs: null),
        dish: null,
        selections: const {},
      );
      expect(q.unitGhs, isNull);
      expect(q.total(2), '6.50 USDC');
    });

    test('choices are complete only with a size and every required group', () {
      final dish = _dish();
      expect(eatChoicesComplete(dish, null, {}), isFalse);
      expect(eatChoicesComplete(dish, 'Small', {}), isFalse);
      expect(
        eatChoicesComplete(dish, 'Small', {
          'side': {'plantain'},
        }),
        isTrue,
      );
      expect(eatChoicesComplete(null, null, {}), isTrue);
    });
  });

  group('EatItemSheet', () {
    final colors = ThemeProvider.getColors(AzamanTheme.light);
    final added = <(Map<String, String>, int)>[];
    String? sentNote;

    Future<void> pump(
      WidgetTester tester, {
      BusinessProduct? product,
      RestaurantDish? dish,
      String? reason,
      int guests = 1,
    }) async {
      sentNote = null;
      added.clear();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EatItemSheet(
              product: product ?? _product(),
              dish: dish ?? _dish(),
              icon: Icons.restaurant_rounded,
              colors: colors,
              scrollController: ScrollController(),
              unavailableReason: reason,
              guests: guests,
              onAdd: (s, q, note) {
                sentNote = note;
                added.add((s, q));
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('the kitchen gets the split and the complete note', (t) async {
      await pump(t, guests: 2, dish: _dish(requireSide: false));
      await t.tap(find.byKey(const Key('eat-size-s')));
      await t.tap(find.byKey(const Key('eat-qty-plus')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Share'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        t.element(find.text('Share')),
        alignment: .5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Share'));
      await t.pumpAndSettle();
      final field = find.byKey(const Key('eat-item-note'));
      await t.scrollUntilVisible(
        field,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      final add = find.byKey(const Key('eat-dish-add'));
      const header = 'Guest 1 x 1, Guest 2 x 1\n';
      final max = 'a' * (200 - header.length);
      await t.enterText(field, '${max}b');
      await t.pump();
      expect(t.widget<FilledButton>(add).onPressed, isNull);
      expect(t.widget<TextField>(field).controller!.text, '${max}b');
      await t.enterText(field, max);
      await t.pump();
      await t.tap(add);
      await t.pump();
      expect(added.single.$2, 2);
      expect(sentNote, '$header$max');
    });

    testWidgets('an untouched table defaults to guest one', (t) async {
      await pump(t, guests: 3, dish: _dish(requireSide: false));
      await t.tap(find.byKey(const Key('eat-size-s')));
      await t.pump();
      await t.tap(find.byKey(const Key('eat-dish-add')));
      await t.pump();
      expect(sentNote, 'Guest 1 x 1');
    });

    testWidgets('required choices block Add; the total follows the choices', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Choose what is required'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('eat-dish-add')))
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const Key('eat-size-l')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('eat-option-side-salad')));
      await tester.pump();
      expect(find.text('Add · ${_g('65.00')}'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('eat-qty-plus')));
      await tester.tap(find.byKey(const Key('eat-qty-plus')));
      await tester.pump();
      expect(find.text('Add · ${_g('130.00')}'), findsOneWidget);

      await tester.tap(find.byKey(const Key('eat-dish-add')));
      await tester.pump();
      expect(added.single.$2, 2);
      expect(added.single.$1['size'], 'Large');
      expect(added.single.$1['Side'], 'Salad');
    });

    testWidgets('a group stops at its limit; quantity never goes below one', (
      tester,
    ) async {
      await pump(tester, dish: _dish(requireSide: false));
      await tester.ensureVisible(
        find.byKey(const Key('eat-option-extras-egg')),
      );
      for (final id in ['egg', 'fish', 'meat']) {
        await tester.ensureVisible(find.byKey(Key('eat-option-extras-$id')));
        await tester.tap(find.byKey(Key('eat-option-extras-$id')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('eat-size-s')));
      await tester.pump();
      // Egg (5.00) and Fish (10.00) only: the third is refused.
      expect(find.text('Add · ${_g('65.00')}'), findsOneWidget);
      await tester.tap(find.byKey(const Key('eat-qty-minus')));
      await tester.pump();
      expect(find.byKey(const Key('eat-qty')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('eat-qty'))).data, '1');
    });

    testWidgets('no price from the server: "—" and Add stays off', (
      tester,
    ) async {
      await pump(
        tester,
        product: _product(priceGhs: null, priceUsdc: null),
        dish: null,
      );
      expect(find.byKey(const Key('eat-item-price')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('eat-item-price'))).data,
        '—',
      );
      expect(find.text('Price unavailable'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('eat-dish-add')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('a sold-out dish shows the reason and offers no Add', (
      tester,
    ) async {
      await pump(tester, reason: 'Sold out today');
      expect(find.byKey(const Key('eat-dish-add')), findsNothing);
      expect(find.text('Sold out today'), findsWidgets);
    });

    testWidgets('large text keeps every control reachable', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, dish: _dish(requireSide: false));
      expect(tester.takeException(), isNull);
      final size = tester.getSize(find.byKey(const Key('eat-qty-plus')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });
  });

  group('EatDishPhoto', () {
    final colors = ThemeProvider.getColors(AzamanTheme.light);

    test('the cut-out leads, then the first photo, then nothing', () {
      final cut = _product(
        media: {'cutoutUrl': 'https://x/cut.png'},
        images: ['https://x/a.jpg'],
      );
      expect(eatPhotoOf(cut), (url: 'https://x/cut.png', cutout: true));
      expect(eatPhotoOf(_product(images: ['https://x/a.jpg'])), (
        url: 'https://x/a.jpg',
        cutout: false,
      ));
      expect(eatPhotoOf(_product()).url, isNull);
    });

    testWidgets('an unavailable dish says why on the picture', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: EatDishPhoto(
            product: _product(),
            icon: Icons.restaurant_rounded,
            colors: colors,
            width: 100,
            height: 100,
            unavailableLabel: 'Sold out',
          ),
        ),
      );
      expect(
        find.byKey(const Key('eat-dish-unavailable-label')),
        findsOneWidget,
      );
      expect(find.text('Sold out'), findsOneWidget);
    });
  });
}
