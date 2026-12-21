import 'package:azaman/models/product_options.dart';
import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'body ranges require every supplied point and include the endpoints',
    () {
      final chart = parseProductOptions([
        {
          'name': 'M',
          'bodySize': {
            'kind': 'shirts',
            'mm': {
              'chest': [905, 990],
              'waist': [760, 810],
            },
          },
        },
      ], null).single.options.single.bodySize!;
      expect(
        compareBodySize(chart, {'Bust or chest': 905, 'Waist': 810}),
        startsWith('Within'),
      );
      expect(
        compareBodySize(chart, {'Bust or chest': 905}),
        contains('Still needed'),
      );
      expect(
        compareBodySize(chart, {'Bust or chest': 1000, 'Waist': 800}),
        contains('Outside'),
      );
      expect(
        BodySizeRange.parse({
          'kind': 'shoes',
          'mm': {
            'chest': [12, 25],
          },
        }),
        isNull,
      );
      expect(
        BodySizeRange.parse({
          'kind': 'shoes',
          'mm': {
            'length': [260, 240],
          },
        }),
        isNull,
      );
    },
  );
  test('sizing is specific to supported product categories', () {
    expect(fitCategoryFor('Trousers'), FitCategory.trousers);
    expect(fitCategoryFor('FOOTWEAR'), FitCategory.shoes);
    expect(fitCategoryFor('TV'), isNull);
    expect(fitCategoryFor('RETAIL'), isNull);
  });
  test('measurements are optional and accept local decimal separators', () {
    for (final raw in ['', ' 78,5 ', '97.25', '106']) {
      expect(measurementError(raw), isNull);
    }
    for (final raw in ['0', '-2', 'NaN', '5ft', '1e2', '3..2']) {
      expect(measurementError(raw), isNotNull);
    }
  });

  testWidgets('session notes can be saved, reopened and cleared', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showShopFitNotes(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Open');
    expect(find.textContaining('For this session only'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '92.5');
    await tap('Inches');
    expect(find.text('36.42'), findsOneWidget);
    await tap('Shoes');
    expect(find.text('92.5'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '10');
    await tap('cm');
    expect(find.text('25.4'), findsOneWidget);
    await tap('Right foot');
    await tester.enterText(find.byType(TextField).first, '26');
    await tester.pump();
    expect(find.text('Longer foot: 26.00 cm'), findsOneWidget);
    await tap('Save sizes');
    await tap('Open');
    expect(find.text('92.5'), findsOneWidget);
    await tap('Shoes');
    expect(find.text('25.4'), findsOneWidget);
    await tap('Clear all sizes');
    await tap('Open');
    expect(find.text('92.5'), findsNothing);
  });
}
