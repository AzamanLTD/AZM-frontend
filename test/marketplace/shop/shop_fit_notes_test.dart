import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
    await tester.enterText(find.byType(TextFormField).first, '92,5');
    await tap('Save notes');
    await tap('Open');
    expect(find.text('92,5'), findsOneWidget);
    await tap('Clear all notes');
    await tap('Open');
    expect(find.text('92,5'), findsNothing);
  });
}
