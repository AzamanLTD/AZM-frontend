import 'dart:convert';

import 'package:azaman/storefront/studio_canvas.dart';
import 'package:azaman/storefront/widgets/component_store.dart';
import 'package:azaman/storefront/widgets/eat_presentation.dart';
import 'package:azaman/storefront/widgets/shop_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> message({bool eat = false, bool components = false}) => {
  'session': 'local',
  'revision': 2,
  'type': 'azaman.studio.render',
  'version': 1,
  'name': 'The market',
  'category': eat ? 'FOOD_BEVERAGE' : 'RETAIL',
  'experience': {
    'presentation': {
      'version': 1,
      'template': eat ? 'counter' : 'catalogue',
      'palette': 'ink',
      'heading': 'For you',
      'selection': [],
      'media': 'square',
      'density': 'compact',
      'showDescription': true,
    },
    if (components)
      'components': {
        'version': 1,
        'header': 'compact',
        'banner': 'none',
        'edge': 'round',
        'body': 'paper',
        'type': 'modern',
        'categories': 'chips',
        'icons': 'outline',
        'cards': 'rows',
        'action': 'circle',
      },
  },
  'products': [
    <String, dynamic>{
      'id': 'first',
      'name': 'Coffee',
      'priceGhs': '24.00',
      'catalogSectionId': 'drinks',
      'group': 'Drinks',
    },
  ],
};

void main() {
  test('draft revisions and product grouping follow the app contract', () {
    final raw = jsonEncode(message());
    expect(StudioDraft.read(raw, 'elsewhere', 0), isNull);
    expect(StudioDraft.read(raw, 'local', 2), isNull);
    final shop = StudioDraft.read(raw, 'local', 1)!;
    expect(shop.groups, {'drinks': 'Drinks'});
    expect(shop.brand, isNull);
    expect(shop.products.single.priceGhs, isNotNull);
    final menu = StudioDraft.read(jsonEncode(message(eat: true)), 'local', 0)!;
    expect(menu.groups, {'first': 'Drinks'});
  });

  test('reject unsupported versions, draft errors and external URLs', () {
    for (final data in [
      message()..['version'] = 5,
      message()..['category'] = 'FUEL',
      message()..['experience']['components'] = {'version': 2},
      message()..['products'][0]['imageUrls'] = ['https://example.com/test'],
      message()..['products'] = [],
    ]) {
      expect(
        () => StudioDraft.read(jsonEncode(data), 'local', 0),
        throwsFormatException,
      );
    }
  });

  for (final eat in [true, false]) {
    testWidgets('renders ${eat ? "Eat" : "Shop"} and applies component edits', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final components in [false, true]) {
        final data = message(eat: eat, components: components);
        final draft = StudioDraft.read(jsonEncode(data), 'local', 0)!;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: StudioCanvas(draft: draft)),
          ),
        );
        await tester.pump();
        expect(
          find.byType(eat ? EatPresentation : ShopPresentation),
          findsOneWidget,
        );
        expect(
          find.byType(ComponentStore),
          components ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}
