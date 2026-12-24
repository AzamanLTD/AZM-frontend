// The two-tone page for bodies that scroll by themselves.

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

Future<void> _pump(
  WidgetTester tester, {
  required ThemeProvider theme,
  required Widget page,
  double textScale = 1,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [themeProvider.overrideWith((ref) => theme)],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: page,
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('the title sits on the panel and the body on the card colour', (
    tester,
  ) async {
    final theme = ThemeProvider();
    late Color ink;
    await _pump(
      tester,
      theme: theme,
      page: AzTwoTonePage(
        title: 'Saved',
        upper: const SizedBox(height: 40, key: ValueKey('upper')),
        body: Builder(
          builder: (context) {
            ink = Theme.of(context).colorScheme.onSurface;
            return ListView(children: const [Text('One')]);
          },
        ),
      ),
    );
    final tone = AzTwoTone.of(theme);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      tone.lowerFill,
    );
    expect(
      tester
          .widget<ColoredBox>(find.byKey(const ValueKey('two_tone_upper')))
          .color,
      tone.upperFill,
    );
    expect(ink, tone.page.textPrimary);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('upper'))).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    expect(find.byKey(const ValueKey('two_tone_back')), findsNothing);
  });

  testWidgets('back is there when there is somewhere to go back to', (
    tester,
  ) async {
    await _pump(
      tester,
      theme: ThemeProvider(),
      page: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const AzTwoTonePage(title: 'Next', body: SizedBox()),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsNothing);
  });

  testWidgets('a small phone with text at 200% has no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(
      tester,
      theme: ThemeProvider(),
      textScale: 2,
      page: AzTwoTonePage(
        title: 'Payout destinations',
        showBack: true,
        actions: [
          AzFrameIconButton(icon: Icons.add, label: 'Add', onTap: () {}),
        ],
        body: ListView(
          children: [
            for (var i = 0; i < 20; i++) ListTile(title: Text('Row $i')),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test('every ink reads on every card colour, light and dark', () async {
    final theme = ThemeProvider();
    for (final mode in [AzamanTheme.light, AzamanTheme.dark]) {
      await theme.setTheme(mode);
      for (final card in BalanceCardVariant.values) {
        await theme.setCardVariant(card);
        final tone = AzTwoTone.of(theme);
        final c = tone.page;
        for (final (name, ink) in [
          ('text', c.textPrimary),
          ('second text', c.textSecondary),
          ('third text', c.textTertiary),
          ('accent', c.accent),
          ('danger', c.danger),
          ('warning', c.warning),
          ('success', c.success),
        ]) {
          for (final ground in [tone.lowerFill, tone.lowerCard]) {
            expect(
              _contrast(ink, ground),
              greaterThanOrEqualTo(4.5),
              reason: '$name, ${card.name}, ${mode.name}',
            );
          }
        }
      }
    }
  });
}
