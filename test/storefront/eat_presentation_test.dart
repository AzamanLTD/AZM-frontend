// The six Eat layouts: what they show, what they keep reachable, and what each
// one does when it is used. Set AZ_CAPTURE and AZ_CAPTURE_DIR to also write a
// picture of every layout for design review.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/widgets/eat_presentation.dart';

import '../goldens/golden_harness.dart';

final _templates = StorePresentation.templates['FOOD_BEVERAGE']!;

StorePresentation _design(
  String template, {
  String heading = '',
  List<String> selection = const [],
  String palette = 'forest',
  String media = 'square',
  String density = 'airy',
  bool showDescription = true,
  Map<String, Object>? styling,
}) => StorePresentation.fromExperience({
  'presentation': {
    'version': 1,
    'template': template,
    'palette': palette,
    'heading': heading,
    'selection': selection,
    'media': media,
    'density': density,
    'showDescription': showDescription,
  },
  'styling': ?styling,
}, 'FOOD_BEVERAGE')!;

Map<String, Object> _style({
  String price = 'aligned',
  String heading = 'clean',
  String label = 'plain',
  String photo = 'original',
}) => {
  'version': 1,
  'price': price,
  'heading': heading,
  'label': label,
  'photo': photo,
};

/// Every price, label and photo style the app accepts for [template].
List<Map<String, Object>> _stylesFor(String template) => [
  for (final price in ['aligned', 'below', 'tag', 'overlay'])
    for (final photo in ['original', 'soft', 'hidden'])
      for (final label in ['plain', 'category', 'numbered'])
        _style(price: price, photo: photo, label: label),
].where((s) => _design(template, styling: s).styling != null).toList();

BusinessProduct _dish(
  String id,
  String name, {
  String? ghs = '20.00',
  String? description,
  String? category = 'FOOD_BEVERAGE',
  bool isActive = true,
  bool soldOut = false,
  bool options = false,
  ProductStock stock = ProductStock.untracked,
  String? image,
}) => BusinessProduct(
  id: id,
  businessProfileId: 'biz-1',
  name: name,
  slug: id,
  description: description,
  category: category,
  priceGhs: ghs,
  totalRevenue: 0,
  imageUrls: [?image],
  isActive: isActive,
  totalOrders: 0,
  soldOut: soldOut,
  stock: stock,
  optionGroups: options
      ? const [
          ProductOptionGroup(
            name: 'Size',
            required: true,
            maxSelection: 1,
            isVariant: true,
            options: [ProductOption(name: 'Large')],
          ),
        ]
      : const [],
);

List<BusinessProduct> _menu({String fishPrice = '85.00'}) => [
  _dish(
    'fish',
    'Grilled fish',
    ghs: fishPrice,
    description: 'Charred fish and garden vegetables',
    image: 'art:eat:1',
  ),
  _dish('rice', 'Spiced rice', ghs: '38.00', options: true),
  _dish('chicken', 'Crispy chicken', ghs: '55.00', soldOut: true),
  _dish('bowl', 'Garden bowl', ghs: '42.00', image: 'art:eat:2'),
  _dish(
    'samosa',
    'Samosas',
    ghs: '24.00',
    stock: const ProductStock(state: StockState.low, left: 2),
  ),
  _dish('juice', 'Orange juice', ghs: null),
  _dish('secret', 'Withdrawn stew', isActive: false),
];

const _sections = {
  'fish': 'Mains',
  'rice': 'Mains',
  'chicken': 'Mains',
  'bowl': 'Sides',
  'samosa': 'Sides',
  'juice': 'Drinks',
};

const _names = {
  'Grilled fish',
  'Spiced rice',
  'Crispy chicken',
  'Garden bowl',
  'Samosas',
  'Orange juice',
};

class _Page {
  final opened = <String>[];
  final scroll = ScrollController();
}

