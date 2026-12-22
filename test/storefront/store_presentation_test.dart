import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const base = <String, dynamic>{
    'version': 1,
    'template': 'lookbook',
    'heading': 'New arrivals',
    'selection': ['b', 'gone', 'a'],
    'palette': 'ink',
    'media': 'portrait',
    'density': 'airy',
    'showDescription': true,
  };
  StorePresentation? read(
    Map<String, dynamic> patch, [
    String category = 'RETAIL',
  ]) => StorefrontRenderResponse.fromJson({
    'business': {'category': category},
    'experience': {
      'presentation': {...base, ...patch},
    },
  }).presentation;
  for (final group in StorePresentation.templates.entries) {
    for (final key in group.value) {
      test('public render accepts $key only for ${group.key}', () {
        expect(read({'template': key}, group.key)?.template, key);
        for (final foreign in StorePresentation.templates.keys.where(
          (e) => e != group.key,
        )) {
          expect(read({'template': key}, foreign), isNull);
        }
      });
    }
  }
  test(
    'live catalogue controls the price, availability and remaining order',
    () {
      final p = read({})!;
      final items = [
        (id: 'c', price: 8),
        (id: 'a', price: 12),
        (id: 'b', price: 27),
        (id: 'd', price: 9),
      ];
      expect(p.ordered(items, (x) => x.id), [
        items[2],
        items[1],
        items[0],
        items[3],
      ]);
      expect(p.ordered(items.skip(3), (x) => x.id), [items.last]);
      expect(() => p.selection.add('b'), throwsUnsupportedError);
    },
  );
  test('invalid presentations fall back without discarding the storefront', () {
    expect(StorefrontRenderResponse.fromJson({}).presentation, isNull);
    for (final patch in <Map<String, dynamic>>[
      {'template': 'custom'},
      {'version': 2},
      {'heading': 'a\nb'},
      {'heading': '\u202e'},
      {'heading': 'x' * 61},
      {
        'selection': ['a', 'a'],
      },
      {
        'selection': ['../'],
      },
      {
        'selection': [7],
      },
      {'selection': List.generate(13, (i) => '$i')},
      {'media': 'bad'},
      {'density': 'bad'},
      {'palette': 'red'},
      {'showDescription': 1},
      {'price': 0},
    ]) {
      expect(read(patch), isNull, reason: patch.keys.first);
    }
  });
}
