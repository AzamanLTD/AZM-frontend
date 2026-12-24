// Every card colour, light and dark: whatever a settings page writes reads at
// 4.5 to 1 on the ground it sits on.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'readableInk leaves a colour that reads and fixes one that does not',
    () {
      const black = Color(0xFF15181C);
      expect(readableInk(black, Colors.white), black);
      const red = Color(0xFFD32C44);
      const blue = Color(0xFF6E9BE0);
      expect(contrastOf(red, blue), lessThan(4.5));
      expect(
        contrastOf(readableInk(red, blue), blue),
        greaterThanOrEqualTo(4.5),
      );
    },
  );

  for (final dark in [false, true]) {
    for (final card in BalanceCardVariant.values) {
      test('${card.name} ${dark ? 'dark' : 'light'}', () async {
        SharedPreferences.setMockInitialValues({
          'azaman_theme': dark ? 1 : 0,
          kBalanceCardVariantPrefKey: card.storageValue,
        });
        final theme = ThemeProvider();
        for (var i = 0; i < 100 && !theme.isLoaded; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(theme.cardVariant, card);
        final tone = AzTwoTone.of(theme).withPlainChips;
        final look = SettingsLook.of(tone);
        final pairs = <String, (Color, Color)>{
          'title on a card': (look.ink, tone.lowerCard),
          'second line on a card': (look.quietInk, tone.lowerCard),
          'red on a card': (look.danger, tone.lowerCard),
          'green on a card': (look.good, tone.lowerCard),
          'group title': (look.groundInk, tone.lowerFill),
          'second line above': (look.upperQuietInk, tone.chipFill),
          'chosen part': (look.onAccent, look.accent),
          'strong button': (look.onSolid, look.solid),
          'reminder second line': (look.onSolidQuiet, look.solid),
        };
        for (final MapEntry(key: what, value: (ink, on)) in pairs.entries) {
          expect(contrastOf(ink, on), greaterThanOrEqualTo(4.5), reason: what);
        }
        // A control only has to be seen, not read.
        expect(contrastOf(look.accent, tone.lowerCard), greaterThan(3));
        theme.dispose();
      });
    }
  }
}
