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
  test('arm, shoulder and thigh ranges match only in suitable categories', () {
    final shirt = BodySizeRange.parse({
      'kind': 'shirts',
      'mm': {
        'chest': [905, 990],
        'shoulder': [400, 440],
        'arm': [580, 620],
        'upperArm': [280, 330],
      },
    })!;
    final measures = {
      'Bust or chest': 950,
      'Shoulder breadth': 400,
      'Arm length': 620,
      'Upper arm': 300,
    };
    expect(compareBodySize(shirt, measures), startsWith('Within'));
    expect(
      compareBodySize(shirt, {...measures, 'Arm length': 621}),
      'Outside range for Arm length',
    );
    expect(
      compareBodySize(shirt, {'Bust or chest': 950}),
      'Still needed \u00b7 Shoulder breadth, Arm length, Upper arm',
    );
    final trousers = BodySizeRange.parse({
      'kind': 'trousers',
      'mm': {
        'thigh': [540, 590],
      },
    })!;
    expect(compareBodySize(trousers, {'Thigh': 540}), startsWith('Within'));
    expect(compareBodySize(trousers, {'Thigh': 539}), contains('Outside'));
    for (final (kind, point) in [
      ('shirts', 'thigh'),
      ('dresses', 'thigh'),
      ('trousers', 'arm'),
      ('shoes', 'upperArm'),
    ]) {
      expect(
        BodySizeRange.parse({
          'kind': kind,
          'mm': {
            point: [300, 400],
          },
        }),
        isNull,
      );
    }
    // A chart saved before these points existed never asks for them.
    final older = BodySizeRange.parse({
      'kind': 'dresses',
      'mm': {
        'hips': [950, 1010],
      },
    })!;
    expect(compareBodySize(older, {'Hips': 1000}), startsWith('Within'));
  });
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

  testWidgets('arm length is kept with the private notes', (tester) async {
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
    await tap('Arm length');
    expect(
      find.textContaining('over the elbow, to your wrist'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField).first, '60.5');
    await tester.pump();
    await tap('Save sizes');
    await tap('Open');
    expect(find.text('60.5'), findsNothing);
    await tap('Arm length');
    expect(find.text('60.5'), findsOneWidget);
    await tap('Trousers');
    expect(find.text('Arm length'), findsNothing);
    await tap('Thigh');
    expect(find.textContaining('fullest part of your thigh'), findsOneWidget);
  });

  testWidgets('Rotating and choosing a shape never replaces measurements', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Open');
    await tester.enterText(find.byType(TextField).first, '96.4');
    await tap('Balanced');
    await tap('Curved');
    await tap('Side');
    final profile = find.byKey(const Key('seat-profile'));
    await tester.ensureVisible(profile);
    await tester.drag(profile, const Offset(80, 0));
    await tester.pumpAndSettle();
    final projection = tester.widget<Slider>(profile).value;
    expect(projection, greaterThan(0));
    await tap('Full body');
    final turn = find.byKey(const Key('fit-turn'));
    await tester.ensureVisible(turn);
    await tester.pumpAndSettle();
    expect(turn.hitTestable(), findsOneWidget);
    await tester.drag(turn, const Offset(60, 0));
    await tester.pumpAndSettle();
    await tap('Save sizes');
    await tap('Open');
    expect(find.text('Curved'), findsOneWidget);
    expect(find.text('96.4'), findsOneWidget);
    await tap('Side profile');
    expect(tester.widget<Slider>(profile).value, projection);
    await tap('Reset profile');
    expect(tester.widget<Slider>(profile).value, 0);
    expect(find.text('96.4'), findsOneWidget);
    await tap('Waist');
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      isEmpty,
    );
    await tap('Shoes');
    expect(find.text('Model shape'), findsNothing);
    expect(find.byKey(const Key('fit-figure')), findsOneWidget);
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
