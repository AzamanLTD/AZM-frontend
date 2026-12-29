import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/widgets/eat_presentation.dart';
import 'package:azaman/storefront/widgets/shop_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../goldens/golden_harness.dart';

const presets = [
  [2, 3, 1, 1, 1, 1, 0, 1, 2],
  [1, 2, 2, 2, 2, 0, 1, 0, 1],
  [0, 1, 0, 0, 0, 2, 2, 2, 0],
  [1, 2, 1, 0, 2, 0, 0, 1, 0],
  [0, 3, 0, 2, 0, 2, 2, 2, 2],
];
Map<String, dynamic> settings(List<int> picks) {
  final fields = StoreComponents.choices.entries.toList();
  return {
    'version': 1,
    for (int i = 0; i < fields.length; i++)
      fields[i].key: fields[i].value[picks[i]],
  };
}

Future<void> board(
  WidgetTester t,
  List<int> picks,
  List<String> taps, {
  bool eat = true,
  double scale = 1,
  Map<String, dynamic>? sections,
  Map<String, dynamic>? experience,
}) async {
  final design = StorePresentation.fromExperience(
    experience ??
        {
          'presentation': {
            'version': 1,
            'template': eat ? 'counter' : 'lookbook',
            'palette': 'brand',
            'density': 'airy',
            'media': 'square',
            'heading': eat ? 'Fresh off the grill' : 'Off duty',
            'showDescription': true,
            'selection': ['p0'],
          },
          'components': settings(picks),
          if (sections != null) 'sections': sections,
        },
    eat ? 'FOOD_BEVERAGE' : 'RETAIL',
  )!;
  final items = [
    for (int i = 0; i < 4; i++)
      BusinessProduct.fromJson({
        'id': 'p$i',
        'name': (eat
            ? ['Pepper burger', 'Rice bowl', 'Citrus cooler', 'Hidden']
            : ['Crew tee', 'Cotton tee', 'Trousers', 'Hidden'])[i],
        'businessProfileId': 'shop',
        'priceGhs': '48.00',
        if (i == 0) 'calorieCount': 360,
        'soldOut': i == 2,
        'isActive': i != 3,
        'category': eat
            ? ['Grill', 'Lunch', 'Drinks', 'Other'][i]
            : ['Tops', 'Basics', 'Bottoms', 'Other'][i],
        'imageUrls': [
          eat
              ? 'art:dish:${['burger', 'rice', 'drink', 'bowl'][i]}'
              : 'art:goods:fashion:${[1, 2, 4, 5][i]}',
        ],
      }),
  ];
  void open(BusinessProduct item) => taps.add(item.id);
  void cart() => taps.add('cart');
  await t.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: eat
                  ? EatPresentation(
                      presentation: design,
                      products: items,
                      brand: Colors.amber,
                      storeName: 'Palm & Pepper',
                      branch: 'Osu',
                      onOpen: open,
                      onCart: cart,
                      sections: const {
                        'p0': 'Grill',
                        'p1': 'Lunch',
                        'p2': 'Drinks',
                      },
                    )
                  : ShopPresentation(
                      presentation: design,
                      products: items,
                      brand: Colors.blue,
                      storeName: 'Forma',
                      onOpen: open,
                      onCart: cart,
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  for (final eat in [false, true]) {
    testWidgets(
      'product corners change only the shape, preserving layout and action for eat=$eat',
      (t) async {
        t.view
          ..physicalSize = const Size(390, 2000)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final taps = <String>[];
        Rect? original;
        for (final entry in <String, double>{
          'classic': eat ? 48 : 12,
          'soft': 12,
          'square': 4,
          'round': 48,
        }.entries) {
          await board(
            t,
            [...presets[0].take(8), eat ? 0 : 2],
            taps,
            eat: eat,
            sections: {
              'version': 1,
              'flow': 'rail',
              'price': 'below',
              'paper': null,
              'accent': null,
              'forms': {'corners': entry.key},
              'blocks': StoreSections.base,
            },
          );
          final chip = find.byKey(const ValueKey('product-action-p0')).first;
          final box = t.widget<Container>(chip).decoration! as BoxDecoration;
          expect(box.borderRadius, BorderRadius.circular(entry.value));
          original ??= t.getRect(chip);
          expect(t.getRect(chip), original);
          await t.ensureVisible(chip);
          await t.tap(chip);
          await t.pumpAndSettle();
          expect(taps.last, 'p0');
        }
      },
    );
  }
  for (final form in ['swipeStack', 'swipeMosaic']) {
    testWidgets('Swipe and open the selected product in $form', (t) async {
      t.view
        ..physicalSize = const Size(320, 2000)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final taps = <String>[];
      await board(
        t,
        presets[0],
        taps,
        eat: form == 'swipeStack',
        sections: {
          'version': 1,
          'flow': 'rail',
          'price': 'below',
          'paper': null,
          'accent': null,
          'forms': {'card': form},
          'blocks': StoreSections.base,
        },
      );
      await t.pumpAndSettle();
      final banner = find.byKey(const Key('banner-p0'));
      expect(banner, findsOneWidget);
      await t.drag(banner, const Offset(-90, 0));
      await t.pumpAndSettle();
      final selected = find.descendant(
        of: banner,
        matching: find.text(form == 'swipeStack' ? 'Rice bowl' : 'Cotton tee'),
      );
      expect(selected, findsOneWidget);
      await t.tap(selected);
      await t.pumpAndSettle();
      expect(taps.last, 'p1');
      await t.tap(find.byTooltip('Next product'));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: banner, matching: find.text('Sold out')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }

  final exported = Platform.environment['STUDIO_EXPORT'];
  if (exported != null) {
    testWidgets('published Studio item banner opens its linked product', (
      t,
    ) async {
      final experience =
          jsonDecode(File('$exported.published').readAsStringSync())
              as Map<String, dynamic>;
      t.view
        ..physicalSize = const Size(390, 1800)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final taps = <String>[];
      await board(t, [], taps, eat: false, experience: experience);
      await t.pumpAndSettle();
      final published = StoreSections.read(experience['sections'])!;
      expect(published.forms['receipt'], 'ticket');
      expect(find.text('Weekend edit'), findsOneWidget);
      expect(published.categoryArt, hasLength(1));
      expect(find.byKey(const Key('card-alternating-0')), findsOneWidget);
      final feature = find.byKey(const Key('feature-feature-0'));
      expect(
        t.getTopLeft(feature).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('components-banner'))).dy),
      );
      expect(
        find.descendant(of: feature, matching: find.byType(Image)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('components-categories')),
          matching: find.byType(Wrap),
        ),
        findsOneWidget,
      );
      await t.tap(feature);
      expect(taps, ['p1']);
    });
  }

  for (final flow in ['rail', 'wrap', 'list', 'text', 'capsules']) {
    testWidgets('sections preserve catalogue actions in $flow', (t) async {
      t.view
        ..physicalSize = const Size(320, 2400)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final sections = <String, dynamic>{
        "version": 1,
        "flow": "wrap",
        "price": "ticket",
        "paper": "#fff9ed",
        "accent": "#d1f85c",
        "blocks": [
          {"kind": "categories", "id": "categories"},
          {
            "kind": "feature",
            "id": "f1",
            "productId": "p1",
            "fill": "#ffaed1",
            "sticker": "hamburger",
            "layers": [
              {
                "sticker": "fire",
                "x": 12,
                "y": 30,
                "size": 70,
                "rotation": -25,
                "opacity": 70,
                "blur": 2,
              },
            ],
            "x": 50,
            "y": 50,
            "size": 100,
            "opacity": 90,
            "blur": 1,
          },
          {"kind": "banner", "id": "banner"},
          {"kind": "products", "id": "products"},
        ],
      };
      sections['forms'] = {
        'card': flow == 'wrap' ? 'diner' : 'framed',
        'hero': flow == 'wrap' ? 'pair' : 'stories',
        'navigation': flow == 'text' ? 'strip' : 'dock',
        'masthead': flow == 'rail' ? 'poster' : 'rule',
      };
      sections['blocks'][1]['composition'] = flow == 'capsules'
          ? 'poster'
          : 'reverse';
      sections['flow'] = flow;
      sections['calories'] = true;
      sections['frame'] = 'round';
      sections['iconFill'] = '#143247';
      final taps = <String>[];
      await board(t, presets[0], taps, scale: 2, sections: sections);
      await t.pumpAndSettle();
      final feature = find.byKey(const Key('feature-f1'));
      expect(
        find.descendant(of: feature, matching: find.byType(ImageFiltered)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: feature, matching: find.byType(Image)),
        findsNWidgets(2),
      );
      expect(
        t.getTopLeft(feature).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('components-banner'))).dy),
      );
      expect(find.text('360 kcal'), findsOneWidget);
      expect(find.text('0 kcal'), findsNothing);
      if (flow == 'wrap') {
        expect(
          t.getTopLeft(find.text('All')).dx,
          lessThan(t.getTopLeft(find.text('Grill')).dx),
        );
      }
      if (flow == 'text') {
        expect(t.widget<Text>(find.text('All')).style!.color!.a, 1);
      }
      await t.tap(feature);
      expect(taps, ['p1']);
      expect(t.takeException(), isNull);
      sections['blocks'][1]['sticker'] = '../bad';
      expect(StoreSections.read(sections), isNull);
    });
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Bad components stay local to the override', () {
    final data = settings(presets.first);
    expect(StoreComponents.read(data, 'HOSPITALITY'), isNull);
    for (final key in data.keys) {
      expect(StoreComponents.read({...data, key: 'unknown'}, 'RETAIL'), isNull);
    }
  });
  for (int i = 0; i < presets.length; i++) {
    testWidgets('preset $i opens the right item and retains search and cart', (
      t,
    ) async {
      t.view
        ..physicalSize = const Size(390, 1500)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final taps = <String>[];
      await board(t, presets[i], taps, eat: i < 3);
      expect(find.text('Hidden'), findsNothing);
      expect(find.text('Sold out'), findsOneWidget);
      await t.tap(find.byKey(const Key('components-banner')));
      await t.tap(find.byTooltip('Open cart'));
      await t.tap(find.text(i < 3 ? 'Lunch' : 'Basics'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('component-item-p0')), findsNothing);
      await t.tap(find.byKey(const Key('component-item-p1')));
      expect(taps, ['p0', 'cart', 'p1']);
      await t.tap(find.byTooltip('Search products'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'not listed');
      await t.pump();
      expect(find.text('No matching items'), findsOneWidget);
    });
    testWidgets('preset $i reflows at double text size', (t) async {
      t.view
        ..physicalSize = const Size(320, 700)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await board(t, presets[i], [], eat: i < 3, scale: 2);
      expect(t.takeException(), isNull);
    });
  }
  final output = Platform.environment['COMPONENT_CAPTURE'];
  if (output != null) {
    testWidgets('export Studio samples from storefront widgets', (t) async {
      t.view
        ..physicalSize = const Size(390, 1700)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        await loadGoldenFonts();
        for (final family in ['DMSerifDisplay', 'Anton']) {
          final data = File(
            'assets/fonts/$family-Regular.ttf',
          ).readAsBytesSync();
          await (FontLoader(
            family,
          )..addFont(Future.value(ByteData.sublistView(data)))).load();
        }
        for (final face in ['Stroke', 'Solid']) {
          final data = File(
            'test/goldens/fonts/hugeicons-${face.toLowerCase()}.ttf',
          ).readAsBytesSync();
          await (FontLoader(
            'packages/hugeicons_pro/HugeIcons$face',
          )..addFont(Future.value(ByteData.sublistView(data)))).load();
        }
      });
      Future<void> save(String name, Rect rect, double ratio) async {
        await t.runAsync(() async {
          final img =
              await (t.binding.renderViews.first.debugLayer! as OffsetLayer)
                  .toImage(rect, pixelRatio: ratio);
          final file = File('$output/$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(
            (await img.toByteData(
              format: ui.ImageByteFormat.png,
            ))!.buffer.asUint8List(),
          );
          img.dispose();
        });
      }

      Rect box(String key) => t.getRect(find.byKey(Key('components-$key')));
      final extended = <String, dynamic>{
        'version': 1,
        'price': 'below',
        'flow': 'rail',
        'paper': null,
        'accent': null,
        'blocks': StoreSections.base,
      };
      for (final flow in ['rail', 'wrap', 'list', 'text', 'capsules']) {
        t.view.physicalSize = Size(flow == 'wrap' ? 240 : 390, 1700);
        await board(
          t,
          [0, 0, 0, 0, 0, 2, 0, 1, 0],
          [],
          sections: {...extended, 'flow': flow},
        );
        await save('flow-$flow', box('categories'), .75);
      }
      t.view.physicalSize = const Size(390, 1700);
      for (final part in ['masthead', 'navigation', 'hero']) {
        for (final option in StoreSections.choices[part]!) {
          await board(
            t,
            [0, 1, 1, 0, 0, 0, 0, 1, 0],
            [],
            sections: {
              ...extended,
              'forms': {part: option},
            },
          );
          await save(
            '$part-$option',
            box(part == 'hero' ? 'banner' : 'header'),
            .75,
          );
        }
      }
      for (final form in StoreSections.choices['card']!) {
        await board(
          t,
          [0, 0, 0, 0, 0, 0, 0, 1, 0],
          [],
          sections: {
            ...extended,
            'forms': {'card': form},
          },
        );
        await save('card-$form', box('cards'), .75);
      }
      for (final field in ['price', 'frame']) {
        for (final choice
            in field == 'price'
                ? ['below', 'above', 'ticket']
                : ['default', 'square', 'round']) {
          await board(
            t,
            [0, 0, 0, 0, 0, 0, 0, 1, 0],
            [],
            sections: {...extended, field: choice},
          );
          final item = t.getRect(find.byKey(const Key('component-item-p0')));
          await save(
            '$field-$choice',
            field == 'frame'
                ? Rect.fromLTWH(item.left, item.top, item.width, 152)
                : Rect.fromLTWH(
                    item.left,
                    item.top + 152,
                    item.width,
                    item.height - 152,
                  ),
            1,
          );
        }
      }

      for (int i = 0; i < 5; i++) {
        await board(t, presets[i], [], eat: i < 3);
        await save(
          'preset$i',
          Rect.fromLTWH(0, 0, 390, box('cards').bottom),
          1,
        );
      }
      for (int i = 0; i < 3; i++) {
        // Keep the icon pack and type constant when comparing headers.
        await board(t, [i, 0, 0, 0, 0, 0, 0, 0, 0], []);
        await save('h$i', box('header'), .6);
        await board(t, [i, i + 1, i, 0, i, i, i, i, i], []);
        for (final pair in [
          ('b', 'banner'),
          ('c', 'categories'),
          ('t', 'title'),
          ('p', 'cards'),
        ]) {
          final r = box(pair.$2);
          await save('${pair.$1}$i', switch (pair.$1) {
            'p' => Rect.fromLTWH(0, r.top, 390, 168),
            't' => Rect.fromLTWH(6, r.top, 102, r.height),
            _ => r,
          }, pair.$1 == 't' ? 1.5 : .6);
        }
        final h = box('header');
        await save('i$i', Rect.fromLTWH(332, h.top + 8, 48, 48), 1.5);
        await board(t, [0, 0, 0, 0, 0, 0, 0, 1, i], []);
        final first = t.getRect(find.byKey(const Key('component-item-p0')));
        await save(
          'a$i',
          Rect.fromLTWH(first.left, first.bottom - 43, first.width, 43),
          1,
        );
      }
    });
  }
}
