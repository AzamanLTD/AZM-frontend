// The settings pages as they are drawn, light and dark, on the Night card.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/change_password_screen.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/security_settings.dart';
import 'package:azaman/screens/settings/chats_screen.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/notifications_screen.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/security/azaman_pin_screen.dart';
import 'package:azaman/screens/settings/security/two_step_screen.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/services/phone_notices.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart';
import 'package:azaman/widgets/security/step_words.dart';

import '../../support/pin_steps.dart';
import 'settings_golden_support.dart';

void main() {
  final pages = <String, (Widget, double, String)>{
    'settings': (const SettingsScreen(), 1180, 'Sign out'),
    'your_account': (const YourAccountScreen(), 860, '+233 •• ••• 4210'),
    'security': (const SecuritySettingsScreen(), 1240, 'Recent activity'),
    'two_step': (const TwoStepScreen(), 520, 'Google Authenticator'),
    'pin': (const AzamanPinScreen(), 1000, 'Enter your current PIN'),
    'password': (
      const ChangePasswordScreen(),
      700,
      'Enter your current password',
    ),
    'unlock': (
      MoneyUnlockPage(onProved: () {}, onClose: () {}),
      860,
      'Show it is you, @efua',
    ),
    'privacy': (const PrivacyScreen(), 1080, 'My stories'),
    'notifications': (const NotificationsScreen(), 1080, 'Muted chats'),
    'chats': (const ChatsScreen(), 860, 'Space used by chats'),
    'muted_chats': (const KeptChatsScreen.muted(), 480, 'Osu football'),
    'appearance': (const AppearanceScreen(), 1420, 'Vibration'),
    'storage': (const StorageScreen(), 660, 'Pictures in chats'),
    'help': (const SupportScreen(), 1040, '1.0.0'),
  };
  for (final MapEntry(key: name, value: (page, height, proof))
      in pages.entries) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$name $mode', (tester) async {
        await pumpSettingsGolden(tester, page, dark: dark, height: height);
        if (name == 'appearance') {
          expect(
            find.text('Open actions with one tap').hitTestable(),
            findsOneWidget,
          );
          expect(
            find.text('Play sent message sound').hitTestable(),
            findsOneWidget,
          );
          expect(
            find.text('Play reaction sound').hitTestable(),
            findsOneWidget,
          );
        }
        // Drawn whole and read before the picture is taken.
        expect(find.text(proof).hitTestable(), findsOneWidget);
        await expectLater(
          find.byKey(settingsGoldenRoot),
          matchesGoldenFile('${name}_$mode.png'),
        );
      });
    }
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('notifications blocked and offline $mode', (tester) async {
      await pumpSettingsGolden(
        tester,
        const NotificationsScreen(),
        dark: dark,
        height: 1240,
        phone: PhoneNotices.blocked,
        online: false,
      );
      expect(find.text('Open phone settings').hitTestable(), findsOneWidget);
      expect(find.text('You are offline').hitTestable(), findsOneWidget);
      await expectLater(
        find.byKey(settingsGoldenRoot),
        matchesGoldenFile('notifications_blocked_$mode.png'),
      );
    });

    testWidgets('changing the PIN, step by step $mode', (tester) async {
      await pumpSettingsGolden(
        tester,
        const AzamanPinScreen(),
        dark: dark,
        height: 1000,
      );
      Future<void> shot(String step, String proof) async {
        expect(find.text(proof).hitTestable(), findsOneWidget);
        await expectLater(
          find.byKey(settingsGoldenRoot),
          matchesGoldenFile('pin_${step}_$mode.png'),
        );
      }

      await typePin(tester, 'current', '1739');
      await shot('right', 'PIN is correct');
      await tester.pump(StepTick.sayRight);
      await tester.pumpAndSettle();
      await shot('choose', 'Choose a new PIN');
    });

    testWidgets('choosing a new password $mode', (tester) async {
      await pumpSettingsGolden(
        tester,
        const ChangePasswordScreen(),
        dark: dark,
        height: 700,
      );
      await tester.enterText(find.byType(TextField), 'the old one');
      await tester.tap(find.byKey(const ValueKey('change-password-check')));
      await tester.pump();
      await tester.pump(StepTick.sayRight);
      await tester.pumpAndSettle();
      expect(find.text('Choose a new password').hitTestable(), findsOneWidget);
      await expectLater(
        find.byKey(settingsGoldenRoot),
        matchesGoldenFile('password_choose_$mode.png'),
      );
    });

    testWidgets('forgot PIN $mode', (tester) async {
      await pumpSettingsGolden(
        tester,
        MoneyUnlockPage(onProved: () {}, onClose: () {}),
        dark: dark,
        height: 860,
      );
      await tester.tap(find.byKey(const ValueKey('unlock-forgot-pin')));
      await tester.pumpAndSettle();
      expect(find.text('Forgot your PIN?').hitTestable(), findsOneWidget);
      await expectLater(
        find.byKey(settingsGoldenRoot),
        matchesGoldenFile('unlock_forgot_pin_$mode.png'),
      );
    });
  }
}
