// =============================================================================
// EXPERIENCE PASS §10 + 2026-10-12 Home refresh — Home avatar: initials
// only, on the far right of the header.
//
// The Home greeting header's avatar is a clean circular surface with the
// user's INITIALS — no profile photo, no thick gradient ring, no
// double-border. The photo stays supported elsewhere (profile, drawer,
// P2P); this is a Home presentation decision.
//
// 2026-10-12: the avatar now sits on the FAR RIGHT of the header (the
// notification bell moved to the far left) and its tap opens the shell's
// settings end drawer through the explicit AzamanHomePage.onOpenSettings
// callback — it does NOT push the generic ProfileScreen anymore. The
// profile surface is reached inside the drawer's own flows.
// =============================================================================

import 'dart:io';
import 'dart:typed_data';
import 'package:azaman/launch/launch_edition.dart';
import 'package:flutter/services.dart' show FontLoader;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/widgets/chat_avatar.dart';

const _surfaceSize = Size(400, 900);

bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  final bytes = await File('assets/fonts/Inter-Variable.ttf').readAsBytes();
  final loader = FontLoader('Inter')
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
  _fontsLoaded = true;
}

/// An auth provider that never touches the network: the injected user IS
/// the session.
class _FixedAuth extends AuthProvider {
  _FixedAuth(this.sessionUser);

  final User sessionUser;

  @override
  User? get user => sessionUser;

  @override
  Future<void> fetchUserDetails() async {
    // Keep the session authenticated without a /auth/me round-trip.
  }
}

User _user({String? photo}) => User(
  id: 'u1',
  username: 'pyraxxz',
  email: 'pyraxxz@azaman.test',
  token: 'test-token',
  role: 'USER',
  profilePictureUrl: photo,
);

Future<ProviderContainer> _pumpHome(
  WidgetTester tester, {
  required User user,
  VoidCallback? onOpenSettings,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(_surfaceSize);
  final auth = _FixedAuth(user);
  final container = ProviderContainer(
    overrides: [
      // Full edition: the wallet (balance card, Visa deck, modules) is only
      // mounted on Home when the launch edition is off.
      launchEditionServerProvider.overrideWith((ref) => false),
      authProvider.overrideWith((ref) => auth),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: const MediaQueryData(size: _surfaceSize),
          child: Scaffold(body: AzamanHomePage(onOpenSettings: onOpenSettings)),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 200));
  return container;
}

void main() {
  // 15 Dec 2026 (Home redesign): the identity moved to the top LEFT as a
  // squircle avatar with the name and the Azaman ID; the photo shows when
  // there is one; tapping it opens the profile; the menu button on the right
  // opens the settings drawer. These replace the three tests that pinned the
  // old initials-only disc on the right (their tap-opens-drawer rule now
  // belongs to the menu button).
  testWidgets('the avatar is the squircle ChatAvatar and carries the photo', (
    tester,
  ) async {
    await _pumpHome(tester, user: _user(photo: 'https://example.com/p.png'));
    final avatar = tester.widget<ChatAvatar>(
      find.byKey(const ValueKey('home-profile-avatar')),
    );
    expect(avatar.imageUrl, 'https://example.com/p.png');
    expect(avatar.circular, isFalse);
    expect(avatar.cornerRadius, isNull); // the continuous squircle
    expect(avatar.size, 44);
  });

  testWidgets('no photo: the squircle shows the initial; name and ID show', (
    tester,
  ) async {
    await _pumpHome(tester, user: _user());
    final avatar = tester.widget<ChatAvatar>(
      find.byKey(const ValueKey('home-profile-avatar')),
    );
    expect(avatar.imageUrl, isNull);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-profile-avatar')),
        matching: find.text('P'),
      ),
      findsOneWidget,
    );
    expect(find.text('pyraxxz'), findsWidgets);
    expect(find.byKey(const ValueKey('home-azaman-id')), findsOneWidget);
  });

  testWidgets('tapping the identity opens the profile', (tester) async {
    var drawerRequests = 0;
    await _pumpHome(
      tester,
      user: _user(),
      onOpenSettings: () => drawerRequests++,
    );
    await tester.tap(find.byKey(const ValueKey('home-profile-avatar')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(drawerRequests, 0);
  });

  testWidgets('the menu button opens the settings drawer, not a route push', (
    tester,
  ) async {
    var drawerRequests = 0;
    await _pumpHome(
      tester,
      user: _user(),
      onOpenSettings: () => drawerRequests++,
    );
    await tester.tap(find.byKey(const ValueKey('home-settings-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(drawerRequests, 1);
    expect(find.byType(ProfileScreen), findsNothing);
  });
}
