// The one question box: both answers stay in reach on a small phone with large
// text, and each says what it does.

import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<bool?>> open(WidgetTester tester, {double text = 1}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answers = <bool?>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(text),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await AzamanConfirmSheet.show(
                  context,
                  title: 'Stop sharing receiving details?',
                  message:
                      'Friends will no longer see these details on open '
                      'records. Existing receipts and reviews stay available.',
                  confirmLabel: 'Stop sharing',
                  cancelLabel: 'Keep sharing',
                  confirmKey: const Key('yes'),
                  cancelKey: const Key('no'),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return answers;
  }

  for (final text in [1.0, 2.0]) {
    testWidgets('both answers can be tapped at ${text}x text', (tester) async {
      final answers = await open(tester, text: text);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('yes')).hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('no')).hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const Key('yes')));
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });
  }

  testWidgets('no is no, and a tap outside is no answer', (tester) async {
    final answers = await open(tester);
    await tester.tap(find.byKey(const Key('no')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(180, 20));
    await tester.pumpAndSettle();
    expect(answers, [false, null]);
  });
}
