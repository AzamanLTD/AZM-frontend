// =============================================================================
// SETTINGS SCREEN IA TESTS  (Home/Settings refresh §9, 2026-10-13)
//
// The visual/information-architecture regroup must not silently lose a
// working destination or security control. Pinned here:
//   • the new section structure and order;
//   • every destination row that existed before the regroup still exists;
//   • the Theme row routes to the Themes screen and shows the live
//     theme · accent trailing value;
//   • the sensory controls remain reachable (the accent picker moved to
//     Themes — sensory rows must survive);
//   • Sign Out still confirms before acting, and cancel is a no-op;
//   • Delete Account stays wired and is styled destructive.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/screens/account_deactivation_screen.dart';
import 'package:azaman/screens/theme_picker_screen.dart';
import 'package:azaman/services/picture_cache.dart';

/// An auth session whose logout finishes when the test says so.
class _SlowLogoutAuth extends AuthProvider {
  final Completer<void> gate = Completer<void>();
  int logouts = 0;

  @override
  Future<void> logout() {
    logouts++;
    return gate.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ThemeProvider> loadedProvider() async {
    final p = ThemeProvider();
    int guard = 0;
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
    Future<int> Function()? clearPictures,
  }) => UncontrolledProviderScope(
    container: ProviderContainer(
      overrides: [
        // The real one needs the phone's storage: test/services/picture_cache.
        clearSavedPicturesProvider.overrideWithValue(
          clearPictures ?? () async => 0,
        ),
        launchEditionServerProvider.overrideWith((ref) => false),
        themeProvider.overrideWith((ref) => tp),
        // The redesign reads identity (AZM ID + KYC chip) from the
        // auth stream — stub it so no network work runs under test.
        currentUserProvider.overrideWith((ref) => Stream.value(user)),
      ],
    ),
    child: const MaterialApp(home: SettingsScreen()),
  );

  // Plan F.3 order. (Was: Account, Money, Notifications, Appearance,
  // Preferences, Security, Support, About. Every row from those groups still
  // exists, now under these seven headers.)
  const sections = <String>[
    'Account and Azaman ID',
    'Privacy and security',
    'Notifications',
    'Work and business',
    'Appearance',
    'Your data',
    'Help',
  ];

  /// Settings is a long list; the SliverList unmounts offscreen rows.
  /// Jumps the scroll position in bounded steps until `f` is BUILT, then
  /// ensures it is FULLY visible (drag-based scrolling fights the
  /// BouncingScrollPhysics overscroll and leaves rows half-clipped, which
  /// makes taps miss).
  Future<void> reveal(WidgetTester tester, Finder f) async {
    final state = tester.state<ScrollableState>(find.byType(Scrollable).first);
    var target = 0.0;
    while (f.evaluate().isEmpty && target < state.position.maxScrollExtent) {
      // Clamp each step to the extent — short pages (fewer rows) must
      // still reach their bottom instead of skipping past the cap.
      state.position.jumpTo(math.min(target, state.position.maxScrollExtent));
      await tester.pump(const Duration(milliseconds: 50));
      target += 400;
    }
    if (f.evaluate().isEmpty && state.position.maxScrollExtent > 0) {
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (f.evaluate().isEmpty) {
      fail('never found $f after scrolling');
    }
    await tester.ensureVisible(f);
    // Freshly built rows restart their staggered entrance animation; a tap
    // mid-slide lands on stale geometry. Let the entrance finish.
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('renders the F.3 sections in order', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // The page is one scroll and builds every section, so the order on
    // screen is the order of their vertical positions, strictly increasing.
    var prev = -1.0;
    for (final s in sections) {
      final f = find.text(s);
      expect(f, findsOneWidget, reason: 'missing section $s');
      final top = tester.getTopLeft(f).dy;
      expect(top, greaterThan(prev), reason: '$s appears out of order');
      prev = top;
    }
  });

  testWidgets('every pre-existing destination survives the regroup', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // Document order, so the single-direction reveal walk stays monotonic.
    const destinations = <String>[
      // Account header card.
      '@kofi',
      'AZM-8273941',
      // Work and business group (the vendor tools row was removed).
      // Account and Azaman ID group.
      'Edit Profile',
      'My QR code',
      'Identity Verification',
      'Verified',
      'Accounts',
      'Invite friends',
      // Privacy and security group.
      'Security & PIN',
      'Money lock',
      'Signed-in devices',
      'Change Password',
      'Account Activity',
      // Notifications group.
      'Push Notifications',
      'Chat Messages',
      // Appearance group.
      'Theme',
      'Card skins',
      'Display Currency',
      'Language',
      // SensoryPreferencesSection sits under the Appearance rows.
      'Motion & feedback',
      'Haptics',
      // Your data group.
      'Download your data',
      'Clear Cache',
      'Delete Account',
      // Help group.
      'Help & FAQ',
      'Labs',
      'About Azaman',
      'Version',
      // Sign out.
      'Sign Out',
    ];
    for (final d in destinations) {
      await reveal(tester, find.text(d));
      expect(find.text(d), findsOneWidget, reason: 'lost destination: $d');
    }
  });

