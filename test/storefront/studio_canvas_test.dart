import 'dart:convert';

import 'package:azaman/storefront/models/store_presentation.dart';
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

Map<String, dynamic> split({bool eat = false}) {
  final data = message(eat: eat, components: true);
  data['experience']['components']['header'] = 'split';
  return data;
}

Map<String, dynamic> completeDraft(bool eat, int revision) {
  final data = message(eat: eat, components: true);
  data['revision'] = revision;
  data['experience'] = <String, dynamic>{
    ...(data['experience'] as Map<String, dynamic>),
    'styling': {
      'version': 1,
      'price': 'below',
      'heading': 'clean',
      'label': 'plain',
      'photo': 'original',
    },
    'sections': <String, dynamic>{
      'version': 1,
      'flow': 'rail',
      'price': 'below',
      'paper': null,
      'accent': null,
      'blocks': StoreSections.base,
      'forms': {'corners': 'soft'},
    },
  };
  return data;
}

void main() {
  test('a location is optional plain text for a split header only', () {
    for (final raw in [
      null,
      '  ',
      'x' * 121,
      'x\nshop',
      '\u2028',
      '\u0085',
      {'name': 'location'},
    ]) {
      final data = split()..['branchLabel'] = raw;
      expect(
        () => StudioDraft.read(jsonEncode(data), 'local', 0),
        throwsFormatException,
      );
    }
    final other = message(components: true)..['branchLabel'] = 'Osu';
    expect(
      () => StudioDraft.read(jsonEncode(other), 'local', 0),
      throwsFormatException,
    );
  });

  for (final eat in [true, false]) {
    final store = eat ? 'Eat' : 'Shop';
    for (final (part, field, value) in <(String, String, Object)>[
      ('presentation', 'version', 2),
      ('styling', 'version', 2),
      ('components', 'version', 2),
      ('sections', 'version', 2),
      ('sections', 'futureSetting', true),
      ('sections', 'forms', {'corners': 'future'}),
    ]) {
      test('$store isolates unsupported $part.$field in a publication', () {
        final data = completeDraft(eat, 2);
        final experience = data['experience'] as Map<String, dynamic>;
        experience[part][field] = value;
        expect(
          () => StudioDraft.read(jsonEncode(data), 'local', 1),
          throwsFormatException,
        );

        // A customer can still use every independent part of a saved design.
        final published = StorePresentation.fromExperience(
          experience,
          data['category'],
        );
        if (part == 'presentation') {
          expect(published, isNull);
          return;
        }
        expect(published!.template, eat ? 'counter' : 'catalogue');
        expect(published.styling?.price, part == 'styling' ? null : 'below');
        if (part == 'components') {
          expect(published.components, isNull);
        } else {
          expect(published.components!['cards'], 'rows');
          final sections = published.components!.sections;
          if (part == 'sections') {
            expect(sections, isNull);
          } else {
            expect(sections!.forms['corners'], 'soft');
          }
        }
      });
    }

    testWidgets('$store paints a corrected revision after a rejected edit', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> paint(StudioDraft draft) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: StudioCanvas(draft: draft)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final first = StudioDraft.read(
        jsonEncode(completeDraft(eat, 1)),
        'local',
        0,
      )!;
      await paint(first);
      expect(first.presentation.components!.sections!.forms['corners'], 'soft');
      final invalid = completeDraft(eat, 2);
      invalid['experience']['sections']['forms']['corners'] = 'future';
      expect(
        () => StudioDraft.read(jsonEncode(invalid), 'local', first.revision),
        throwsFormatException,
      );
      final fixed = completeDraft(eat, 3);
      fixed['experience']['sections']['forms']['corners'] = 'round';
      final next = StudioDraft.read(
        jsonEncode(fixed),
        'local',
        first.revision,
      )!;
      expect(next.revision, 3);
      expect(next.presentation.components!.sections!.forms['corners'], 'round');
      expect(next.products.single.priceGhs, first.products.single.priceGhs);
      await paint(next);
      expect(
        find.byType(eat ? EatPresentation : ShopPresentation),
        findsOneWidget,
      );
      expect(find.byKey(const Key('component-item-first')), findsOneWidget);
      expect(find.text('Coffee'), findsOneWidget);
    });

    testWidgets(
      'split header keeps and removes the live branch for ${eat ? "Eat" : "Shop"}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        for (final label in ['  Osu  ', 'East Legon', null]) {
          final data = split(eat: eat);
          if (label != null) data['branchLabel'] = label;
          final draft = StudioDraft.read(jsonEncode(data), 'local', 0)!;
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(home: StudioCanvas(draft: draft)),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(const Key('components-header')),
              matching: find.text(label?.trim() ?? (eat ? 'Menu' : 'Shop')),
            ),
            findsOneWidget,
          );
          if (label == null) {
            expect(find.text('Osu'), findsNothing);
            expect(find.text('East Legon'), findsNothing);
          }
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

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
