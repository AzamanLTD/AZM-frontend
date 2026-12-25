// The settings pages as they are drawn, light and dark, on the Night card.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/support_screen.dart';

import 'settings_golden_support.dart';

void main() {
  const pages = <String, (Widget, double, String)>{
    'settings': (SettingsScreen(), 1040, 'Sign out'),
    'your_account': (YourAccountScreen(), 860, '+233 •• ••• 4210'),
    'privacy': (PrivacyScreen(), 620, 'Blocked people'),
    'appearance': (AppearanceScreen(), 1240, 'Vibration'),
    'storage': (StorageScreen(), 660, 'Pictures in chats'),
    'help': (SupportScreen(), 1040, '1.0.0'),
  };
  for (final MapEntry(key: name, value: (page, height, proof))
      in pages.entries) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$name $mode', (tester) async {
        await pumpSettingsGolden(tester, page, dark: dark, height: height);
        // Drawn whole and read before the picture is taken.
        expect(find.text(proof).hitTestable(), findsOneWidget);
        await expectLater(
          find.byKey(settingsGoldenRoot),
          matchesGoldenFile('${name}_$mode.png'),
        );
      });
    }
  }
}
