// =============================================================================
// AZAMAN — PAY SCREEN MODES (Send / Request / Split / Pay for me)
//
// One screen, four intents. Send is covered by the composer suites; this file
// covers what is new:
//   • the mode switch, and that request modes are cedi-only
//   • Request, Split and Pay for me create DIRECT payment requests with the
//     exact two-decimal GHS contract, and only show "Requested" after the
//     server confirmed every one of them
//   • a failure never shows done; a partial split failure names who is
//     missing and a retry skips the requests that already exist
//   • favourites persist and are shown first
//   • the note sheet, and the "paying from" line that only exists with a
//     real choice
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/favourite_recipients_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/payment_request_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/send/paying_from_line.dart';
import 'package:azaman/widgets/send/request_widgets.dart';

const _storageChannel = MethodChannel(
  'plugins.it_nomads.com/flutter_secure_storage',
);

class _FixedAuth extends AuthProvider {
  _FixedAuth(this.sessionUser);
  final User sessionUser;

  @override
  User? get user => sessionUser;

  @override
  Future<void> fetchUserDetails() async {}
}

class _Friends extends FriendProvider {
  _Friends(super.ref) {
    friends = [
      {
        'friendshipId': 'fs-1',
        'friend': {'id': 101, 'username': 'ama', 'displayName': 'Ama Mensah'},
      },
      {
        'friendshipId': 'fs-2',
        'friend': {'id': 102, 'username': 'kojo', 'displayName': 'Kojo Annan'},
      },
    ];
    isLoading = false;
  }

  @override
  Future<void> refreshAll() async {}
}

class _RequestApi extends ApiClient {
  final List<Map<String, dynamic>> bodies = [];

  /// Usernames-by-userId that fail with a server error.
  final Set<String> failFor = {};

  /// The server creates a LINK request but returns no link.
  bool linkWithoutUrl = false;

  @override
  Future<http.Response> postFinancial(
    String path,
    Map<String, dynamic> requestBody, {
    required String operationType,
    FinancialOperationRef? ref,
    bool requireAuth = true,
    Map<String, String>? headers,
    bool failClosedOnPendingFingerprintChange = false,
  }) async {
    bodies.add(Map<String, dynamic>.from(requestBody));
    if (failFor.contains(requestBody['recipientUserId'])) {
      return http.Response(
        jsonEncode({'message': 'Try again shortly.'}),
        503,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(
      jsonEncode({
        'data': {
          'request': {
            'id': 'req-${bodies.length}',
            'status': 'PENDING',
            if (requestBody['requestMode'] == 'LINK' && !linkWithoutUrl)
              'shareUrl': 'https://pay.azaman.test/request/req-${bodies.length}',
          },
        },
      }),
      201,
      headers: {'content-type': 'application/json'},
    );
  }
}

User _user() => User(
  id: '7',
  username: 'me',
  email: 'me@example.com',
  token: 'tok',
  role: 'USER',
  azamanId: 'AZM-999999999',
  availableBalance: 50.0,
);

Future<_RequestApi> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 920);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({'azaman_theme': 1});
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_storageChannel, (call) async {
        if (call.method == 'read') return 'mock-token';
        return null;
      });
  final api = _RequestApi();
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _FixedAuth(_user())),
        friendProvider.overrideWith((ref) => _Friends(ref)),
        themeProvider.overrideWith((ref) => tp),
        apiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: SendMoneyScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.descendant(
    of: find.byType(AmountKeypad),
    matching: find.text(key),
  );
  await tester.tap(finder.first, warnIfMissed: false);
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final k in digits.split('')) {
    await _tapKey(tester, k);
  }
}

