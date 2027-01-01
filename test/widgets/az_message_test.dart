// The one short message: readable, announced, and never gone too soon.

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

Future<void> _show(WidgetTester tester, SnackBar bar, AzamanTheme look) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeProvider.getThemeData(look),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(bar),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('View cart stays readable and keeps its original action', (
    tester,
  ) async {
    var opened = 0;
    final bar = azMessage(
      'Waakye added to your cart',
      persist: false,
      action: SnackBarAction(label: 'View cart', onPressed: () => opened++),
    );
    expect(bar.persist, isFalse);
    expect(bar.duration, kAzMessageStay);
    await _show(tester, bar, AzamanTheme.light);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('View cart'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('View cart'), findsNothing);
  });

  test('it stays at least four seconds', () {
    expect(azMessage('Copied').duration, kAzMessageStay);
    expect(
      azMessage('Copied', stay: const Duration(seconds: 1)).duration,
      kAzMessageStay,
    );
    expect(
      azMessage('Long', stay: const Duration(seconds: 9)).duration,
      const Duration(seconds: 9),
    );
  });

  for (final look in AzamanTheme.values) {
    for (final kind in AzMessageKind.values) {
      testWidgets('${look.name} ${kind.name} can be read', (tester) async {
        await _show(tester, azMessage('Could not save', kind: kind), look);
        final bar = ThemeProvider.getThemeData(look).snackBarTheme;
        final ground = bar.backgroundColor!;
        expect(
          _contrast(ground, bar.contentTextStyle!.color!),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(ground, bar.actionTextColor!),
          greaterThanOrEqualTo(4.5),
        );
        final icon = find.descendant(
          of: find.byType(AzMessageLine),
          matching: find.byType(Icon),
        );
        if (kind == AzMessageKind.plain) {
          expect(icon, findsNothing);
        } else {
          expect(
            _contrast(ground, tester.widget<Icon>(icon).color!),
            greaterThanOrEqualTo(4.5),
          );
        }
        expect(find.text('Could not save'), findsOneWidget);
      });
    }
  }
}
