import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'dart:math' as math;

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/widgets/shop_presentation.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../goldens/golden_harness.dart';

/// Pictures of the six layouts for a review. Not a comparison; only runs with
/// AZ_CAPTURE set. Captures stay outside the reference goldens.
final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

const _templates = [
  'lookbook',
  'aisles',
  'drop',
  'catalogue',
  'spotlight',
  'boutique',
];

const _defaultHeading = {
  'lookbook': 'The new collection',
  'aisles': 'Shop by aisle',
  'drop': 'THE DROP',
  'catalogue': 'All pieces',
  'spotlight': 'In the spotlight',
  'boutique': 'The style board',
};

/// A product as the public read sends it.
BusinessProduct _product(
  String id,
  String name, {
  String? ghs = '95.00',
  String? category = 'Clothing',
  String? description,
  bool soldOut = false,
  bool active = true,
  Map<String, dynamic> more = const {},
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'priceGhs': ghs,
  'category': category,
  'description': description,
  'soldOut': soldOut,
  'isActive': active,
  'imageUrls': const <String>[],
  'totalOrders': 0,
  'totalRevenue': 0,
  ...more,
});

final _stock = [
  _product('tee', 'Studio tee', description: 'Relaxed cotton, S to XL'),
  _product('runner', 'Track runner', ghs: '420.00', category: 'Footwear'),
  _product('watch', 'Day watch', ghs: '250.00', category: 'Accessories'),
  _product(
    'bag',
    'Quilted bag',
    ghs: '1320.00',
    category: 'Accessories',
    soldOut: true,
  ),
  _product('denim', 'Straight denim', ghs: null),
  _product(
    'jacket',
    'Denim jacket',
    ghs: '80.00',
    more: {'stockState': 'LOW', 'stockLeft': 2},
  ),
];

/// The same shop with a picture on every product.
const _art = [1, 4, 2, 5, 6, 7];
final _pictured = [
  for (final (i, p) in _stock.indexed)
    _product(
      p.id,
      p.name,
      ghs: p.priceGhs,
      category: p.category,
      description: p.description,
      soldOut: p.soldOut,
      more: {
        'imageUrls': ['art:goods:fashion:${_art[i]}'],
        if (p.id == 'jacket') ...{'stockState': 'LOW', 'stockLeft': 2},
      },
    ),
];