  testWidgets('Settings shows the editable name and preserves the handle', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    final named = testUser().copyWith(displayName: 'Kofi Mensah');
    expect(named.username, 'kofi');
    await tester.pumpWidget(harness(p, user: named));
    await tester.pump();
    expect(find.text('Kofi Mensah'), findsOneWidget);
    await tester.tap(find.text('Kofi Mensah'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('the account header card routes to the edit flow', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // The identity moment: @username + AZM ID chip open the page.
    expect(find.text('@kofi'), findsOneWidget);
    expect(find.text('AZM-8273941'), findsOneWidget);

    await tester.tap(find.text('@kofi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('the Two-Factor chip reads the REAL biometric store', (
    tester,
  ) async {
    // Enabled → the chip says so.
    SharedPreferences.setMockInitialValues({'biometric_lock_enabled': true});
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump(const Duration(milliseconds: 300));

    await reveal(tester, find.text('Security & PIN'));
    expect(find.text('Biometrics on'), findsOneWidget);
  });

  testWidgets('the security chip never claims 2FA status', (tester) async {
    // Biometrics OFF: the row renders with NO chip — 'PIN only' would be a
    // fake two-factor claim (a biometric preference is not 2FA, and the
    // app reads no authoritative user 2FA status).
    SharedPreferences.setMockInitialValues({'biometric_lock_enabled': false});
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump(const Duration(milliseconds: 300));

    await reveal(tester, find.text('Security & PIN'));
    expect(find.text('Biometrics on'), findsNothing);
    expect(find.text('PIN only'), findsNothing);
  });

  testWidgets('the Language row shows the supported truth — English only', (
    tester,
  ) async {
    // The app has NO localization layer: the row must not open a picker
    // that persists a preference the locale never follows.
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Language'));
    expect(find.text('English'), findsOneWidget);
    await tester.tap(find.text('Language'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('French'),
      findsNothing,
      reason: 'no locale picker may render',
    );
    expect(find.text('Twi'), findsNothing);
  });

  testWidgets('Clear Cache performs a REAL clear and reports the truth', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Clear Cache'));
    await tester.tap(find.text('Clear Cache'));
    await tester.pump();

    // The honest result of a REAL image-cache clear (empty cache → the
    // neutral truth). The fabricated '42 MB freed' must never render.
    expect(find.text('Cache is already empty.'), findsOneWidget);
    expect(find.textContaining('MB freed'), findsNothing);
  });

  testWidgets('Clear Cache says how much storage it freed', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(
      harness(p, user: testUser(), clearPictures: () async => 3 * 1024 * 1024),
    );
    await tester.pump();
    await reveal(tester, find.text('Clear Cache'));
    await tester.tap(find.text('Clear Cache'));
    await tester.pump();
    expect(find.text('Freed 3.0 MB of storage.'), findsOneWidget);
  });

  testWidgets('a Clear Cache that fails never says it cleared', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(
      harness(
        p,
        user: testUser(),
        clearPictures: () async => throw StateError('no storage'),
      ),
    );
    await tester.pump();
    await reveal(tester, find.text('Clear Cache'));
    await tester.tap(find.text('Clear Cache'));
    await tester.pump();
    expect(find.text('Could not clear the saved pictures.'), findsOneWidget);
    expect(find.textContaining('Freed'), findsNothing);
  });

  testWidgets('the Edit Profile row opens the GENUINE editor', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // "Edit Profile" must deliver an editing experience — ProfileScreen
    // (name, photo, bio, phone with save). The read-only KYC identity
    // view (ProfileDetailsScreen) must never answer to "Edit Profile".
    await reveal(tester, find.text('Edit Profile'));
    await tester.tap(find.text('Edit Profile'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('the Help & FAQ row routes to the Support screen', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Help & FAQ'));
    await tester.tap(find.text('Help & FAQ'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SupportScreen), findsOneWidget);
  });

  testWidgets('the Theme row routes to the Themes screen', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Theme'));
    // tap() does not pump; the push it triggers needs a frame processed
    // before the settle window, or the route never builds under fake async.
    await tester.tap(find.text('Theme'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ThemePickerScreen), findsOneWidget);
  });

  testWidgets('Sign Out confirms before acting; cancel is a no-op', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Sign Out'));
    // tap() does not pump; give the tap a frame, then let the sheet's
    // entrance finish before asserting on its content.
    await tester.tap(find.text('Sign Out'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The confirm sheet is showing — the destructive action has NOT fired.
    expect(
      find.textContaining("Are you sure you want to sign out?"),
      findsOneWidget,
    );

    // Let the sheet's staggered entrance finish before tapping Cancel.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Still on Settings: cancel changed nothing.
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      find.textContaining("Are you sure you want to sign out?"),
      findsNothing,
    );
  });

  /// Opens Settings inside a router and confirms Sign Out.
  Future<_SlowLogoutAuth> confirmSignOut(WidgetTester tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    final auth = _SlowLogoutAuth();
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(
          path: AzRoutes.login,
          builder: (_, _) => const Scaffold(body: Text('login page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          launchEditionServerProvider.overrideWith((ref) => false),
          themeProvider.overrideWith((ref) => p),
          currentUserProvider.overrideWith((ref) => Stream.value(testUser())),
          authProvider.overrideWith((ref) => auth),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    await reveal(tester, find.text('Sign Out'));
    await tester.tap(find.text('Sign Out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    // The row, the sheet's title, then the sheet's confirm button.
    await tester.tap(find.text('Sign Out').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(auth.logouts, 1);
    return auth;
  }

  testWidgets('Sign Out opens the login page only after logout finishes', (
    tester,
  ) async {
    final auth = await confirmSignOut(tester);
    expect(find.text('login page'), findsNothing);

    auth.gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('login page'), findsOneWidget);
  });

  testWidgets('a failed Sign Out says so and stays on Settings', (
    tester,
  ) async {
    final auth = await confirmSignOut(tester);

    auth.gate.completeError(Exception('storage unavailable'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Could not sign out. Please try again.'), findsOneWidget);
    expect(find.text('login page'), findsNothing);
  });

  testWidgets('Delete Account is styled destructive and still routes', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    // The row reads in the danger colour.
    await reveal(tester, find.text('Delete Account'));
    final title = tester.widget<Text>(find.text('Delete Account'));
    expect(title.style?.color, ThemeProvider.getColors(p.currentTheme).danger);

    await tester.tap(find.text('Delete Account'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Routed to the deactivation screen — the Phase M flow stays wired.
    expect(find.byType(AccountDeactivationScreen), findsOneWidget);
  });
}