Future<void> _pump(
  WidgetTester tester,
  _Page page,
  StorePresentation design, {
  List<BusinessProduct>? products,
  Map<String, String> sections = _sections,
  Map<String, String> unavailable = const {},
  Color brand = const Color(0xFFB34700),
  Size size = const Size(400, 900),
  double text = 1,
  bool still = false,
  bool dark = false,
  String? font,
  Key? boundary,
  Widget Function(BusinessProduct)? actionFor,
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          fontFamily: font,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: page.scroll,
            child: RepaintBoundary(
              key: boundary,
              child: EatPresentation(
                presentation: design,
                products: products ?? _menu(),
                onOpen: (p) => page.opened.add(p.id),
                actionFor: actionFor,
                brand: brand,
                storeName: 'Nana’s Table',
                sections: sections,
                unavailable: unavailable,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _press(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pumpAndSettle();
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

Set<String> _shown() => {
  for (final name in _names)
    if (find.textContaining(name).evaluate().isNotEmpty) name,
};

/// Everything a customer can bring on screen, using only the layout itself.
Future<Set<String>> _reachable(WidgetTester tester, String template) async {
  final seen = _shown();
  final steps = switch (template) {
    'dishbook' => List.filled(5, 'eat-next-plate'),
    'counter' || 'cafe' => ['eat-section-Sides', 'eat-section-Drinks'],
    'combos' => List.filled(2, 'eat-next-main'),
    _ => const <String>[],
  };
  for (final step in steps) {
    await _press(tester, step);
    seen.addAll(_shown());
  }
  return seen;
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  for (final template in _templates) {
    testWidgets('$template keeps quick add separate from details', (
      tester,
    ) async {
      final page = _Page();
      String? added;
      await _pump(
        tester,
        page,
        _design(template),
        products: _menu().take(3).toList(),
        size: const Size(320, 780),
        text: 2,
        actionFor: (dish) => TextButton(
          onPressed: () => added = dish.id,
          child: Text('Add ${dish.name}'),
        ),
      );
      final button = find.text('Add Grilled fish');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      expect(added, 'fish');
      expect(page.opened, isEmpty);
      expect(find.text('Add Crispy chicken'), findsNothing);
    });
  }
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('every layout', () {
    for (final template in _templates) {
      testWidgets('$template reaches every active dish and no withdrawn one', (
        tester,
      ) async {
        await _pump(tester, _Page(), _design(template));
        expect(_key('eat-$template'), findsOneWidget);
        expect(await _reachable(tester, template), _names);
        expect(find.textContaining('Withdrawn stew'), findsNothing);
      });

      for (final dark in [false, true]) {
        testWidgets(
          '$template fits 320 wide at double text, ${dark ? 'dark' : 'light'}',
          (tester) async {
            await _pump(
              tester,
              _Page(),
              _design(template, heading: 'Everything from our kitchen today'),
              size: const Size(320, 640),
              text: 2,
              dark: dark,
              unavailable: const {'bowl': 'Served from 16:00 to 22:00'},
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(await _reachable(tester, template), _names);
            expect(tester.takeException(), isNull);
          },
        );
      }

      testWidgets('$template gives every control a 48 dp target', (
        tester,
      ) async {
        await _pump(tester, _Page(), _design(template, density: 'compact'));
        final taps = find.byType(InkWell);
        expect(taps, findsWidgets);
        for (var i = 0; i < taps.evaluate().length; i++) {
          final size = tester.getSize(taps.at(i));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
      });

      testWidgets('$template uses the restaurant heading, or its own', (
        tester,
      ) async {
        await _pump(
          tester,
          _Page(),
          _design(template, heading: 'Sunday lunch'),
        );
        expect(find.text('Sunday lunch'), findsOneWidget);
        await _pump(tester, _Page(), _design(template, heading: '   '));
        expect(find.text('Sunday lunch'), findsNothing);
        expect(
          find.text(
            const {
              'dishbook': 'Kitchen picks',
              'counter': 'Order at the counter',
              'tasting': 'The menu',
              'combos': 'Build a plate',
              'cafe': 'At the café',
              'market': 'The food hall',
            }[template]!,
          ),
          findsOneWidget,
        );
      });

      testWidgets('$template hides descriptions when asked', (tester) async {
        await _pump(tester, _Page(), _design(template));
        expect(find.text('Charred fish and garden vegetables'), findsOneWidget);
        await _pump(tester, _Page(), _design(template, showDescription: false));
        expect(find.text('Charred fish and garden vegetables'), findsNothing);
      });

      testWidgets('$template is tighter when compact', (tester) async {
        await _pump(tester, _Page(), _design(template));
        final airy = tester.getSize(_key('eat-$template')).height;
        await _pump(tester, _Page(), _design(template, density: 'compact'));
        final compact = tester.getSize(_key('eat-$template')).height;
        expect(compact, lessThan(airy));
      });

      testWidgets('$template says so when there is nothing to sell', (
        tester,
      ) async {
        await _pump(tester, _Page(), _design(template), products: const []);
        expect(find.text('No dishes on the menu yet.'), findsOneWidget);
        expect(find.byType(InkWell), findsNothing);
      });

      testWidgets('$template shows a new price without losing its place', (
        tester,
      ) async {
        await _pump(tester, _Page(), _design(template));
        expect(find.textContaining('85.00'), findsWidgets);
        await _pump(
          tester,
          _Page(),
          _design(template),
          products: _menu(fishPrice: '91.50'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('85.00'), findsNothing);
        expect(find.textContaining('91.50'), findsWidgets);
      });
    }
  });

  group('dish facts', () {
    testWidgets('price, options and stock are the server’s own', (
      tester,
    ) async {
      await _pump(tester, _Page(), _design('tasting'));
      expect(find.text('GH₵\u00A085.00'), findsOneWidget);
      expect(find.text('From GH₵\u00A038.00'), findsOneWidget);
      expect(find.text('Choices available'), findsOneWidget);
      expect(find.text('Sold out'), findsOneWidget);
      expect(find.text('Only 2 left'), findsOneWidget);
      expect(find.text('Price unavailable'), findsOneWidget);
    });

    testWidgets('the given reason wins and the dish can still be opened', (
      tester,
    ) async {
      final page = _Page();
      await _pump(
        tester,
        page,
        _design('tasting'),
        unavailable: const {'chicken': 'From 16:00', 'fish': ' '},
      );
      expect(find.text('From 16:00'), findsOneWidget);
      expect(find.text('Sold out'), findsNothing);
      await _press(tester, 'eat-dish-chicken');
      expect(page.opened, ['chicken']);
    });

    testWidgets('a sold-out dish keeps its return date', (tester) async {
      await _pump(
        tester,
        _Page(),
        _design('counter'),
        products: [
          _dish(
            'fish',
            'Grilled fish',
            stock: ProductStock(
              state: StockState.soldOut,
              restockEta: DateTime(2026, 12, 20),
            ),
          ),
        ],
      );
      expect(find.text('Sold out · Back 20 Dec'), findsOneWidget);
    });

    testWidgets('a dish is read out as one button', (tester) async {
      await _pump(tester, _Page(), _design('counter'));
      final node = tester.getSemantics(_key('eat-dish-fish'));
      expect(node, isSemantics(isButton: true, hasTapAction: true));
      expect(node.getSemanticsData().label, contains('Grilled fish'));
      expect(node.getSemanticsData().label, contains('85.00'));
    });

    testWidgets('the photo shape follows the published setting', (
      tester,
    ) async {
      for (final (media, ratio) in [
        ('square', 1.0),
        ('portrait', 0.8),
        ('landscape', 4 / 3),
      ]) {
        await _pump(tester, _Page(), _design('cafe', media: media));
        final shapes = tester.widgetList<AspectRatio>(find.byType(AspectRatio));
        expect(shapes, isNotEmpty);
        expect(shapes.every((s) => s.aspectRatio == ratio), isTrue);
      }
    });
  });

  group('sections', () {
    testWidgets('fall back to a real category, then to one plain menu', (
      tester,
    ) async {
      final products = [
        _dish('a', 'Kelewele', category: 'Snacks'),
        _dish('b', 'Sobolo', category: null),
        _dish('c', 'Waakye'),
      ];
      await _pump(
        tester,
        _Page(),
        _design('market'),
        products: products,
        sections: const {},
      );
      expect(_key('eat-jump-Snacks'), findsOneWidget);
      expect(_key('eat-jump-Menu'), findsOneWidget);
      expect(find.textContaining('FOOD_BEVERAGE'), findsNothing);

      await _pump(
        tester,
        _Page(),
        _design('counter'),
        products: products.skip(1).toList(),
        sections: const {},
      );
      expect(_key('eat-section-Menu'), findsNothing);
      expect(find.text('Sobolo'), findsOneWidget);
      expect(find.text('Waakye'), findsOneWidget);
    });
  });

  group('colours', () {
    for (final dark in [false, true]) {
      for (final brand in [
        Colors.white,
        Colors.black,
        const Color(0xFFFFE600),
        const Color(0xFF777777),
      ]) {
        testWidgets('brand $brand stays readable, dark $dark', (tester) async {
          await _pump(
            tester,
            _Page(),
            _design('dishbook', palette: 'brand'),
            brand: brand,
            dark: dark,
          );
          final button = tester.widget<Material>(
            find.descendant(
              of: _key('eat-see-fish'),
              matching: find.byType(Material),
            ),
          );
          final words = tester.widget<Text>(find.textContaining('See dish'));
          expect(
            _contrast(button.color!, words.style!.color!),
            greaterThanOrEqualTo(4.5),
          );
        });
      }
    }

    testWidgets('a house palette ignores the brand', (tester) async {
      await _pump(tester, _Page(), _design('dishbook'), brand: Colors.red);
      final button = tester.widget<Material>(
        find.descendant(
          of: _key('eat-see-fish'),
          matching: find.byType(Material),
        ),
      );
      expect(button.color, const Color(0xFF12483C));
    });
  });

  group('dishbook', () {
    testWidgets('turns by button and swipe, and wraps round', (tester) async {
      final page = _Page();
      await _pump(tester, page, _design('dishbook', selection: ['bowl']));
      expect(_key('eat-plate-bowl'), findsOneWidget);
      expect(find.text('Plate 1 of 6'), findsOneWidget);
      await _press(tester, 'eat-next-plate');
      expect(_key('eat-plate-fish'), findsOneWidget);
      expect(_key('eat-plate-bowl'), findsNothing);
      await tester.fling(_key('eat-cover-fish'), const Offset(200, 0), 1000);
      await tester.pumpAndSettle();
      expect(_key('eat-plate-bowl'), findsOneWidget);
      await _press(tester, 'eat-previous-plate');
      expect(find.text('Plate 6 of 6'), findsOneWidget);
      await _press(tester, 'eat-see-juice');
      await _press(tester, 'eat-cover-juice');
      expect(page.opened, ['juice', 'juice']);
    });

    testWidgets('contents jump to a page', (tester) async {
      final page = _Page();
      await _pump(tester, page, _design('dishbook'));
      expect(_key('eat-page-samosa'), findsNothing);
      await _press(tester, 'eat-contents');
      await _press(tester, 'eat-page-samosa');
      expect(_key('eat-plate-samosa'), findsOneWidget);
      expect(page.opened, isEmpty);
    });

    testWidgets('keeps its page on refresh and leaves a removed dish', (
      tester,
    ) async {
      await _pump(tester, _Page(), _design('dishbook'));
      await _press(tester, 'eat-next-plate');
      expect(_key('eat-plate-rice'), findsOneWidget);
      await _pump(
        tester,
        _Page(),
        _design('dishbook'),
        products: _menu().reversed.toList(),
      );
      await tester.pumpAndSettle();
      expect(_key('eat-plate-rice'), findsOneWidget);
      await _pump(
        tester,
        _Page(),
        _design('dishbook'),
        products: _menu().where((p) => p.id != 'rice').toList(),
      );
      await tester.pumpAndSettle();
      expect(_key('eat-plate-fish'), findsOneWidget);
    });

    testWidgets('reduced motion turns the page at once', (tester) async {
      await _pump(tester, _Page(), _design('dishbook'), still: true);
      expect(find.byType(AnimatedSwitcher), findsNothing);
      await tester.tap(_key('eat-next-plate'));
      await tester.pump();
      expect(_key('eat-plate-fish'), findsNothing);
      expect(_key('eat-plate-rice'), findsOneWidget);
    });
  });

  for (final template in ['counter', 'cafe']) {
    testWidgets('$template shows one section and survives losing it', (
      tester,
    ) async {
      final page = _Page();
      await _pump(tester, page, _design(template, selection: ['samosa']));
      // The section holding the restaurant's first pick is open.
      expect(
        tester.getSemantics(_key('eat-section-Sides')),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(find.text('Samosas'), findsOneWidget);
      expect(find.text('Orange juice'), findsNothing);
      await _press(tester, 'eat-section-Drinks');
      expect(find.text('Orange juice'), findsOneWidget);
      expect(find.text('Samosas'), findsNothing);
      await _press(tester, 'eat-dish-juice');
      expect(page.opened, ['juice']);
      await _pump(
        tester,
        page,
        _design(template, selection: ['samosa']),
        products: _menu().where((p) => p.id != 'juice').toList(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Samosas'), findsOneWidget);
    });
  }

  testWidgets('tasting is a numbered card in the restaurant’s order', (
    tester,
  ) async {
    final page = _Page();
    await _pump(
      tester,
      page,
      _design('tasting', selection: ['juice', 'gone', 'bowl']),
    );
    expect(find.text('01  Orange juice'), findsOneWidget);
    expect(find.text('02  Garden bowl'), findsOneWidget);
    expect(find.text('03  Grilled fish'), findsOneWidget);
    expect(find.byType(AspectRatio), findsNothing);
    await _press(tester, 'eat-dish-bowl');
    expect(page.opened, ['bowl']);
  });

  group('combos', () {
    testWidgets('changes the main and keeps the sides beside it', (
      tester,
    ) async {
      final page = _Page();
      await _pump(tester, page, _design('combos'));
      expect(find.text('Your main'), findsOneWidget);
      expect(_key('eat-main-fish'), findsOneWidget);
      expect(find.text('Each item is priced on its own.'), findsOneWidget);
      expect(find.text('Spiced rice'), findsNothing);
      await _press(tester, 'eat-next-main');
      expect(_key('eat-main-rice'), findsOneWidget);
      expect(find.text('Garden bowl'), findsOneWidget);
      await _press(tester, 'eat-dish-rice');
      await _press(tester, 'eat-dish-bowl');
      expect(page.opened, ['rice', 'bowl']);
    });

    testWidgets('starts with the pick, and pairs a menu with no sections', (
      tester,
    ) async {
      await _pump(tester, _Page(), _design('combos', selection: ['samosa']));
      expect(find.text('Start with'), findsOneWidget);
      expect(_key('eat-main-samosa'), findsOneWidget);
      expect(find.text('Grilled fish'), findsOneWidget);
      await _pump(
        tester,
        _Page(),
        _design('combos', selection: ['samosa']),
        sections: const {},
      );
      await tester.pumpAndSettle();
      expect(_shown(), _names);
    });
  });

  testWidgets('market jumps to a stall', (tester) async {
    final page = _Page();
    await _pump(tester, page, _design('market'), size: const Size(400, 420));
    expect(page.scroll.offset, 0);
    // Tapped where it stands, so only the jump itself can move the page.
    await tester.tap(_key('eat-jump-Drinks'));
    await tester.pumpAndSettle();
    expect(page.scroll.offset, greaterThan(0));
    final stall = tester.getRect(_key('eat-dish-juice'));
    expect(stall.top, lessThan(420));
    await _press(tester, 'eat-dish-juice');
    expect(page.opened, ['juice']);
  });

  group('detail styling', () {
    const fishPrice = 'GH₵\u00A085.00';
    Finder fishPhoto() => find.descendant(
      of: _key('eat-dish-fish'),
      matching: find.byType(AspectRatio),
    );
    Finder priceOnPhoto() =>
        find.descendant(of: fishPhoto(), matching: find.text(fishPrice));

    for (final template in _templates) {
      testWidgets('$template fits and keeps its price in every style', (
        tester,
      ) async {
        final styles = _stylesFor(template);
        expect(styles, isNotEmpty);
        for (final style in styles) {
          for (final text in [1.0, 2.0]) {
            await _pump(
              tester,
              _Page(),
              _design(template, styling: style),
              size: const Size(320, 700),
              text: text,
              still: true,
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: '$style at $text');
            expect(find.text(fishPrice), findsOneWidget, reason: '$style');
            expect(find.textContaining('Grilled fish'), findsOneWidget);
          }
        }
      });

      testWidgets('$template still reaches every dish when styled', (
        tester,
      ) async {
        // The tasting card has no photos to hide.
        final design = _design(
          template,
          styling: _style(photo: template == 'tasting' ? 'original' : 'hidden'),
        );
        expect(design.styling, isNotNull);
        await _pump(tester, _Page(), design);
        final taps = find.byType(InkWell);
        for (var i = 0; i < taps.evaluate().length; i++) {
          final size = tester.getSize(taps.at(i));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        expect(await _reachable(tester, template), _names);
      });

      testWidgets('$template dresses its heading', (tester) async {
        for (final (heading, weight, family) in [
          ('editorial', FontWeight.w500, 'Georgia'),
          ('clean', FontWeight.w600, 'Inter'),
          ('bold', FontWeight.w900, 'Inter'),
        ]) {
          await _pump(
            tester,
            _Page(),
            _design(
              template,
              heading: 'Sunday lunch',
              styling: _style(heading: heading),
            ),
          );
          final style = tester.widget<Text>(find.text('Sunday lunch')).style!;
          expect(style.fontWeight, weight);
          expect(style.fontFamily, family);
        }
      });
    }

    for (final price in ['tag', 'overlay']) {
      testWidgets('café $price sits on the photo and is read out once', (
        tester,
      ) async {
        await _pump(
          tester,
          _Page(),
          _design('cafe', styling: _style(price: price)),
        );
        expect(priceOnPhoto(), findsOneWidget);
        expect(find.text(fishPrice), findsOneWidget);
        final label = tester
            .getSemantics(_key('eat-dish-fish'))
            .getSemanticsData()
            .label;
        expect(label, contains('Grilled fish'));
        expect('85.00'.allMatches(label), hasLength(1));
        // No photo to carry it: the price stays under the name.
        final rice = find.text('From GH₵\u00A038.00');
        expect(rice, findsOneWidget);
        expect(
          tester.getTopLeft(rice).dy,
          greaterThan(tester.getTopLeft(find.text('Spiced rice')).dy),
        );
      });
    }

    testWidgets('a photo too small for a tag leaves the price below', (
      tester,
    ) async {
      await _pump(
        tester,
        _Page(),
        _design('cafe', styling: _style(price: 'tag')),
        size: const Size(260, 700),
      );
      expect(fishPhoto(), findsOneWidget);
      expect(priceOnPhoto(), findsNothing);
      expect(find.text(fishPrice), findsOneWidget);
    });

    testWidgets('an unknown price is never put on a tag', (tester) async {
      await _pump(
        tester,
        _Page(),
        _design('cafe', styling: _style(price: 'tag')),
        products: [_dish('fish', 'Fish', ghs: null, image: 'art:eat:1')],
      );
      final unknown = find.text('Price unavailable');
      expect(unknown, findsOneWidget);
      expect(fishPhoto(), findsOneWidget);
      expect(find.descendant(of: fishPhoto(), matching: unknown), findsNothing);
    });

    testWidgets('a dishbook tag has the photo to itself', (tester) async {
      final page = _Page();
      await _pump(
        tester,
        page,
        _design('dishbook', styling: _style(price: 'tag')),
      );
      final cover = _key('eat-cover-fish');
      expect(
        find.descendant(of: cover, matching: find.text(fishPrice)),
        findsOneWidget,
      );
      expect(
        tester.getBottomLeft(find.text('Kitchen picks')).dy,
        lessThanOrEqualTo(tester.getTopLeft(cover).dy),
      );
      expect(
        tester.getSemantics(cover).getSemanticsData().label,
        contains('Grilled fish'),
      );
      await _press(tester, 'eat-cover-fish');
      await _press(tester, 'eat-see-fish');
      expect(page.opened, ['fish', 'fish']);
    });

    testWidgets(
      'a missing cover keeps the status and takes only the space it needs',
      (tester) async {
        final page = _Page();
        await _pump(
          tester,
          page,
          _design('dishbook'),
          products: [_dish('rice', 'Rice', soldOut: true)],
        );
        expect(tester.getSize(_key('eat-cover-rice')).height, lessThan(200));
        expect(find.text('Sold out'), findsOneWidget);
        await _press(tester, 'eat-cover-rice');
        expect(page.opened, ['rice']);
      },
    );

    testWidgets('a dishbook without photos keeps its stock note', (
      tester,
    ) async {
      final page = _Page();
      await _pump(
        tester,
        page,
        _design(
          'dishbook',
          selection: ['chicken'],
          styling: _style(photo: 'hidden'),
        ),
      );
      expect(_key('eat-cover-chicken'), findsNothing);
      expect(find.text('Sold out'), findsOneWidget);
      await _press(tester, 'eat-see-chicken');
      expect(page.opened, ['chicken']);
    });

    for (final template in ['counter', 'combos', 'cafe', 'market']) {
      testWidgets('$template closes the space of a hidden photo', (
        tester,
      ) async {
        await _pump(tester, _Page(), _design(template, styling: _style()));
        final shown = tester.getSize(_key('eat-dish-fish')).height;
        await _pump(
          tester,
          _Page(),
          _design(template, styling: _style(photo: 'hidden')),
        );
        expect(find.byType(AspectRatio), findsNothing);
        expect(tester.getSize(_key('eat-dish-fish')).height, lessThan(shown));
      });
    }

    testWidgets('a counter price moves under the name', (tester) async {
      final name = find.text('Grilled fish');
      final price = find.text(fishPrice);
      await _pump(tester, _Page(), _design('counter', styling: _style()));
      expect(
        tester.getTopLeft(price).dx,
        greaterThan(tester.getTopLeft(name).dx),
      );
      await _pump(
        tester,
        _Page(),
        _design('counter', styling: _style(price: 'below')),
      );
      expect(tester.getTopLeft(price).dx, tester.getTopLeft(name).dx);
      expect(
        tester.getTopLeft(price).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(name).dy),
      );
    });

    testWidgets('numbers run on through the sections', (tester) async {
      await _pump(
        tester,
        _Page(),
        _design('counter', styling: _style(label: 'numbered')),
      );
      expect(find.text('01'), findsOneWidget);
      expect(find.text('03'), findsOneWidget);
      await _press(tester, 'eat-section-Sides');
      expect(find.text('01'), findsNothing);
      expect(find.text('04'), findsOneWidget);
      expect(find.text('05'), findsOneWidget);
    });

    testWidgets('a category label is only ever a real category', (
      tester,
    ) async {
      final design = _design('tasting', styling: _style(label: 'category'));
      await _pump(tester, _Page(), design);
      expect(find.text('Mains'), findsNWidgets(3));
      await _pump(tester, _Page(), design, sections: const {});
      expect(find.text('Menu'), findsNothing);
      expect(find.textContaining('FOOD_BEVERAGE'), findsNothing);
    });

    testWidgets('tasting prints one number or none', (tester) async {
      await _pump(
        tester,
        _Page(),
        _design('tasting', styling: _style(label: 'numbered')),
      );
      expect(find.text('01  Grilled fish'), findsOneWidget);
      expect(find.text('01'), findsNothing);
      await _pump(tester, _Page(), _design('tasting', styling: _style()));
      expect(find.text('Grilled fish'), findsOneWidget);
      expect(find.textContaining('01'), findsNothing);
    });

    testWidgets('no styling keeps the page as it was', (tester) async {
      await _pump(tester, _Page(), _design('dishbook'));
      expect(find.text('See dish · $fishPrice'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('eat-cover-fish'),
          matching: find.text('Kitchen picks'),
        ),
        findsOneWidget,
      );
      await _pump(tester, _Page(), _design('cafe'));
      expect(priceOnPhoto(), findsNothing);
      expect(find.text(fishPrice), findsOneWidget);
    });
  });

  // ── Pictures for design review ─────────────────────────────────────────────

  final dir = Platform.environment['AZ_CAPTURE_DIR'];
  final capture = Platform.environment.containsKey('AZ_CAPTURE') && dir != null;
  final looks = <(String, String, Map<String, Object>?)>[
    for (final template in _templates) ...[
      (template, template, null),
      (
        '$template-styled',
        template,
        switch (template) {
          'dishbook' => _style(price: 'tag', heading: 'editorial'),
          'cafe' => _style(price: 'overlay', heading: 'editorial'),
          'tasting' => _style(price: 'below', label: 'category'),
          'market' => _style(price: 'below', photo: 'soft', heading: 'bold'),
          _ => _style(label: 'numbered', photo: 'soft', heading: 'bold'),
        },
      ),
    ],
    ('dishbook-soft', 'dishbook', _style(price: 'overlay', photo: 'soft')),
    ('counter-hidden', 'counter', _style(photo: 'hidden', label: 'category')),
  ];
  for (final (look, template, styling) in looks) {
    for (final dark in [false, true]) {
      final name = '$look-${dark ? 'dark' : 'light'}';
      testWidgets('capture $name', (tester) async {
        await tester.runAsync(() async {
          await loadGoldenFonts();
          const georgia = 'C:/Windows/Fonts/georgia.ttf';
          for (final (family, path) in [
            (
              'packages/hugeicons_pro/HugeIconsStroke',
              'test/goldens/fonts/hugeicons-stroke.ttf',
            ),
            ('Georgia', File(georgia).existsSync() ? georgia : kGoldenFontPath),
          ]) {
            final bytes = await File(path).readAsBytes();
            await (FontLoader(
              family,
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
          }
        });
        final key = GlobalKey();
        await _pump(
          tester,
          _Page(),
          _design(template, palette: 'clay', styling: styling),
          size: const Size(390, 844),
          dark: dark,
          font: kGoldenFontFamily,
          boundary: key,
          unavailable: const {'bowl': 'From 16:00'},
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() async {
          final box =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await box.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory(dir!).createSync(recursive: true);
          File(
            '$dir/eat-$name.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
        });
      }, skip: !capture);
    }
  }
}