Future<void> _mode(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(ValueKey('pay-mode-$name')));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the mode switch offers the four intents and defaults to Send', (
    tester,
  ) async {
    await _pump(tester);
    for (final name in ['send', 'request', 'split', 'payForMe']) {
      expect(find.byKey(ValueKey('pay-mode-$name')), findsOneWidget);
    }
    // Send keeps its Review action and the twin Request pill.
    expect(find.byKey(const ValueKey('send-cta-Review')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('send-cta-switch-request')),
      findsOneWidget,
    );
  });

  testWidgets('Request mode is cedi only and creates one exact request', (
    tester,
  ) async {
    final api = await _pump(tester);
    await _mode(tester, 'request');

    // No wheel: the cedi is the money. The action names what it will do.
    expect(find.byKey(const ValueKey('send-cta-Review')), findsNothing);
    expect(find.byKey(const ValueKey('send-cta-Request')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pumpAndSettle();
    await _type(tester, '12');
    await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
    await tester.pumpAndSettle();

    expect(api.bodies, [
      {
        'amount': '12.00',
        'currency': 'GHS',
        'requestMode': 'DIRECT',
        'recipientUserId': '101',
      },
    ]);
    expect(find.byKey(const ValueKey('send-success-title')), findsOneWidget);
    expect(find.text('Requested'), findsOneWidget);
    // It moved no money, and says so.
    expect(find.textContaining('Nothing has moved yet'), findsOneWidget);
  });

  testWidgets('a failed request never shows as done', (tester) async {
    final api = await _pump(tester);
    api.failFor.add('101');
    await _mode(tester, 'request');
    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pumpAndSettle();
    await _type(tester, '5');
    await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('send-success-title')), findsNothing);
    expect(find.textContaining('Try again shortly.'), findsOneWidget);
  });

  testWidgets('Pay for me asks the one friend for the whole amount', (
    tester,
  ) async {
    final api = await _pump(tester);
    await _mode(tester, 'payForMe');
    await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
    await tester.pumpAndSettle();
    await _type(tester, '30');
    await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
    await tester.pumpAndSettle();

    expect(api.bodies.single['amount'], '30.00');
    expect(api.bodies.single['recipientUserId'], '102');
    expect(find.textContaining('to pay for you'), findsOneWidget);
  });

  testWidgets('Split asks each friend for an equal share, you included', (
    tester,
  ) async {
    final api = await _pump(tester);
    await _mode(tester, 'split');
    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
    await tester.pump();
    await _type(tester, '12');

    // 12 split three ways (two friends and you).
    expect(
      (tester.widget(find.byKey(const ValueKey('split-share-line'))) as Text)
          .data,
      '${AzMoney.ghs(4)} each',
    );
    await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
    await tester.pumpAndSettle();

    expect(api.bodies.map((b) => b['recipientUserId']), ['101', '102']);
    expect(api.bodies.every((b) => b['amount'] == '4.00'), isTrue);
    expect(find.text('Requested'), findsOneWidget);
  });

  testWidgets(
    'a partial split failure names who is missing and the retry skips the '
    'requests that already exist',
    (tester) async {
      final api = await _pump(tester);
      api.failFor.add('102');
      await _mode(tester, 'split');
      await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
      await tester.pump();
      await _type(tester, '12');
      await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('send-success-title')), findsNothing);
      expect(find.textContaining('Asked 1 of 2'), findsOneWidget);
      expect(find.textContaining('Kojo Annan'), findsWidgets);

      api.failFor.clear();
      await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
      await tester.pumpAndSettle();

      // Ama was asked once; only Kojo is retried.
      expect(api.bodies.map((b) => b['recipientUserId']), [
        '101',
        '102',
        '102',
      ]);
      expect(find.text('Requested'), findsOneWidget);
    },
  );

  testWidgets('the note sheet writes the line under the amount', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('For what?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pay-note-line')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('pay-note-field')),
      'Lunch',
    );
    await tester.tap(find.byKey(const ValueKey('pay-note-emoji-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pay-note-save')));
    await tester.pumpAndSettle();
    expect(find.text('Lunch🍽️'), findsOneWidget);

    // Requests carry no note on the server, so the line is not offered.
    await _mode(tester, 'request');
    expect(find.byKey(const ValueKey('pay-note-line')), findsNothing);
  });

  testWidgets('starring a friend persists and puts them first', (tester) async {
    await _pump(tester);
    // Starring Kojo (second friend) moves him to the head of the rail.
    await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('send-recipient-star')));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('azm_favourite_recipients_AZM-999999999');
    expect(stored, isNotNull);
    expect(jsonDecode(stored!), ['kojo']);

    // Clearing the person brings the rail back, favourite first, starred.
    await tester.tap(find.byKey(const ValueKey('send-recipient-clear')));
    await tester.pumpAndSettle();
    final kojo = tester.getTopLeft(
      find.byKey(const ValueKey('send-recent-kojo')),
    );
    final ama = tester.getTopLeft(
      find.byKey(const ValueKey('send-recent-ama')),
    );
    expect(kojo.dx, lessThan(ama.dx));
  });

  test('favourites survive a restart, case-insensitively', () async {
    SharedPreferences.setMockInitialValues({});
    final first = FavouriteRecipients('scope');
    await first.toggle('Ama');
    expect(first.isFavourite('ama'), isTrue);

    final second = FavouriteRecipients('scope');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(second.state, {'ama'});
    await second.toggle('AMA');
    expect(second.state, isEmpty);
  });

  test('equal shares never ask for more than the bill', () {
    expect(PaymentRequestService.shareOf(12, 2), 4.00);
    expect(PaymentRequestService.shareOf(10, 2), 3.33);
    expect(PaymentRequestService.shareOf(0.02, 2), 0.00);
    expect(PaymentRequestService.shareOf(9, 0), 9);
  });

  testWidgets('"paying from" exists only when there is a real choice', (
    tester,
  ) async {
    Widget host(List<PaySource> sources) => MaterialApp(
      home: Scaffold(
        body: PayingFromLine(
          sources: sources,
          selectedId: 'balance',
          onChanged: (_) {},
          muted: Colors.grey,
        ),
      ),
    );
    await tester.pumpWidget(host(const [PaySource('balance', 'Azaman balance')]));
    expect(find.byKey(const ValueKey('paying-from-line')), findsNothing);

    await tester.pumpWidget(
      host(const [
        PaySource('balance', 'Azaman balance'),
        PaySource('card', 'Card'),
      ]),
    );
    expect(find.text('From Azaman balance · change'), findsOneWidget);
  });

  testWidgets('Request link creates a LINK request and shows the QR sheet', (
    tester,
  ) async {
    final api = await _pump(tester);
    await _mode(tester, 'request');
    await _type(tester, '20');
    await tester.tap(find.byKey(const ValueKey('send-cta-link')));
    await tester.pumpAndSettle();

    expect(api.bodies.single, {
      'amount': '20.00',
      'currency': 'GHS',
      'requestMode': 'LINK',
    });
    expect(find.byKey(const ValueKey('request-link-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('request-link-qr')), findsOneWidget);
    expect(
      find.text('https://pay.azaman.test/request/req-1'),
      findsOneWidget,
    );
    // Reason chips only shape the share message.
    await tester.tap(find.byKey(const ValueKey('request-reason-Rent')));
    await tester.pump();
    expect(
      requestShareMessage(url: 'https://x.test/r', reason: 'Rent'),
      'Pay my request for rent on Azaman: https://x.test/r',
    );
    expect(
      requestShareMessage(url: 'https://x.test/r'),
      'Pay my request on Azaman: https://x.test/r',
    );
  });

  testWidgets('a link the server did not issue is never shown', (tester) async {
    final api = await _pump(tester);
    api.linkWithoutUrl = true;
    await _mode(tester, 'request');
    await _type(tester, '20');
    await tester.tap(find.byKey(const ValueKey('send-cta-link')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('request-link-sheet')), findsNothing);
    expect(find.textContaining('did not return its share link'), findsOneWidget);
  });

  testWidgets('Split amounts can be set per person and never exceed the bill', (
    tester,
  ) async {
    final api = await _pump(tester);
    await _mode(tester, 'split');
    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
    await tester.pump();
    await _type(tester, '30');

    expect(find.byKey(const ValueKey('split-shares')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('split-share-ama')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('share-amount-field')),
      '15',
    );
    await tester.tap(find.byKey(const ValueKey('share-amount-save')));
    await tester.pumpAndSettle();

    // 30 - 15 left for Kojo and you: 7.50 each.
    await tester.tap(find.byKey(const ValueKey('send-cta-Request')));
    await tester.pumpAndSettle();
    expect(
      {for (final b in api.bodies) b['recipientUserId']: b['amount']},
      {'101': '15.00', '102': '7.50'},
    );
    expect(find.text('Requested'), findsOneWidget);
  });

  test('splitShares rejects amounts that do not fit the bill', () {
    expect(
      PaymentRequestService.splitShares(
        total: 10,
        keys: ['a', 'b'],
        overrides: {'a': 12},
      ),
      isNull,
    );
    expect(
      PaymentRequestService.splitShares(
        total: 10,
        keys: ['a', 'b'],
        overrides: {'a': 5, 'b': 5},
      ),
      {'a': 5.0, 'b': 5.0},
    );
    expect(
      PaymentRequestService.splitShares(total: 0.02, keys: ['a', 'b']),
      isNull,
    );
  });
}
