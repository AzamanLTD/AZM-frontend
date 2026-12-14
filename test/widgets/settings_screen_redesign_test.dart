// =============================================================================
// SETTINGS REDESIGN TESTS (plan F.3)
//
// What the two-tone redesign adds on top of the regroup tests:
//   * unknown values read "—" (handle, Azaman number, app version), never a
//     guess, and an unknown account does not read "Guest";
//   * the search bar finds a destination by title or by keyword and opens it;
//   * the new "My QR code" row reaches the share-profile screen;
//   * the page lays out at 2x text size with no overflow, and under reduced
//     motion;
//   * rows that do nothing (Language, Version) are information rows: no
//     chevron.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/share_profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ThemeProvider> loadedProvider() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(p.isLoaded, isTrue);
    return p;
  }

  User testUser() => User(
    id: 'u1',
    username: 'kofi',
    email: 'kofi@example.com',
    token: 't',
    role: 'USER',
    azamanId: 'AZM-8273941',
    kycStatus: KycStatus.verified,
  );

  Widget harness(
    ThemeProvider tp, {
    User? user,
    double textScale = 1.0,
    bool reduceMotion = false,
  }) => UncontrolledProviderScope(
    container: ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        currentUserProvider.overrideWith((ref) => Stream.value(user)),
      ],
    ),
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: const SettingsScreen(),
    ),
  );

  testWidgets('an unknown account reads dashes, not Guest or a number', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p));
    await tester.pump();

    expect(find.text('Guest'), findsNothing);
    expect(find.text('@Guest'), findsNothing);
    // Handle and Azaman number are both unknown.
    expect(find.text('—'), findsWidgets);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('the version row never invents a number', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // No platform channel under test: the version is unknown, so it is "—".
    expect(find.text('v3.1'), findsNothing);
    expect(find.text('Version'), findsOneWidget);
  });

  testWidgets('search finds a destination by keyword and opens it', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('settings-search')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      'scan',
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('settings-result-myQr')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-result-password')),
      findsNothing,
      reason: 'a result that does not match must not be listed',
    );

    await tester.tap(find.byKey(const ValueKey('settings-result-myQr')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ShareProfileScreen), findsOneWidget);
  });

  testWidgets('search says so when nothing matches', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('settings-search')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      'zzzzzz',
    );
    await tester.pump();

    expect(find.text('No settings match that.'), findsOneWidget);
  });

  testWidgets('the settings destinations are unique and all searchable', (
    tester,
  ) async {
    final titles = SettingsDestination.values.map((d) => d.title).toList();
    expect(titles.toSet().length, titles.length);
    for (final d in SettingsDestination.values) {
      expect(d.matches(d.title), isTrue, reason: '${d.title} not searchable');
      expect(d.matches(''), isTrue);
      expect(d.matches('qqqqqqq'), isFalse);
    }
  });

  testWidgets('information rows have no chevron; destinations do', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    final language = find.ancestor(
      of: find.text('Language'),
      matching: find.byType(InkWell),
    );
    expect(language, findsNothing, reason: 'Language does nothing');

    final editProfile = find.ancestor(
      of: find.text('Edit Profile'),
      matching: find.byType(InkWell),
    );
    expect(editProfile, findsWidgets);
    expect(find.byIcon(HugeIconsStroke.arrowRight01), findsWidgets);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('lays out with no overflow at ${scale}x text', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p, user: testUser(), textScale: scale));
      await tester.pump();

      final scroll = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(scroll, const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('renders under reduced motion', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser(), reduceMotion: true));
    await tester.pump();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('@kofi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
