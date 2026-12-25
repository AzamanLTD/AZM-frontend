// AZAMAN — the security screen may only state what the server confirmed.
//
// Two defects lived here, both of the same kind: the UI reported an outcome the
// backend had never granted. "Azaman PIN removed" changed a local bool and
// nothing else, and 2FA showed ON the moment a secret was minted, before any
// code had ever been checked. These tests drive real responses and assert the
// screen's claim matches them.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/security/azaman_pin_screen.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/security/two_step_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/az_toggle.dart';

import '../support/unlock_test_support.dart';

/// Records what the screen sent and answers from a small table.
class _Wire {
  /// The disable route defaults to a REFUSAL, which is what this suite is
  /// about; a 200 here would mean the server accepted the code.
  _Wire({
    this.setupStatus = 201,
    this.verifyStatus = 200,
    this.status = 400,
    this.backupCodes,
  });

  /// The codes the verify answer carries, on a server that makes them.
  final List<String>? backupCodes;

  final int setupStatus;
  final int verifyStatus;
  final int status;

  final List<String> paths = [];

  /// Every body the screen sends, so a contract can assert on the exact shape
  /// rather than on "some request happened".
  final List<Map<String, dynamic>> bodies = [];

  MockClient get client => MockClient((request) async {
    paths.add(request.url.path);
    if (request.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(request.body);
        if (decoded is Map<String, dynamic>) bodies.add(decoded);
      } catch (_) {
        // A non-JSON body is not part of any contract here.
      }
    }
    final path = request.url.path;
    if (path.endsWith('/security/2fa/setup')) {
      return http.Response(
        jsonEncode({
          'data': {
            'secret': 'JBSWY3DPEHPK3PXP',
            'otpauthUrl':
                'otpauth://totp/Azaman?secret=JBSWY3DPEHPK3PXP&issuer=Azaman',
          },
        }),
        setupStatus,
      );
    }
    if (path.endsWith('/security/2fa/verify')) {
      return http.Response(
        jsonEncode({'success': true, 'backupCodes': ?backupCodes}),
        verifyStatus,
      );
    }
    if (path.endsWith('/security/2fa/disable')) {
      return http.Response(
        jsonEncode({'success': false, 'message': 'Invalid code'}),
        status,
      );
    }
    if (path.endsWith('/security/pin/set')) {
      return http.Response(jsonEncode({'success': true}), 200);
    }
    if (path.endsWith('/security/sessions')) {
      return http.Response(jsonEncode({'sessions': []}), 200);
    }
    return http.Response(jsonEncode({}), 200);
  });
}

/// Answers the app-unlock capabilities read the way the real server does for
/// these flows: no PIN yet, then one PIN once the write has landed. Without an
/// answer the screen refuses to write at all, which is the point of the gate.
class _ServerCaps implements AppUnlockGateway {
  int calls = 0;

  @override
  Future<AppUnlockCapabilities> capabilities() async {
    calls++;
    return AppUnlockCapabilities(
      pinConfigured: calls > 1,
      authenticatorConfigured: false,
      phoneVerified: false,
    );
  }

  @override
  Future<void> verifyPin(String pin) async {}
  @override
  Future<void> verifyTotp(String token) async {}
}

Widget _host(
  _Wire wire, {
  Widget page = const TwoStepScreen(),
  FakePhone? phone,
}) => ProviderScope(
  overrides: [
    phoneLockProvider.overrideWithValue(phone ?? FakePhone(answer: true)),
    securityApiClientProvider.overrideWithValue(ApiClient(client: wire.client)),
    appUnlockGatewayProvider.overrideWithValue(_ServerCaps()),
    authProvider.overrideWith((ref) => AuthProvider()),
  ],
  child: MaterialApp(home: page),
);

Finder _authenticatorSwitch() => find.descendant(
  of: find
      .ancestor(
        of: find.text('Google Authenticator'),
        matching: find.byType(Row),
      )
      .first,
  matching: find.byType(AzToggle),
);

bool _switchValue(WidgetTester tester, String label) {
  final row = find
      .ancestor(of: find.text(label), matching: find.byType(Row))
      .first;
  final switches = tester.widgetList<AzToggle>(
    find.descendant(of: row, matching: find.byType(AzToggle)),
  );
  return switches.first.value;
}