/// Detail styling as the shop publishes it.
Map<String, dynamic> _style({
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

const _pricesOnPhoto = {'lookbook', 'drop', 'spotlight', 'boutique'};

/// Every price and photo choice the layout may publish.
Iterable<Map<String, dynamic>> _stylesOf(String template) sync* {
  const labels = ['plain', 'category', 'numbered'];
  const headings = ['editorial', 'clean', 'bold'];
  var i = 0;
  for (final photo in ['original', 'soft', 'whole', 'hidden']) {
    for (final price in ['aligned', 'below', 'tag', 'overlay']) {
      final onPhoto = price == 'tag' || price == 'overlay';
      if (onPhoto &&
          (photo == 'hidden' ||
              photo == 'whole' ||
              !_pricesOnPhoto.contains(template))) {
        continue;
      }
      yield _style(
        price: price,
        photo: photo,
        label: labels[i % 3],
        heading: headings[i % 3],
      );
      i++;
    }
  }
}

StorePresentation _design(
  String template, [
  Map<String, dynamic>? patch,
  Map<String, dynamic>? styling,
]) {
  final design = StorePresentation.fromExperience({
    'presentation': {
      'version': 1,
      'template': template,
      'heading': '',
      'selection': const <String>[],
      'palette': 'forest',
      'media': 'square',
      'density': 'airy',
      'showDescription': true,
      ...?patch,
    },
    'styling': ?styling,
  }, 'RETAIL')!;
  // A refused style would quietly test the plain layout.
  if (styling != null) expect(design.styling, isNotNull, reason: '$styling');
  return design;
}

void main() {
  final opened = <String>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    opened.clear();
  });

  /// Pumping again keeps the state, as a refreshed store page would.
  Future<void> pump(
    WidgetTester tester,
    String template, {
    Map<String, dynamic>? patch,
    Map<String, dynamic>? styling,
    List<BusinessProduct>? products,
    Map<String, String> sectionNames = const {},
    double width = 390,
    double height = 3000,
    double textScale = 1,
    bool still = false,
    Brightness brightness = Brightness.light,
    Color brand = const Color(0xFF0B6E4F),
  }) async {
    tester.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: still,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ShopPresentation(
                presentation: _design(template, patch, styling),
                products: products ?? _stock,
                onOpen: (p) => opened.add(p.id),
                brand: brand,
                storeName: 'Osu Objects',
                sectionNames: sectionNames,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder item(String id) => find.byKey(ValueKey('shop-item-$id'));
  final lead = find.byKey(const Key('shop-lead'));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String id) => tester.getTopLeft(item(id)).dy;

  /// What opens the product a layout leads with.
  Finder leading(String template, String id) => switch (template) {
    'lookbook' || 'drop' => lead,
    'spotlight' => find.byKey(const Key('shop-spotlight-open')),
    _ => item(id),
  };

  group('every layout', () {
    for (final template in _templates) {
      testWidgets('$template shows the published heading or its own', (
        tester,
      ) async {
        await pump(tester, template);
        expect(find.text(_defaultHeading[template]!), findsOneWidget);

        await pump(tester, template, patch: {'heading': 'Harmattan edit'});
        expect(find.text(_defaultHeading[template]!), findsNothing);
        expect(
          find.text(template == 'drop' ? 'HARMATTAN EDIT' : 'Harmattan edit'),
          findsOneWidget,
        );
      });

      testWidgets('$template fits a 320 phone with text at twice the size', (
        tester,
      ) async {
        for (final media in StorePresentation.shapes) {
          for (final density in ['airy', 'compact']) {
            await pump(
              tester,
              template,
              width: 320,
              textScale: 2,
              patch: {
                'media': media,
                'density': density,
                'heading': 'Everything we made for the long dry season',
              },
              products: [
                _product(
                  'long',
                  'Hand-finished reversible linen overshirt with pockets',
                  ghs: '123456.00',
                  description: 'A long line about the cloth and the cut. ' * 4,
                  more: {'stockState': 'LOW', 'stockLeft': 2},
                ),
                ..._stock,
              ],
            );
            expect(tester.takeException(), isNull, reason: '$media $density');
          }
        }
      });

      testWidgets('$template lays out on phones, tablets and in the dark', (
        tester,
      ) async {
        for (final width in [320.0, 390.0, 600.0, 1024.0]) {
          await pump(
            tester,
            template,
            width: width,
            height: 6000,
            brightness: Brightness.dark,
          );
          expect(tester.takeException(), isNull, reason: '$width');
        }
      });

      testWidgets('$template keeps every press target at least 48 by 48', (
        tester,
      ) async {
        await pump(tester, template, width: 320);
        final wells = find.byType(InkWell);
        expect(wells, findsWidgets);
        for (final well in wells.evaluate()) {
          final size = well.size!;
          expect(math.min(size.width, size.height), greaterThanOrEqualTo(48));
        }
      });

      testWidgets('$template copes with one product and with none', (
        tester,
      ) async {
        await pump(tester, template, products: [_stock.first]);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Studio tee'), findsWidgets);

        await pump(tester, template, products: const []);
        expect(tester.takeException(), isNull);
        expect(find.text('No products available yet'), findsOneWidget);
      });

      testWidgets('$template leads with the pick and leaves out hidden and '
          'missing products', (tester) async {
        await pump(
          tester,
          template,
          patch: {
            'selection': ['gone', 'hidden', 'runner'],
          },
          products: [
            ..._stock,
            _product('hidden', 'Not for sale', active: false),
          ],
        );
        expect(find.textContaining('Not for sale'), findsNothing);
        await tap(tester, leading(template, 'runner'));
        expect(opened, ['runner']);
      });

      testWidgets('$template follows the switch for descriptions', (
        tester,
      ) async {
        final text = find.textContaining('Relaxed cotton', findRichText: true);
        await pump(tester, template);
        expect(text, findsWidgets);
        await pump(tester, template, patch: {'showDescription': false});
        expect(text, findsNothing);
      });

      testWidgets('$template shows a changed price', (tester) async {
        await pump(tester, template, products: [_stock.first]);
        final before = StorePrice.of(_stock.first).label();
        expect(find.textContaining(before), findsWidgets);
        final changed = _product('tee', 'Studio tee', ghs: '110.00');
        await pump(tester, template, products: [changed]);
        expect(find.textContaining(before), findsNothing);
        expect(
          find.textContaining(StorePrice.of(changed).label()),
          findsWidgets,
        );
      });

      testWidgets('$template says when a price is unknown or an item is sold '
          'out, and still opens it', (tester) async {
        await pump(
          tester,
          template,
          products: [_product('bag', 'Quilted bag', ghs: null, soldOut: true)],
        );
        expect(find.textContaining(StorePrice.unavailable), findsWidgets);
        expect(find.textContaining('Sold out'), findsWidgets);
        expect(find.textContaining('0.00'), findsNothing);
        await tap(tester, leading(template, 'bag'));
        expect(opened, ['bag']);
      });
    }

    for (final template in _templates.where((t) => t != 'spotlight')) {
      testWidgets('$template reaches all of a large catalogue', (tester) async {
        final many = [for (var i = 0; i < 70; i++) _product('p$i', 'Item $i')];
        await pump(tester, template, products: many);
        final more = find.byKey(const Key('shop-show-more'));
        expect(more, findsOneWidget);
        expect(item('p69'), findsNothing);
        for (var i = 0; i < 5 && more.evaluate().isNotEmpty; i++) {
          await tap(tester, more);
        }
        expect(more, findsNothing);
        final hasLead = lead.evaluate().isNotEmpty;
        for (var i = hasLead ? 1 : 0; i < 70; i++) {
          expect(item('p$i'), findsOneWidget, reason: 'p$i');
        }
      });
    }
  });

  testWidgets('photo shape and spacing change the cards', (tester) async {
    double shape() => tester
        .widget<AspectRatio>(
          find.descendant(of: item('tee'), matching: find.byType(AspectRatio)),
        )
        .aspectRatio;
    double between() =>
        tester.getTopLeft(item('denim')).dx -
        tester.getTopRight(item('tee')).dx;

    await pump(tester, 'aisles', patch: {'media': 'portrait'});
    expect(shape(), closeTo(0.8, 0.001));
    expect(between(), closeTo(16, 0.01));
    await pump(
      tester,
      'aisles',
      patch: {'media': 'landscape', 'density': 'compact'},
    );
    expect(shape(), closeTo(4 / 3, 0.001));
    expect(between(), closeTo(9, 0.01));
  });

  testWidgets('the palette sets the colour, and white reads on any brand', (
    tester,
  ) async {
    Color ground() => tester
        .widget<ColoredBox>(
          find.ancestor(of: lead, matching: find.byType(ColoredBox)).first,
        )
        .color;

    await pump(tester, 'drop', patch: {'palette': 'clay'});
    expect(ground(), const Color(0xFF883619));

    for (final brand in const [
      Color(0xFFFFE600),
      Color(0xFFFFFFFF),
      Color(0xFF0B6E4F),
      Color(0xFF000000),
    ]) {
      await pump(tester, 'drop', patch: {'palette': 'brand'}, brand: brand);
      final contrast = 1.05 / (ground().computeLuminance() + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: '$brand');
    }
  });

  group('lookbook', () {
    testWidgets('opens the cover and the pieces of the edit', (tester) async {
      await pump(tester, 'lookbook');
      expect(item('tee'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('shop-lookbook-rail')),
          matching: item('jacket'),
        ),
        findsOneWidget,
      );
      await tap(tester, lead);
      await tap(tester, item('jacket'));
      expect(opened, ['tee', 'jacket']);
    });

    testWidgets('speaks the heading with the cover', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, 'lookbook', patch: {'heading': 'City days'});
      expect(
        find.bySemanticsLabel(RegExp(r'^City days, Studio tee, .*95\.00')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('aisles', () {
    Finder aisle(String key) => find.byKey(ValueKey('shop-aisle-$key'));
    final sidebar = find.byKey(const Key('shop-aisle-sidebar'));
    final tabs = find.byKey(const Key('shop-aisle-tabs'));

    testWidgets('puts departments beside the shelves when there is room', (
      tester,
    ) async {
      await pump(tester, 'aisles');
      expect(sidebar, findsOneWidget);
      expect(tabs, findsNothing);
      expect(
        tester.getTopRight(sidebar).dx,
        lessThanOrEqualTo(tester.getTopLeft(item('tee')).dx),
      );

      await pump(tester, 'aisles', width: 320);
      expect(sidebar, findsNothing);
      expect(tabs, findsOneWidget);

      await pump(tester, 'aisles', textScale: 2);
      expect(sidebar, findsNothing);
      expect(tabs, findsOneWidget);
    });

    testWidgets('shows the chosen department, and keeps it on a refresh', (
      tester,
    ) async {
      await pump(tester, 'aisles');
      expect(item('watch'), findsNothing);
      await tap(tester, aisle('accessories'));
      expect(item('watch'), findsOneWidget);
      expect(item('bag'), findsOneWidget);
      expect(item('tee'), findsNothing);

      await pump(tester, 'aisles', products: _stock.reversed.toList());
      expect(item('watch'), findsOneWidget);
      expect(item('tee'), findsNothing);

      // The department is gone from the shop: back to the first one.
      await pump(
        tester,
        'aisles',
        products: _stock.where((p) => p.category != 'Accessories').toList(),
      );
      expect(aisle('accessories'), findsNothing);
      expect(item('tee'), findsOneWidget);
    });

    testWidgets('walks to the next aisle and starts at its top', (
      tester,
    ) async {
      await pump(tester, 'aisles', height: 500);
      final next = find.byKey(const Key('shop-next-aisle'));
      await tap(tester, next);
      expect(item('runner'), findsOneWidget);
      expect(find.text('Shop by aisle').hitTestable(), findsOneWidget);
      await tap(tester, next);
      await tap(tester, next);
      expect(item('tee'), findsOneWidget);
    });

    testWidgets('prefers the section names of the shop and gathers the rest', (
      tester,
    ) async {
      await pump(
        tester,
        'aisles',
        sectionNames: {'s1': 'Gifts under 100'},
        products: [
          _product('a', 'Card', more: {'catalogSectionId': 's1'}),
          _product('b', 'Lamp', category: 'HOME_LIVING'),
          _product('c', 'Rug', category: 'Home living'),
          _product('d', 'Mystery', category: null),
        ],
      );
      expect(find.text('Gifts under 100'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      await tap(tester, aisle('home living'));
      expect(item('b'), findsOneWidget);
      expect(item('c'), findsOneWidget);
    });

    testWidgets('has no department list when there is only one', (
      tester,
    ) async {
      await pump(tester, 'aisles', products: [_stock.first]);
      expect(sidebar, findsNothing);
      expect(tabs, findsNothing);
      expect(find.byKey(const Key('shop-next-aisle')), findsNothing);
    });
  });

  group('drop', () {
    testWidgets('filters the release to what is available, and back', (
      tester,
    ) async {
      await pump(tester, 'drop');
      expect(item('bag'), findsOneWidget);
      expect(find.text('NO. 05'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('shop-drop-all'))).dy,
        tester.getTopLeft(find.byKey(const Key('shop-drop-available'))).dy,
      );
      await tap(tester, find.byKey(const Key('shop-drop-available')));
      expect(item('bag'), findsNothing);
      expect(item('denim'), findsOneWidget);
      expect(find.text('NO. 05'), findsOneWidget, reason: 'numbers stay');

      await pump(tester, 'drop', products: _stock.reversed.toList());
      expect(item('bag'), findsNothing, reason: 'the choice stays');
      await tap(tester, find.byKey(const Key('shop-drop-all')));
      expect(item('bag'), findsOneWidget);
    });

    testWidgets('offers no filter when everything is available', (
      tester,
    ) async {
      await pump(tester, 'drop', products: _stock.take(3).toList());
      expect(find.byKey(const Key('shop-drop-available')), findsNothing);
    });
  });

  group('catalogue', () {
    final search = find.byKey(const Key('shop-search'));

    testWidgets('searches names and descriptions', (tester) async {
      await pump(tester, 'catalogue');
      await tester.enterText(search, 'denim');
      await tester.pumpAndSettle();
      expect(item('denim'), findsOneWidget);
      expect(item('jacket'), findsOneWidget);
      expect(item('tee'), findsNothing);
      expect(find.text('2 items'), findsOneWidget);

      await tester.enterText(search, 'COTTON relaxed');
      await tester.pumpAndSettle();
      expect(item('tee'), findsOneWidget);
      expect(find.text('1 item'), findsOneWidget);

      await tester.enterText(search, 'umbrella');
      await tester.pumpAndSettle();
      expect(
        find.text('Nothing in this shop matches your search'),
        findsOneWidget,
      );
      await tap(tester, find.byKey(const Key('shop-search-clear')));
      expect(find.text('6 items'), findsOneWidget);
    });

    testWidgets('keeps the search when the stock is refreshed', (tester) async {
      await pump(tester, 'catalogue');
      await tester.enterText(search, 'denim');
      await tester.pumpAndSettle();
      await pump(
        tester,
        'catalogue',
        products: [..._stock, _product('skirt', 'Denim skirt')],
      );
      expect(item('skirt'), findsOneWidget);
      expect(item('tee'), findsNothing);
    });

    testWidgets('sorts by the price including the required size', (
      tester,
    ) async {
      await pump(
        tester,
        'catalogue',
        products: [
          _product(
            'sized',
            'Tee',
            ghs: '38.00',
            more: {
              'variants': [
                {'name': 'Large', 'priceDeltaGhs': '5.00'},
              ],
            },
          ),
          _product('plain', 'Cap', ghs: '40.00'),
        ],
      );
      await tap(tester, find.byKey(const Key('shop-sort-price')));
      expect(top(tester, 'plain'), lessThan(top(tester, 'sized')));
      expect(find.text('From GH\u20b5\u00A043.00'), findsOneWidget);
    });

    testWidgets('sorts by cedi price with unknown prices last', (tester) async {
      await pump(tester, 'catalogue');
      expect(top(tester, 'tee'), lessThan(top(tester, 'jacket')));
      await tap(tester, find.byKey(const Key('shop-sort-price')));
      const order = ['jacket', 'tee', 'watch', 'runner', 'bag', 'denim'];
      for (var i = 1; i < order.length; i++) {
        expect(top(tester, order[i - 1]), lessThan(top(tester, order[i])));
      }
      await tap(tester, find.byKey(const Key('shop-sort-shop')));
      expect(top(tester, 'tee'), lessThan(top(tester, 'jacket')));
    });
  });

  group('spotlight', () {
    Finder shown(String id) => find.byKey(ValueKey('shop-spotlight-$id'));
    final next = find.byKey(const Key('shop-next'));

    testWidgets('changes with arrows, a swipe and the thumbs', (tester) async {
      await pump(tester, 'spotlight');
      expect(shown('tee'), findsOneWidget);
      expect(find.text('1 / 6'), findsOneWidget);
      await tap(tester, next);
      expect(shown('runner'), findsOneWidget);
      await tester.fling(
        find.byKey(const Key('shop-stage')),
        const Offset(-200, 0),
        900,
      );
      await tester.pumpAndSettle();
      expect(shown('watch'), findsOneWidget);
      expect(opened, isEmpty, reason: 'a swipe is not a tap');
      await tap(tester, find.byKey(const ValueKey('shop-thumb-tee')));
      expect(shown('tee'), findsOneWidget);
      await tap(tester, find.byKey(const Key('shop-previous')));
      expect(shown('jacket'), findsOneWidget);
      await tap(tester, shown('jacket'));
      expect(opened, ['jacket']);
    });

    testWidgets('keeps the object on the stage when the order changes', (
      tester,
    ) async {
      await pump(tester, 'spotlight');
      await tap(tester, next);
      await pump(tester, 'spotlight', products: _stock.reversed.toList());
      expect(shown('runner'), findsOneWidget);
      expect(find.text('5 / 6'), findsOneWidget);
      await pump(tester, 'spotlight', products: [_stock.first]);
      expect(shown('tee'), findsOneWidget);
      expect(next, findsNothing);
    });

    testWidgets('reaches every product of a large shop', (tester) async {
      await pump(
        tester,
        'spotlight',
        products: [for (var i = 0; i < 40; i++) _product('p$i', 'Item $i')],
      );
      for (var i = 1; i < 40; i++) {
        await tap(tester, next);
        expect(shown('p$i'), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey('shop-thumb-p39')).hitTestable(),
        findsOneWidget,
      );
      await tap(tester, next);
      expect(find.text('1 / 40'), findsOneWidget);
    });

    testWidgets('cross-fades, and only swaps under reduced motion', (
      tester,
    ) async {
      Duration fade() => tester
          .widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
          .duration;
      await pump(tester, 'spotlight');
      expect(fade(), greaterThan(Duration.zero));
      await pump(tester, 'spotlight', still: true);
      expect(fade(), Duration.zero);
      await tester.tap(next);
      await tester.pump();
      await tester.pump();
      expect(shown('tee'), findsNothing);
      expect(shown('runner'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  group('boutique', () {
    testWidgets(
      'unpictured pieces keep their order and open from compact rows',
      (tester) async {
        await pump(tester, 'boutique', products: _stock);
        for (final p in _stock) {
          expect(tester.getSize(item(p.id)).height, inInclusiveRange(48, 150));
        }
        await pump(
          tester,
          'boutique',
          products: [_stock.first, _pictured[1], _stock[2]],
        );
        expect(top(tester, 'tee'), lessThan(top(tester, 'runner')));
        expect(top(tester, 'runner'), lessThan(top(tester, 'watch')));
        expect(tester.getSize(item('runner')).height, greaterThan(150));
        await tester.tap(item('tee'));
        await tester.pumpAndSettle();
        expect(opened, ['tee']);
      },
    );

    testWidgets('opens a piece from its price tag', (tester) async {
      await pump(tester, 'boutique', products: _pictured);
      // The press surface lies over the tag, so press where the tag is.
      final tag = find.descendant(
        of: item('watch'),
        matching: find.text(StorePrice.of(_stock[2]).label()),
      );
      await tester.tapAt(tester.getCenter(tag));
      await tester.pumpAndSettle();
      expect(opened, ['watch']);
    });

    testWidgets('mirrors the second board and stacks for large text', (
      tester,
    ) async {
      double left(String id) => tester.getTopLeft(item(id)).dx;
      await pump(tester, 'boutique', products: _pictured);
      expect(left('tee'), lessThan(left('runner')));
      expect(left('bag'), greaterThan(left('denim')));
      expect(
        tester.getSize(item('tee')).height,
        greaterThan(tester.getSize(item('runner')).height),
      );

      await pump(tester, 'boutique', products: _pictured, textScale: 2);
      expect(left('tee'), left('runner'));
      expect(top(tester, 'runner'), greaterThan(top(tester, 'tee')));
    });
  });

  group('detail styling', () {
    final teePrice = StorePrice.of(_stock.first).label();
    final photos = find.byType(AzamanNetworkImage);

    /// The one product of the shop, so its price is the only one shown.
    Future<void> pumpTee(
      WidgetTester tester,
      String template,
      Map<String, dynamic> styling, {
      bool pictured = true,
    }) => pump(
      tester,
      template,
      products: [pictured ? _pictured.first : _stock.first],
      styling: styling,
    );

    for (final template in _templates) {
      testWidgets('$template keeps the whole product in frame', (tester) async {
        await pumpTee(tester, template, _style(photo: 'whole'));
        expect(photos, findsWidgets);
        for (final image in tester.widgetList<AzamanNetworkImage>(photos)) {
          expect(image.fit, BoxFit.contain);
        }
        if (template == 'lookbook') {
          expect(
            tester.getTopLeft(find.text(teePrice).first).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(photos.first).dy),
          );
        }
      });

      testWidgets('$template fits every style, and prints a price once', (
        tester,
      ) async {
        for (final styling in _stylesOf(template)) {
          await pump(
            tester,
            template,
            width: 320,
            height: 6000,
            textScale: 2,
            styling: styling,
            patch: {'heading': 'Everything we made for the long dry season'},
            products: [
              _product(
                'long',
                'Hand-finished reversible linen overshirt with pockets',
                ghs: '123456.00',
                description: 'A long line about the cloth and the cut. ' * 4,
                more: {
                  'stockState': 'LOW',
                  'stockLeft': 2,
                  'imageUrls': ['art:goods:fashion:1'],
                },
              ),
              ..._pictured,
            ],
          );
          expect(tester.takeException(), isNull, reason: '320 $styling');
          for (final width in [390.0, 1024.0]) {
            await pump(
              tester,
              template,
              width: width,
              height: 6000,
              styling: styling,
              products: _pictured,
              brightness: Brightness.dark,
            );
            expect(tester.takeException(), isNull, reason: '$width $styling');
          }
          for (final pictured in [true, false]) {
            await pumpTee(tester, template, styling, pictured: pictured);
            expect(
              find.textContaining(teePrice),
              findsOneWidget,
              reason: 'pictured $pictured $styling',
            );
          }
        }
      });

      testWidgets('$template says sold out and no price in every style', (
        tester,
      ) async {
        for (final styling in _stylesOf(template)) {
          opened.clear();
          await pump(
            tester,
            template,
            styling: styling,
            products: [
              _product(
                'bag',
                'Quilted bag',
                ghs: null,
                soldOut: true,
                more: {
                  'imageUrls': ['art:goods:fashion:5'],
                },
              ),
            ],
          );
          expect(
            find.textContaining(StorePrice.unavailable),
            findsOneWidget,
            reason: '$styling',
          );
          expect(find.textContaining('Sold out'), findsOneWidget);
          expect(find.textContaining('0.00'), findsNothing);
          await tap(tester, leading(template, 'bag'));
          expect(opened, ['bag'], reason: '$styling');
        }
      });

      testWidgets(
        '$template closes up without photos and stays easy to press',
        (tester) async {
          await pump(
            tester,
            template,
            products: _pictured,
            styling: _style(price: 'below'),
          );
          expect(photos, findsWidgets);
          final full = tester.getSize(find.byType(ShopPresentation)).height;
          for (final price in ['aligned', 'below']) {
            await pump(
              tester,
              template,
              products: _pictured,
              styling: _style(price: price, photo: 'hidden'),
            );
            expect(photos, findsNothing);
            expect(
              tester.getSize(find.byType(ShopPresentation)).height,
              lessThan(full),
            );
            for (final well in find.byType(InkWell).evaluate()) {
              final size = well.size!;
              expect(
                math.min(size.width, size.height),
                greaterThanOrEqualTo(48),
              );
            }
          }
        },
      );

      testWidgets('$template sets its heading in the chosen face', (
        tester,
      ) async {
        TextStyle face() =>
            tester.widget<Text>(find.text(_defaultHeading[template]!)).style!;
        await pump(tester, template, styling: _style(heading: 'editorial'));
        expect(face().fontFamily, 'Georgia');
        await pump(tester, template, styling: _style(heading: 'bold'));
        expect(face().fontFamily, 'Inter');
        expect(face().fontWeight, FontWeight.w900);
        await pump(tester, template, styling: _style(heading: 'clean'));
        expect(face().fontWeight, FontWeight.w600);
      });

      testWidgets('$template labels by category, by number or not at all', (
        tester,
      ) async {
        Future<void> show(String label) =>
            pumpTee(tester, template, _style(label: label));
        await show('category');
        expect(find.text('Clothing'), findsOneWidget);
        await show('numbered');
        expect(find.text('01'), findsOneWidget);
        await show('plain');
        expect(find.text('Clothing'), findsNothing);
        expect(find.text('01'), findsNothing);

        // Nothing is invented for a product without a category.
        await pump(
          tester,
          template,
          products: [_product('odd', 'Odd piece', category: null)],
          styling: _style(label: 'category'),
        );
        expect(find.text('Other'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final template in _pricesOnPhoto) {
      testWidgets('$template puts the price on the photo only when it can '
          'be read there', (tester) async {
        for (final price in ['tag', 'overlay']) {
          final styling = _style(price: price);
          await pumpTee(tester, template, styling);
          expect(
            tester
                .getRect(photos.first)
                .contains(tester.getCenter(find.text(teePrice))),
            isTrue,
            reason: 'on the photo: $price',
          );
          expect(
            tester.getTopLeft(find.text('Studio tee')).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(photos.first).dy),
            reason: 'the name stays off the photo',
          );

          // No photo: the price is printed after the name.
          await pumpTee(tester, template, styling, pictured: false);
          expect(
            tester.getTopLeft(find.text(teePrice)).dy,
            greaterThan(tester.getTopLeft(find.text('Studio tee')).dy),
          );
        }
      });
    }

    testWidgets('a card too small for its text size keeps the price off the '
        'photo', (tester) async {
      Finder inRail(Type type) =>
          find.descendant(of: item('runner'), matching: find.byType(type));
      final price = find.descendant(
        of: item('runner'),
        matching: find.text(StorePrice.of(_stock[1]).label()),
      );
      final styling = _style(price: 'tag');
      await pump(tester, 'lookbook', products: _pictured, styling: styling);
      expect(
        tester.getCenter(price).dy,
        lessThan(tester.getBottomLeft(inRail(AzamanNetworkImage)).dy),
      );
      await pump(
        tester,
        'lookbook',
        products: _pictured,
        styling: styling,
        width: 320,
        textScale: 2,
      );
      expect(
        tester.getTopLeft(price).dy,
        greaterThan(tester.getBottomLeft(inRail(AzamanNetworkImage)).dy),
      );
    });

    testWidgets('aligned prices end at one edge, below comes last', (
      tester,
    ) async {
      Rect price(int i) => tester.getRect(
        find.descendant(
          of: item(_stock[i].id),
          matching: find.text(StorePrice.of(_stock[i]).label()),
        ),
      );
      await pump(tester, 'catalogue', styling: _style());
      expect(price(0).right, closeTo(price(1).right, 0.01));
      expect(price(0).right, closeTo(price(3).right, 0.01));

      await pump(tester, 'catalogue', styling: _style(price: 'below'));
      final description = tester.getRect(find.text('Relaxed cotton, S to XL'));
      expect(price(0).top, greaterThanOrEqualTo(description.bottom));
      expect(price(0).left, closeTo(description.left, 0.01));
    });

    testWidgets('a product keeps its number when sorted or filtered', (
      tester,
    ) async {
      final styling = _style(label: 'numbered');
      Finder number(String id, String text) =>
          find.descendant(of: item(id), matching: find.text(text));
      await pump(tester, 'catalogue', styling: styling);
      expect(find.text('006'), findsNothing, reason: 'one number, not two');
      await tap(tester, find.byKey(const Key('shop-sort-price')));
      expect(number('jacket', '06'), findsOneWidget);

      await pump(tester, 'drop', styling: styling);
      expect(find.text('NO. 05'), findsNothing);
      await tap(tester, find.byKey(const Key('shop-drop-available')));
      expect(number('denim', '05'), findsOneWidget);
    });

    testWidgets('a product still speaks its price, stock and category', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final photo in ['original', 'hidden']) {
        await pump(
          tester,
          'boutique',
          products: _pictured,
          styling: _style(price: 'below', label: 'category', photo: photo),
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'^Denim jacket, .*80\.00.*, Only 2 left, Clothing'),
          ),
          findsOneWidget,
        );
      }
      handle.dispose();
    });

    testWidgets('spotlight without photos is still walked by number', (
      tester,
    ) async {
      await pump(
        tester,
        'spotlight',
        products: _pictured,
        styling: _style(photo: 'hidden'),
      );
      await tap(tester, find.byKey(const ValueKey('shop-thumb-watch')));
      expect(find.text('3 / 6'), findsOneWidget);
      await tap(tester, find.byKey(const Key('shop-next')));
      expect(find.text('4 / 6'), findsOneWidget);
      await tap(tester, find.byKey(const Key('shop-spotlight-open')));
      expect(opened, ['bag']);
    });
  });

  group('capture', () {
    Future<void> loadFonts() async {
      await loadGoldenFonts();
      for (final (family, path) in const [
        (
          'packages/hugeicons_pro/HugeIconsStroke',
          'test/goldens/fonts/hugeicons-stroke.ttf',
        ),
        // Stands in for the serif of the phone.
        ('serif', 'C:/Windows/Fonts/georgia.ttf'),
        ('Georgia', 'C:/Windows/Fonts/georgia.ttf'),
      ]) {
        final file = File(path);
        if (!file.existsSync()) continue;
        final bytes = await file.readAsBytes();
        final loader = FontLoader(family)
          ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
    }

    const palettes = ['forest', 'ink', 'clay', 'ocean', 'plum', 'brand'];

    /// `<template>_<light|dark>` as before; styled shots add their style.
    void capture(
      String template, {
      String? name,
      Map<String, dynamic>? style,
      List<BusinessProduct>? products,
    }) {
      for (final dark in [false, true]) {
        final shot = [
          template,
          if (name != null) 'styled_$name',
          dark ? 'dark' : 'light',
        ].join('_');
        testWidgets(shot, (tester) async {
          tester.view
            ..physicalSize = const Size(390, 1100) * 2
            ..devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.runAsync(loadFonts);
          await tester.pumpWidget(
            ProviderScope(
              child: RepaintBoundary(
                key: const Key('capture-root'),
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: ThemeData(
                    brightness: dark ? Brightness.dark : Brightness.light,
                    fontFamily: kGoldenFontFamily,
                  ),
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: ShopPresentation(
                        presentation: _design(template, {
                          'palette': palettes[_templates.indexOf(template)],
                        }, style),
                        products: products ?? _pictured,
                        onOpen: (_) {},
                        brand: const Color(0xFF6A4A1E),
                        storeName: 'Osu Objects',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('capture-root')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File('.screenshots/templates/$shot.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }, skip: !_capture);
      }
    }

    _templates.forEach(capture);
    capture('boutique', name: 'no_photos', products: _stock);
    capture(
      'boutique',
      name: 'mixed',
      products: [_stock.first, _pictured[1], _pictured[2], _stock[3]],
    );

    for (final (template, name, style) in [
      (
        'lookbook',
        'tag',
        _style(price: 'tag', heading: 'editorial', label: 'category'),
      ),
      (
        'lookbook',
        'hidden',
        _style(price: 'below', heading: 'bold', photo: 'hidden'),
      ),
      ('aisles', 'aligned', _style(label: 'numbered')),
      (
        'aisles',
        'soft',
        _style(price: 'below', heading: 'editorial', photo: 'soft'),
      ),
      (
        'drop',
        'overlay',
        _style(price: 'overlay', heading: 'bold', label: 'numbered'),
      ),
      ('drop', 'hidden', _style(label: 'category', photo: 'hidden')),
      (
        'catalogue',
        'soft',
        _style(price: 'below', label: 'category', photo: 'soft'),
      ),
      (
        'catalogue',
        'hidden',
        _style(heading: 'editorial', label: 'numbered', photo: 'hidden'),
      ),
      (
        'spotlight',
        'tag',
        _style(price: 'tag', heading: 'editorial', photo: 'soft'),
      ),
      ('spotlight', 'hidden', _style(label: 'category', photo: 'hidden')),
      (
        'boutique',
        'overlay',
        _style(price: 'overlay', label: 'category', photo: 'soft'),
      ),
      (
        'boutique',
        'hidden',
        _style(price: 'below', heading: 'bold', photo: 'hidden'),
      ),
    ]) {
      capture(template, name: name, style: style);
    }
  });
}
