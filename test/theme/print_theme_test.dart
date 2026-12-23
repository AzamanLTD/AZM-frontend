import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/print_field.dart';

void main() {
  for (final mode in AzamanTheme.values) {
    testWidgets(
      'Seven prints tint the $mode surfaces and respect high contrast',
      (tester) async {
        final base = ThemeProvider.getThemeData(mode);
        final prints = BalanceCardVariant.values.where(
          (v) => v.storageValue.startsWith('print-'),
        );
        expect(prints.length, 7);
        for (final variant in prints) {
          final theme = ThemeProvider.getThemeData(mode, variant: variant);
          expect(theme.brightness, base.brightness);
          expect(theme.colorScheme.surface, isNot(base.colorScheme.surface));
          expect(
            theme.colorScheme.surfaceBright,
            isNot(base.colorScheme.surfaceBright),
          );
          expect(
            theme.extension<PrintTheme>()!.palette,
            kCardPalettes[variant],
          );
          for (final contrast in [false, true]) {
            await tester.pumpWidget(
              Theme(
                data: theme,
                child: MediaQuery(
                  data: MediaQueryData(highContrast: contrast),
                  child: const PrintField(child: SizedBox.expand()),
                ),
              ),
            );
            expect(
              find.byType(CustomPaint),
              contrast ? findsNothing : findsOneWidget,
            );
          }
        }
      },
    );
  }
}