/// Drags the section into view. The screen is one long ListView and its
/// children are unmounted when scrolled away, so an assertion about the 2FA
/// switch has to bring it back before looking for it.
/// A tall surface keeps the whole screen mounted: these tests are about what the
/// screen CLAIMS, not about scrolling.
void _sizeForEverything(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Taps the switch that belongs to the Google Authenticator row, not whichever
/// switch happens to be first in the tree.
Future<void> _tapAuthenticatorSwitch(WidgetTester tester) async {
  await tester.tap(_authenticatorSwitch());
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // The shared client reads the access token from secure storage before every
    // request; without a mock the read throws and no request is ever made.
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('minting a secret does not switch 2FA on', (tester) async {
    final wire = _Wire();
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire));
    await tester.pump(const Duration(milliseconds: 100));

    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();

    expect(
      wire.paths.any((p) => p.endsWith('/security/2fa/setup')),
      isTrue,
      reason: 'the setup call is what mints the secret',
    );
    expect(
      find.text('Not enabled yet — confirm a code below'),
      findsOneWidget,
      reason: 'a secret is not protection until a code from it is confirmed',
    );
    expect(
      _switchValue(tester, 'Google Authenticator'),
      isFalse,
      reason: 'the switch must not read ON before verification',
    );
    expect(
      wire.paths.any((p) => p.endsWith('/security/2fa/verify')),
      isFalse,
      reason: 'nothing may verify on the member behalf',
    );
  });

  // Its codes open money too, so an open phone in the wrong hands must not be
  // enough to add one.
  testWidgets('turning it on asks who it is, even while money is unlocked', (
    tester,
  ) async {
    final wire = _Wire();
    final phone = FakePhone();
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire, phone: phone));
    await tester.pump(const Duration(milliseconds: 100));
    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();
    expect(phone.asked, 1);
    expect(unlockPage(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('unlock-close')));
    await tester.pumpAndSettle();
    expect(wire.paths.any((p) => p.endsWith('/security/2fa/setup')), isFalse);
    expect(_switchValue(tester, 'Google Authenticator'), isFalse);
  });

  testWidgets('turning it on shows the backup codes once', (tester) async {
    final wire = _Wire(backupCodes: ['K7M2Q-9XR4T', 'B8N3P-6WS5V']);
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire));
    await tester.pump(const Duration(milliseconds: 100));
    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();
    expect(find.text('K7M2Q-9XR4T'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text('Verify & Enable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(wire.bodies.last, {'token': '123456', 'withBackupCodes': true});
    expect(find.text('K7M2Q-9XR4T'), findsOneWidget);
    expect(find.text('B8N3P-6WS5V'), findsOneWidget);
    await tester.tap(find.text('I have kept them'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('K7M2Q-9XR4T'), findsNothing);
    expect(_switchValue(tester, 'Google Authenticator'), isTrue);
  });

  testWidgets('the switch moves only after the server confirms a code', (
    tester,
  ) async {
    final wire = _Wire();
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire));
    await tester.pump(const Duration(milliseconds: 100));

    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text('Verify & Enable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(wire.paths.any((p) => p.endsWith('/security/2fa/verify')), isTrue);
    expect(_switchValue(tester, 'Google Authenticator'), isTrue);
    expect(
      find.text('On — a code is required when you sign in'),
      findsOneWidget,
    );
  });

  testWidgets('a refused disable leaves 2FA on and says so', (tester) async {
    final wire = _Wire();
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire));
    await tester.pump(const Duration(milliseconds: 100));

    // Enable first, through the real path.
    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text('Verify & Enable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(_switchValue(tester, 'Google Authenticator'), isTrue);

    // Now try to turn it off; the server refuses.
    await _tapAuthenticatorSwitch(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '000000');
    await tester.tap(find.text('Turn off'));
    await tester.pump();
    // Snackbars queue, and this screen's own load notices can be ahead of the
    // refusal: give the queue time to reach the message under test.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(wire.paths.any((p) => p.endsWith('/security/2fa/disable')), isTrue);
    expect(
      _switchValue(tester, 'Google Authenticator'),
      isTrue,
      reason: 'a refused disable must not leave the screen claiming it is off',
    );
    expect(
      find.text('Invalid code'),
      findsOneWidget,
      reason: 'the server reason must reach the member',
    );
  });

  testWidgets('the PIN tile offers no removal it cannot perform', (
    tester,
  ) async {
    final wire = _Wire();
    _sizeForEverything(tester);
    await tester.pumpWidget(_host(wire, page: const AzamanPinScreen()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.enterText(find.byType(TextField).first, '1234');
    await tester.enterText(find.byType(TextField).at(1), '1234');
    await tester.tap(find.text('Set PIN').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Azaman PIN active'), findsOneWidget);
    expect(
      find.text('Remove'),
      findsNothing,
      reason: 'there is no /security/pin/remove endpoint to call',
    );
    expect(find.text('Change it below'), findsOneWidget);
    expect(wire.paths.any((p) => p.endsWith('/security/pin/set')), isTrue);
  });

  testWidgets(
    'rotating an existing PIN proves it in the SAME request that writes it',
    (tester) async {
      final wire = _Wire();
      _sizeForEverything(tester);
      await tester.pumpWidget(_host(wire, page: const AzamanPinScreen()));
      await tester.pump(const Duration(milliseconds: 100));

      // First enrolment: two fields, and no current PIN to prove.
      await tester.enterText(find.byType(TextField).first, '1234');
      await tester.enterText(find.byType(TextField).at(1), '1234');
      await tester.tap(find.text('Set PIN').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final enrolled = wire.bodies.where((b) => b.containsKey('pin')).last;
      expect(
        enrolled.containsKey('currentPin'),
        isFalse,
        reason: 'nothing exists yet to prove on first enrolment',
      );

      // Rotation: the second attempt carries the existing PIN in the write.
      wire.bodies.clear();
      wire.paths.clear();
      await tester.enterText(find.byType(TextField).at(0), '1234');
      await tester.enterText(find.byType(TextField).at(1), '5678');
      await tester.enterText(find.byType(TextField).at(2), '5678');
      await tester.tap(find.text('Set PIN').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final rotation = wire.bodies.where((b) => b.containsKey('pin')).last;
      expect(rotation['pin'], '5678');
      expect(
        rotation['currentPin'],
        '1234',
        reason:
            'the server verifies the old PIN inside the write, so the '
            'request must carry it',
      );
      expect(
        wire.paths.any((p) => p.endsWith('/security/pin/verify')),
        isFalse,
        reason:
            'a second verification path can disagree with the one that '
            'actually guards the write',
      );
    },
  );
}
