// =============================================================================
// Home header avatar (16 Dec 2026 revision of the §10 initials-only rule).
//
// The Home header avatar is a 44 dp squircle that shows the user's real
// profile picture when there is one and a calm INITIAL only when there is
// none. It keeps a subtle 1px rim and no gradient ring, and it stays on the
// far right of the header.
//
// 2026-10-12: the avatar now sits on the FAR RIGHT of the header (the
// notification bell moved to the far left) and its tap opens the shell's
// settings end drawer through the explicit AzamanHomePage.onOpenSettings
// callback — it does NOT push the generic ProfileScreen anymore. The
// profile surface is reached inside the drawer's own flows.
// =============================================================================

import 'dart:io';
import 'dart:typed_data';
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
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/home/home_persistent_header.dart';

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
  final avatar = find.byKey(const ValueKey('home-header-avatar'));

  testWidgets('a profile picture replaces the initial', (tester) async {
    await _pumpHome(tester, user: _user(photo: 'art:person:man:11'));
    expect(avatar, findsOneWidget);
    expect(
      find.descendant(of: avatar, matching: find.byType(AzamanNetworkImage)),
      findsOneWidget,
    );
    expect(find.descendant(of: avatar, matching: find.text('P')), findsNothing);
  });

  testWidgets('with no picture the avatar shows the initial', (tester) async {
    await _pumpHome(tester, user: _user());
    expect(
      find.descendant(of: avatar, matching: find.text('P')),
      findsOneWidget,
    );
  });

  testWidgets('the avatar keeps its subtle 1px rim and no gradient ring', (
    tester,
  ) async {
    await _pumpHome(tester, user: _user());
    expect(tester.getSize(avatar), const Size(44, 44));
    final rim = tester.widget<DecoratedBox>(
      find.descendant(of: avatar, matching: find.byType(DecoratedBox)).first,
    );
    final deco = rim.decoration as ShapeDecoration;
    expect(deco.gradient, isNull);
    expect(deco.shape, isA<ContinuousRectangleBorder>());
    expect((deco.shape as ContinuousRectangleBorder).side.width, 1.0);
  });

  testWidgets(
    'tapping the avatar opens the settings drawer, not a route push',
    (tester) async {
      var drawerRequests = 0;
      await _pumpHome(
        tester,
        user: _user(),
        onOpenSettings: () => drawerRequests++,
      );
      expect(avatar, findsOneWidget);
      await tester.tap(avatar);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(drawerRequests, 1);
      expect(find.byType(ProfileScreen), findsNothing);
    },
  );
}
