import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/widgets/store_detail_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const style = {
    'version': 1,
    'price': 'tag',
    'heading': 'bold',
    'label': 'numbered',
    'photo': 'soft',
  };
  StorePresentation? read(String category, String template, Object? styling) =>
      StorefrontRenderResponse.fromJson({
        'business': {'category': category},
        'experience': {
          'styling': styling,
          'presentation': {
            'version': 1,
            'template': template,
            'palette': 'ink',
            'heading': '',
            'selection': [],
            'media': 'portrait',
            'density': 'airy',
            'showDescription': true,
          },
        },
      }).presentation;
  for (final group in StorePresentation.templates.entries) {
    for (final template in group.value) {
      test(
        '$template accepts compatible styles and preserves layout on bad data',
        () {
          final standard = {...style, 'price': 'below', 'photo': 'original'};
          expect(read(group.key, template, standard)?.styling?.price, 'below');
          final taggable = const [
            'lookbook',
            'drop',
            'spotlight',
            'boutique',
            'dishbook',
            'cafe',
          ].contains(template);
          expect(read(group.key, template, style)?.styling != null, taggable);
          for (final invalid in [
            null,
            42,
            {},
            {...style, 'version': 2},
            {...style, 'photo': 'hidden'},
            {...standard, 'font': 'url'},
            {...standard, 'price': 'free'},
            {...standard, 'label': 42},
          ]) {
            final page = read(group.key, template, invalid);
            expect(page?.template, template);
            expect(page?.styling, isNull);
          }
        },
      );
    }
  }
  testWidgets('photo label, font and sequence survive large text', (
    tester,
  ) async {
    final styling = read('RETAIL', 'lookbook', style)!.styling;
    expect(
      storeHeading(const TextStyle(), styling).fontWeight,
      FontWeight.w900,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(
              width: 170,
              child: Column(
                children: [
                  storeLabel(
                    styling: styling,
                    category: 'Shirts',
                    index: 1,
                    ink: Colors.black,
                  ),
                  storePhoto(
                    styling: styling,
                    paper: Colors.white,
                    price: 'GH₵ 1,240.00',
                    child: const SizedBox(width: 170, height: 240),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('02'), findsOneWidget);
    expect(find.text('GH₵ 1,240.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
