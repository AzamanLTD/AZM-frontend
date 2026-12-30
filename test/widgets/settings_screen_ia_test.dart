// =============================================================================
// SETTINGS SCREEN IA TESTS  (Home/Settings refresh §9, 2026-10-13)
//
// Settings is a short first page; each row opens one subject. Moving the rows
// must not lose a working destination. Pinned here:
//   • the first page's rows and their order, and what is no longer on it;
//   • every destination that existed before is on the page it moved to;
//   • the values shown come from the real stores;
//   • Sign out still confirms before acting, and cancel is a no-op;
//   • Delete my account stays wired and is styled destructive.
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
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/screens/security_settings.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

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

/// The sensor needs a real phone; the stored choice does not.
class _PhoneWithFinger extends PhoneLock {
  const _PhoneWithFinger(this.on) : super(account: '1');
  final bool on;
  @override
  Future<bool> get allowed async => on;
  @override
  Future<bool> get hasFinger async => true;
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
    Widget home = const SettingsScreen(),
    bool launch = false,
    List<Override> more = const [],
  }) => UncontrolledProviderScope(
    container: ProviderContainer(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => launch),
        themeProvider.overrideWith((ref) => tp),
        // The redesign reads identity (AZM ID + KYC chip) from the
        // auth stream — stub it so no network work runs under test.
        currentUserProvider.overrideWith((ref) => Stream.value(user)),
        contactDetailsProvider.overrideWith(
          (ref) async => const ContactDetails(
            phone: '+233200004210',
            phoneVerified: true,
            email: 'kofi@example.com',
          ),
        ),
        ...more,
      ],
    ),
    child: MaterialApp(home: home),
  );

  /// The first page, top to bottom, in the launch edition.
  const rows = <String>[
    'Your account',
    'Security',
    'Privacy',
    'Notifications',
    'Chats',
    'Appearance and motion',
    'Storage and data',
    'Help and about',
    'Invite friends',
    'Sign out',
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

  testWidgets('the first page has its rows, in order, and nothing else', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser(), launch: true));
    await tester.pump();

    var prev = -1.0;
    for (final s in rows) {
      final f = find.text(s);
      expect(f, findsOneWidget, reason: 'missing row $s');
      final top = tester.getTopLeft(f).dy;
      expect(top, greaterThan(prev), reason: '$s appears out of order');
      prev = top;
    }
    // Rows that did nothing, or have nothing to choose at launch.
    for (final gone in [
      'Push Notifications',
      'Chat Messages',
      'Language',
      'Card skins',
      'Display currency',
      'Accounts',
      'Work and business',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('every row that moved is on the page it moved to', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    const pages = <(Widget, List<String>)>[
      (
        SettingsScreen(),
        ['@kofi', 'Verified', 'Accounts', 'Display currency', 'Invite friends'],
      ),
      (
        YourAccountScreen(),
        [
          'Edit profile',
          'My QR code',
          'Phone number',
          'Email',
          'Identity check',
          'Copy of my data',
          'Delete my account',
        ],
      ),
      (
        AppearanceScreen(),
        [
          'Light',
          'Dark',
          'Match phone',
          'How much moves',
          'Doodles',
          'Same as my phone',
          'Sounds',
          'Vibration',
        ],
      ),
      (StorageScreen(), ['Clear saved pictures']),
      (
        SupportScreen(),
        [
          'Write to us',
          'Privacy policy',
          'Terms of service',
          'Early features',
          'Version',
        ],
      ),
    ];
    for (final (page, titles) in pages) {
      await tester.pumpWidget(harness(p, user: testUser(), home: page));
      await tester.pump(const Duration(milliseconds: 100));
      for (final title in titles) {
        await reveal(tester, find.text(title).first);
        expect(find.text(title), findsWidgets, reason: '$page lost $title');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the phone and email are masked, and an unknown reads a dash', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(
      harness(p, user: testUser(), home: const YourAccountScreen()),
    );
    expect(find.text('—'), findsWidgets, reason: 'not read yet');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('+233 •• ••• 4210'), findsOneWidget);
    expect(find.text('k•••@example.com'), findsOneWidget);
    expect(find.textContaining('0000'), findsNothing);
  });

  testWidgets('a failed read says so and can be tried again', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    var reads = 0;
    await tester.pumpWidget(
      harness(
        p,
        user: testUser(),
        home: const YourAccountScreen(),
        more: [
          contactDetailsProvider.overrideWith((ref) async {
            reads++;
            if (reads == 1) throw Exception('x');
            return const ContactDetails(phone: '+233200004210');
          }),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('We could not load this'), findsOneWidget);
    expect(find.text('Add a number'), findsNothing);

    await tester.ensureVisible(find.text('Try again').last);
    await tester.tap(find.text('Try again').last);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('+233 •• ••• 4210'), findsOneWidget);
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

    expect(find.text('@kofi'), findsOneWidget);

    await tester.tap(find.text('@kofi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('Security reads the REAL biometric store', (tester) async {
    // The first page now says how many devices are signed in, so the choice is
    // read where it is made.
    Future<void> shows(bool enabled) async {
      SharedPreferences.setMockInitialValues({
        'biometric_lock_enabled': enabled, // before each account had its own
        'biometric_lock_enabled.1': !enabled,
      });
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(
        harness(
          p,
          user: testUser(),
          home: const SecuritySettingsScreen(),
          more: [
            phoneLockProvider.overrideWithValue(_PhoneWithFinger(enabled)),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final row = tester.widget<SettingsSwitchRow>(
        find.byKey(const ValueKey('fingerprint-switch'), skipOffstage: false),
      );
      expect(row.value, enabled);
      final every = tester.widget<SettingsSwitchRow>(
        find.byKey(const ValueKey('every-payment-switch'), skipOffstage: false),
      );
      expect(every.value, !enabled);
    }

    await shows(true);
    await tester.pumpWidget(const SizedBox());
    await shows(false);
  });

  testWidgets('the security chip never claims 2FA status', (tester) async {
    // Biometrics OFF: the row renders with NO chip — 'PIN only' would be a
    // fake two-factor claim (a biometric preference is not 2FA, and the
    // app reads no authoritative user 2FA status).
    SharedPreferences.setMockInitialValues({'biometric_lock_enabled': false});
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump(const Duration(milliseconds: 300));

    await reveal(tester, find.text('Security'));
    expect(find.text('Biometrics on'), findsNothing);
    expect(find.text('PIN only'), findsNothing);
  });

  testWidgets('clearing pictures reports what was really freed', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    Future<void> clear(Future<int> Function() run) async {
      var measured = 5 * 1024 * 1024;
      await tester.pumpWidget(
        harness(
          p,
          home: const StorageScreen(),
          more: [
            // Clearing requires a measured cache for this session. The cache
            // can shrink between measurement and the member pressing Clear.
            phoneStorageProvider.overrideWith(
              (ref) async => PhoneStorage(
                pictures: measured,
                chat: 0,
                stories: 0,
                total: measured,
              ),
            ),
            clearSavedPicturesProvider.overrideWithValue(() async {
              final freed = await run();
              measured = 0;
              return freed;
            }),
          ],
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Clear 5.0 MB'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await clear(() async => 0);
    expect(find.text('Cache is already empty.'), findsOneWidget);
    expect(find.textContaining('MB'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await clear(() async => 5 * 1024 * 1024);
    expect(find.text('Freed 5.0 MB of storage.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await clear(() async => throw Exception('disk'));
    expect(find.textContaining('Freed'), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('Edit profile opens the GENUINE editor', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(
      harness(p, user: testUser(), home: const YourAccountScreen()),
    );
    await tester.pump();

    // "Edit profile" must deliver an editing experience — ProfileScreen
    // (name, photo, bio, phone with save). The read-only KYC identity
    // view (ProfileDetailsScreen) must never answer to "Edit profile".
    await reveal(tester, find.text('Edit profile'));
    await tester.tap(find.text('Edit profile'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('the Help row routes to the Support screen', (tester) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Help and about'));
    await tester.tap(find.text('Help and about'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SupportScreen), findsOneWidget);
  });

  testWidgets('Appearance leads to light, dark and match phone', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Appearance and motion'));
    await tester.tap(find.text('Appearance and motion'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppearanceScreen), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(p.currentTheme, AzamanTheme.dark);
  });

  testWidgets('Sign Out confirms before acting; cancel is a no-op', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();

    await reveal(tester, find.text('Sign out'));
    // tap() does not pump; give the tap a frame, then let the sheet's
    // entrance finish before asserting on its content.
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The confirm sheet is showing — the destructive action has NOT fired.
    expect(find.text('Sign out?'), findsOneWidget);

    // Let the sheet's staggered entrance finish before tapping Cancel.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Still on Settings: cancel changed nothing.
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Sign out?'), findsNothing);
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

    await reveal(tester, find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.tap(find.text('Yes, sign out'));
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

  testWidgets('Delete my account is styled destructive and still routes', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(
      harness(p, user: testUser(), home: const YourAccountScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // The row's icon reads in the danger colour.
    await reveal(tester, find.text('Delete my account'));
    final icon = tester.widget<Icon>(
      find.byIcon(SettingsDestination.delete.icon),
    );
    expect(icon.color, SettingsLook.of(AzTwoTone.of(p)).danger);

    await tester.tap(find.text('Delete my account'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Routed to the deactivation screen — the Phase M flow stays wired.
    expect(find.byType(AccountDeactivationScreen), findsOneWidget);
  });

  testWidgets('a failed identity check is the one reminder on the page', (
    tester,
  ) async {
    final p = (await tester.runAsync(loadedProvider))!;
    await tester.pumpWidget(harness(p, user: testUser()));
    await tester.pump();
    expect(find.text('Your identity check did not pass'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(
      harness(p, user: testUser().copyWith(kycStatus: KycStatus.rejected)),
    );
    await tester.pump();
    await tester.tap(find.text('Your identity check did not pass'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(KycVerificationScreen), findsOneWidget);
  });
}
