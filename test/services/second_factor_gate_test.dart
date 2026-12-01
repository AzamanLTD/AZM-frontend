// The shared second factor for money that leaves an account.
//
// Every listed flow goes through ApiClient.post / put, so these tests drive
// the real client against a MockClient that answers the way AZM-backend does:
//
//   * require2FA (step-up enforcement off): 401 PASSWORD_REQUIRED /
//     2FA_REQUIRED for a missing factor, a plain 401 for a wrong one,
//     409 TOTP_REPLAYED for a spent code, 503 TOTP_CLAIM_STORE_UNAVAILABLE.
//   * action-bound step-up (enforcement on): 401 STEP_UP_REQUIRED with the
//     server's action, POST /step-up/grant, retry with x-step-up-grant.
//
// What must hold: the prompt is asked once per action (again only with a
// reason), the factor the server asked for is sent, the retry is the SAME
// request (endpoint, body, Idempotency-Key), and every stop is truthful.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/vendor_dashboard.dart'
    show exactUsdcAmountText, vendorInternalTransferBody;
import 'package:azaman/screens/withdrawal_screen.dart'
    show
        isWalletTabMethod,
        payoutDestinationTypeFor,
        walletTabSelection,
        walletWithdrawalBody;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/amount_input.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

final _passwordRequired = _json(401, {
  'success': false,
  'code': 'PASSWORD_REQUIRED',
  'message': 'Password required to confirm this operation.',
});
final _codeRequired = _json(401, {
  'success': false,
  'code': '2FA_REQUIRED',
  'message': 'Two-factor authentication token required for this operation.',
});
final _wrongPassword = _json(401, {
  'success': false,
  'message': 'Invalid password.',
});

/// A scripted server: each request takes the next answer.
class _Server {
  _Server(this.answers);
  final List<http.Response> answers;
  final requests = <http.Request>[];

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    if (answers.isEmpty) fail('unexpected request ${request.url}');
    return answers.removeAt(0);
  });

  Map<String, dynamic> body(int i) =>
      jsonDecode(requests[i].body) as Map<String, dynamic>;
  String path(int i) => requests[i].url.path;
  String? key(int i) => requests[i].headers['Idempotency-Key'];
}

/// A fake prompt: answers in order, records what it was asked.
class _Prompt {
  _Prompt(this.answers);
  final List<SecondFactor?> answers;
  final asks = <SecondFactorAsk>[];

  Future<SecondFactor?> call(SecondFactorAsk ask) async {
    asks.add(ask);
    return answers.isEmpty ? null : answers.removeAt(0);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiClient.operationAccountOverride = () async => 'user-1';
  });

  tearDown(() {
    SecondFactorGate.uninstall();
    ApiClient.operationAccountOverride = null;
  });

  group('require2FA: the factor goes on a retry of the same request', () {
    test('fiat withdrawal: asks for the password once and retries with the '
        'same endpoint, body and Idempotency-Key', () async {
      final server = _Server([
        _passwordRequired,
        _json(202, {
          'success': true,
          'data': {'reference': 'WD-1'},
        }),
      ]);
      final prompt = _Prompt([const SecondFactor.password('hunter2')]);
      SecondFactorGate.install(prompt.call);
      final api = ApiClient(client: server.client);
      final ref = FinancialOperationRef();

      final response = await api.postFinancial(
        '/withdraw/fiat',
        {'amount': 12.5, 'recipientPhone': '0241234567', 'network': 'MTN'},
        operationType: 'withdrawal.fiat',
        ref: ref,
      );

      expect(response.statusCode, 202);
      expect(prompt.asks, hasLength(1), reason: 'asked once');
      expect(prompt.asks.single.kind, SecondFactorKind.password);
      expect(prompt.asks.single.title, 'Confirm your withdrawal');
      expect(prompt.asks.single.errorText, isNull);

      expect(server.requests, hasLength(2));
      expect(server.body(0).containsKey('password'), isFalse);
      expect(server.path(1), server.path(0));
      expect(server.key(1), server.key(0), reason: 'one operation, one key');
      expect(server.key(0), isNotEmpty);
      expect(server.body(1), {...server.body(0), 'password': 'hunter2'});
      expect(ref.operationId, isNull, reason: 'the 2xx retired it');
    });

    test('vendor transfer: an authenticator account sends totpToken, and '
        'the amount stays the exact string typed', () async {
      final server = _Server([
        _codeRequired,
        _json(200, {'success': true}),
      ]);
      final prompt = _Prompt([const SecondFactor.authenticator('123456')]);
      SecondFactorGate.install(prompt.call);
      final api = ApiClient(client: server.client);

      await api.postFinancial(
        '/wallet/internal-transfer',
        vendorInternalTransferBody(
          'TO_POOL',
          exactUsdcAmountText('0.12345678')!,
        ),
        operationType: 'vendor.wallet.internal-transfer',
      );

      expect(prompt.asks.single.kind, SecondFactorKind.authenticator);
      expect(prompt.asks.single.title, 'Confirm this transfer');
      expect(server.body(1), {
        'direction': 'TO_POOL',
        'amount': '0.12345678',
        'totpToken': '123456',
      });
      expect(server.key(1), server.key(0));
    });

    test('friend transfer: the send is confirmed and retried under the same '
        'durable key', () async {
      final server = _Server([
        _passwordRequired,
        _json(200, {'success': true, 'transferId': 'tr-1'}),
      ]);
      SecondFactorGate.install(
        _Prompt([const SecondFactor.password('pw')]).call,
      );
      final friends = FriendService.forTesting(
        ApiClient(client: server.client),
      );

      final result = await friends.sendFunds('fr-1', 5, 'lunch', 'token');

      expect(result['transferId'], 'tr-1');
      expect(server.path(1), endsWith('/api/friends/transfer/send'));
      expect(server.key(1), server.key(0));
      expect(server.body(1)['password'], 'pw');
      expect(
        server.body(1)['clientRequestId'],
        server.key(0),
        reason: 'the body identity is the same durable key',
      );
    });

    test('paying a friend request (PUT) carries the factor too', () async {
      final server = _Server([
        _passwordRequired,
        _json(200, {'ok': true}),
      ]);
      SecondFactorGate.install(
        _Prompt([const SecondFactor.password('pw')]).call,
      );
      final friends = FriendService.forTesting(
        ApiClient(client: server.client),
      );

      await friends.fulfillTransfer('tr-9', 'token');

      expect(server.requests.map((r) => r.method), ['PUT', 'PUT']);
      expect(server.path(1), endsWith('/api/friends/transfer/tr-9/fulfill'));
      expect(server.body(1), {'password': 'pw'});
    });

    test(
      'a wrong password asks again with the reason, then goes through',
      () async {
        final server = _Server([
          _passwordRequired,
          _wrongPassword,
          _json(200, {'success': true}),
        ]);
        final prompt = _Prompt([
          const SecondFactor.password('wrong'),
          const SecondFactor.password('right'),
        ]);
        SecondFactorGate.install(prompt.call);

        await ApiClient(client: server.client).postFinancial(
          '/vaults/v-1/break',
          {'confirmedBreak': true},
          operationType: 'vault.break.v-1',
        );

        expect(prompt.asks, hasLength(2));
        expect(prompt.asks[0].title, 'Confirm breaking this vault');
        expect(
          prompt.asks[1].errorText,
          'That password did not match. Try again.',
        );
        expect(server.body(2)['password'], 'right');
        expect({server.key(0), server.key(1), server.key(2)}, hasLength(1));
      },
    );

    test('an account that switched to an authenticator is asked for the '
        'code instead', () async {
      final server = _Server([
        _passwordRequired,
        _codeRequired,
        _json(200, {'success': true}),
      ]);
      final prompt = _Prompt([
        const SecondFactor.password('pw'),
        const SecondFactor.authenticator('654321'),
      ]);
      SecondFactorGate.install(prompt.call);

      await ApiClient(client: server.client).postFinancial(
        '/savings/goals/g-1/withdraw',
        {'amountGhs': 20},
        operationType: 'savings.withdraw',
      );

      expect(prompt.asks.map((a) => a.kind), [
        SecondFactorKind.password,
        SecondFactorKind.authenticator,
      ]);
      expect(prompt.asks[1].errorText, contains('authenticator'));
      expect(server.body(2)['totpToken'], '654321');
      expect(server.body(2).containsKey('password'), isFalse);
    });

    test('a spent authenticator code asks for the next one', () async {
      final server = _Server([
        _codeRequired,
        _json(409, {
          'success': false,
          'code': 'TOTP_REPLAYED',
          'message': 'This authenticator code has already been used.',
        }),
        _json(200, {'success': true}),
      ]);
      final prompt = _Prompt([
        const SecondFactor.authenticator('111111'),
        const SecondFactor.authenticator('222222'),
      ]);
      SecondFactorGate.install(prompt.call);

      await ApiClient(client: server.client).postFinancial('/p2p/complete', {
        'tradeId': '42',
      }, operationType: 'p2p.complete.42');

      expect(prompt.asks[0].title, 'Confirm the release');
      expect(prompt.asks[1].errorText, contains('already used'));
      expect(server.body(2)['totpToken'], '222222');
    });

    test(
      'closing the prompt on a new operation sends nothing more, says '
      'so, and retires it so a corrected request is not locked out',
      () async {
        final server = _Server([_passwordRequired]);
        SecondFactorGate.install(_Prompt([null]).call);
        final ref = FinancialOperationRef();

        final error = await ApiClient(client: server.client)
            .postFinancial(
              '/trades/accept',
              {'tradeId': '7'},
              operationType: 'trade.accept.7',
              ref: ref,
            )
            .then<Object?>((_) => null, onError: (Object e) => e);

        expect(error, isA<SecondFactorCancelled>());
        expect(server.requests, hasLength(1), reason: 'nothing sent again');
        expect(
          secondFactorStopText(error!),
          'Not confirmed, so nothing was sent.',
        );
        expect(
          ref.operationId,
          isNull,
          reason: 'its only request was refused before anything ran',
        );
      },
    );

    test('closing the prompt on a RESUMED operation keeps its key and says '
        'the earlier attempt is still unconfirmed', () async {
      var calls = 0;
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        calls++;
        // The first attempt's answer is lost; the retry is challenged.
        if (calls == 1) throw http.ClientException('connection reset');
        return _passwordRequired;
      });
      SecondFactorGate.install(_Prompt([null]).call);
      final api = ApiClient(client: client);
      final ref = FinancialOperationRef();
      final body = {'amount': 12.5, 'recipientPhone': '0241234567'};

      await expectLater(
        api.postFinancial(
          '/withdraw/fiat',
          body,
          operationType: 'withdrawal.fiat',
          ref: ref,
        ),
        throwsA(isA<http.ClientException>()),
      );
      final armed = ref.operationId;
      expect(armed, isNotNull);

      final error = await api
          .postFinancial(
            '/withdraw/fiat',
            body,
            operationType: 'withdrawal.fiat',
            ref: ref,
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SecondFactorCancelled>());
      expect(
        (error! as SecondFactorStop).message,
        contains('earlier attempt of the same action is still unconfirmed'),
      );
      expect(error.toString(), isNot(contains('nothing was sent')));
      expect(ref.operationId, armed, reason: 'only its own key can tell');
      expect(
        requests[1].headers['Idempotency-Key'],
        requests[0].headers['Idempotency-Key'],
      );
    });

    test('a friend transfer whose prompt was closed can be sent again with '
        'a different amount', () async {
      final server = _Server([
        _passwordRequired,
        _passwordRequired,
        _json(200, {'success': true}),
      ]);
      SecondFactorGate.install(
        _Prompt([null, const SecondFactor.password('pw')]).call,
      );
      final friends = FriendService.forTesting(
        ApiClient(client: server.client),
      );

      await expectLater(
        friends.sendFunds('fr-2', 5, null, 'token'),
        throwsA(isA<SecondFactorCancelled>()),
      );
      // Corrected amount: a new operation, not PendingFinancialOperation.
      await friends.sendFunds('fr-2', 7, null, 'token');

      expect(server.body(2)['amount'], 7);
      expect(server.body(2)['password'], 'pw');
      expect(server.key(1), isNot(server.key(0)));
    });

    test('a session refusal while the prompt is open is not called a wrong '
        'password', () async {
      final server = _Server([
        _passwordRequired,
        _json(401, {
          'success': false,
          'message': 'Not authorized, token failed',
        }),
      ]);
      final prompt = _Prompt([const SecondFactor.password('pw')]);
      SecondFactorGate.install(prompt.call);

      await expectLater(
        ApiClient(client: server.client).post('/vaults/v-2/break', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
      expect(prompt.asks, hasLength(1), reason: 'not asked again');
    });

    test('a verification outage is not retried and is told as nothing '
        'executed', () async {
      final server = _Server([
        _codeRequired,
        _json(503, {
          'success': false,
          'code': 'TOTP_CLAIM_STORE_UNAVAILABLE',
          'message': 'Two-factor verification is temporarily unavailable.',
        }),
      ]);
      final prompt = _Prompt([const SecondFactor.authenticator('123456')]);
      SecondFactorGate.install(prompt.call);

      final error = await ApiClient(client: server.client)
          .postFinancial('/escrow/fund', {
            'escrowId': 'e-1',
          }, operationType: 'escrow.fund.e-1')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(prompt.asks, hasLength(1), reason: 'no second ask');
      expect(prompt.asks.single.title, 'Confirm this payment');
      expect(error, isA<ApiException>());
      expect(
        moneyOutFailureText(error!, action: 'escrow funding'),
        contains('refused before anything ran'),
      );
    });

    test('a request that already carries a factor is left alone, even when '
        'the server asks for the other one', () async {
      final server = _Server([_codeRequired]);
      final prompt = _Prompt([const SecondFactor.authenticator('123456')]);
      SecondFactorGate.install(prompt.call);

      await expectLater(
        ApiClient(
          client: server.client,
        ).post('/marketplace/x/pay', {'password': 'asked-first'}),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', '2FA_REQUIRED'),
        ),
      );
      expect(prompt.asks, isEmpty, reason: 'its sender asks, not the gate');
      expect(server.requests, hasLength(1));
    });

    test('with no prompt installed the refusal reaches the caller', () async {
      final server = _Server([_passwordRequired]);

      await expectLater(
        ApiClient(client: server.client).post('/withdraw/fiat', {}),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'PASSWORD_REQUIRED',
          ),
        ),
      );
    });
  });

  group('action-bound step-up: a grant for exactly this action', () {
    final action = {
      'userId': '1',
      'actionType': 'WALLET_WITHDRAWAL',
      'routeScope': 'POST /api/wallet/withdraw',
      'method': 'POST',
      'path': '/api/wallet/withdraw',
      'currency': 'USDC',
      'amount': '25',
      'destination': '12345678',
      'resource': null,
      'idempotencyKey': 'k',
      'params': {
        'destinationType': 'BINANCE_PAY_ID',
        'networkPref': 'BINANCE_ID',
      },
    };
    http.Response challenge() => _json(401, {
      'success': false,
      'code': 'STEP_UP_REQUIRED',
      'actionType': 'WALLET_WITHDRAWAL',
      'actionDigest': 'digest-1',
      'action': action,
    });

    test('earns the grant with the factor the grant endpoint asks for and '
        'retries the same request with only the grant header added', () async {
      final server = _Server([
        challenge(),
        _passwordRequired,
        _json(201, {
          'success': true,
          'stepUpGrant': 'grant-token',
          'actionDigest': 'digest-1',
        }),
        _json(200, {
          'success': true,
          'withdrawal': {'id': 9},
        }),
      ]);
      final prompt = _Prompt([const SecondFactor.password('pw')]);
      SecondFactorGate.install(prompt.call);
      final body = walletWithdrawalBody(
        amount: '25',
        destination: '12345678',
        networkPref: 'BINANCE_ID',
      );

      await ApiClient(client: server.client).postFinancial(
        '/wallet/withdraw',
        body,
        operationType: 'withdrawal.wallet',
      );

      expect(prompt.asks, hasLength(1));
      expect(server.path(1), endsWith('/api/step-up/grant'));
      expect(server.body(1), {'action': action}, reason: 'verbatim, no factor');
      expect(server.body(2), {'action': action, 'password': 'pw'});
      expect(server.path(3), server.path(0));
      expect(server.key(3), server.key(0));
      expect(server.body(3), server.body(0), reason: 'no factor in the body');
      expect(server.requests[3].headers['x-step-up-grant'], 'grant-token');
      expect(server.requests[0].headers['x-step-up-grant'], isNull);
    });

    test('a grant for a different action is refused and the money request '
        'is not sent again', () async {
      final server = _Server([
        challenge(),
        _passwordRequired,
        _json(201, {
          'success': true,
          'stepUpGrant': 'grant-token',
          'actionDigest': 'some-other-digest',
        }),
      ]);
      SecondFactorGate.install(
        _Prompt([const SecondFactor.password('pw')]).call,
      );

      final error = await ApiClient(client: server.client)
          .postFinancial(
            '/wallet/withdraw',
            walletWithdrawalBody(
              amount: '25',
              destination: '12345678',
              networkPref: 'BINANCE_ID',
            ),
            operationType: 'withdrawal.wallet',
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SecondFactorNotVerified>());
      expect(server.requests, hasLength(3));
      expect(secondFactorStopText(error!), contains('this was not sent'));
    });

    test('a wrong password at the grant endpoint asks again', () async {
      final server = _Server([
        challenge(),
        _passwordRequired,
        _wrongPassword,
        _json(201, {'stepUpGrant': 'g', 'actionDigest': 'digest-1'}),
        _json(200, {'success': true}),
      ]);
      final prompt = _Prompt([
        const SecondFactor.password('no'),
        const SecondFactor.password('yes'),
      ]);
      SecondFactorGate.install(prompt.call);

      await ApiClient(client: server.client).postFinancial('/wallet/withdraw', {
        'amount': '1',
        'destination': '0241234567',
        'destinationType': 'MOMO',
      }, operationType: 'withdrawal.wallet');

      expect(
        prompt.asks[1].errorText,
        'That password did not match. Try again.',
      );
      expect(server.requests[4].headers['x-step-up-grant'], 'g');
    });

    test('a rejected grant at execution is told as nothing executed', () {
      final text = secondFactorStopText(
        ApiException(message: 'x', statusCode: 409, code: 'STEP_UP_REJECTED'),
      );
      expect(text, contains('refused before anything ran'));
    });
  });

  group('withdrawal destinations and amounts', () {
    test('a saved Binance Pay ID or MoMo number states its type; an address '
        'with an unambiguous format does not', () {
      expect(payoutDestinationTypeFor('BINANCE_ID'), 'BINANCE_PAY_ID');
      expect(payoutDestinationTypeFor('Binance Pay'), 'BINANCE_PAY_ID');
      expect(payoutDestinationTypeFor('MTN_MOMO'), 'MOMO');
      expect(payoutDestinationTypeFor('TELECEL_CASH'), 'MOMO');
      expect(payoutDestinationTypeFor('VODAFONE_CASH'), 'MOMO');
      expect(payoutDestinationTypeFor('AIRTELTIGO'), 'MOMO');
      expect(payoutDestinationTypeFor('MTN MoMo'), 'MOMO');
      expect(payoutDestinationTypeFor('TRC20'), isNull);
      expect(payoutDestinationTypeFor('ERC20_BEP20'), isNull);
      expect(payoutDestinationTypeFor(null), isNull);
    });

    test('the wallet tab only offers, and so only pays, the crypto rows it '
        'shows; a saved MoMo row is never a hidden destination', () {
      expect(isWalletTabMethod({'network': 'BINANCE_ID'}), isTrue);
      expect(isWalletTabMethod({'network': 'TRC20'}), isTrue);
      expect(isWalletTabMethod({'network': 'ERC20_BEP20'}), isTrue);
      expect(isWalletTabMethod({'network': 'MTN_MOMO'}), isFalse);
      expect(isWalletTabMethod({'network': 'TELECEL_CASH'}), isFalse);
      expect(isWalletTabMethod({'provider': 'MTN MoMo'}), isFalse);
    });

    test('the wallet withdrawal body sends the amount as typed and the '
        'destination type', () {
      expect(
        walletWithdrawalBody(
          amount: AmountInput.wireAmount('12.')!,
          destination: '87654321',
          networkPref: 'BINANCE_ID',
        ),
        {
          'amount': '12',
          'destination': '87654321',
          'networkPref': 'BINANCE_ID',
          'destinationType': 'BINANCE_PAY_ID',
        },
      );
      expect(
        walletWithdrawalBody(
          amount: '5.25',
          destination: 'TXYZ',
          networkPref: 'TRC20',
        ).containsKey('destinationType'),
        isFalse,
      );
    });

    test('the wallet tab selects a wallet it shows, never a MoMo row that '
        'comes first in the saved list', () {
      final momo = {'network': 'MTN_MOMO', 'address': '0241234567'};
      final binance = {'network': 'BINANCE_ID', 'address': '87654321'};
      final trc = {'network': 'TRC20', 'address': 'T' * 34};

      expect(walletTabSelection([momo, binance, trc]), same(binance));
      expect(
        walletTabSelection([momo, binance, trc], draftAddress: 'T' * 34),
        same(trc),
      );
      expect(
        walletTabSelection([momo, binance], draftAddress: '0241234567'),
        same(binance),
        reason: 'a draft naming a MoMo row does not select it here',
      );
      expect(walletTabSelection([momo]), isNull);
    });

    test('amounts are exact strings, never a rounded double', () {
      expect(AmountInput.wireAmount('0.05'), '0.05');
      expect(AmountInput.wireAmount('0.'), isNull);
      expect(AmountInput.wireAmount(''), isNull);
      expect(exactUsdcAmountText(' 10.5 '), '10.5');
      expect(exactUsdcAmountText('.5'), '0.5');
      expect(exactUsdcAmountText('3.'), '3');
      expect(exactUsdcAmountText('0.123456789'), isNull, reason: '> 8 dp');
      expect(exactUsdcAmountText('1e3'), isNull);
      expect(exactUsdcAmountText('0.00'), isNull);
      expect(exactUsdcAmountText('-1'), isNull);
    });
  });

  group('what each flow says when a request did not go through', () {
    String text(Object e, {bool sameKeyRetry = true}) => moneyOutFailureText(
      e,
      action: 'withdrawal',
      sameKeyRetry: sameKeyRetry,
    );

    test('a refusal is the server\'s own words', () {
      expect(
        text(ApiException(message: 'Insufficient balance.', statusCode: 400)),
        'Insufficient balance.',
      );
    });

    test('an answer that leaves the outcome open is never a failure', () {
      for (final e in [
        ApiException(message: 'Internal error', statusCode: 500),
        ApiException(
          message: 'busy',
          statusCode: 409,
          code: 'IDEMPOTENCY_IN_PROGRESS',
        ),
        ApiException(message: 'Slow down', statusCode: 429),
      ]) {
        expect(
          text(e),
          startsWith(
            'We could not confirm whether the '
            'withdrawal went through.',
          ),
          reason: '${e.statusCode}',
        );
      }
    });

    test('a 5xx that says nothing ran is the server\'s words', () {
      expect(
        text(
          ApiException(
            message: 'Rate unavailable. Nothing was deducted.',
            statusCode: 503,
          ),
        ),
        'Rate unavailable. Nothing was deducted.',
      );
    });

    test('a lost answer promises a same-key retry only where it holds', () {
      expect(
        text(TimeoutException('t')),
        contains('reuses the same safety key'),
      );
      expect(
        text(http.ClientException('reset'), sameKeyRetry: false),
        contains('Check your history before trying again.'),
      );
      expect(
        text(const FormatException('bad json')),
        allOf(contains('could not confirm'), isNot(contains('safety key'))),
        reason: 'an unreadable 2xx already retired the key',
      );
    });
  });

  test('the prompt title follows the money route', () {
    expect(
      secondFactorPurposeFor('/withdraw/ghs').title,
      'Confirm your withdrawal',
    );
    expect(
      secondFactorPurposeFor('/friends/transfer/send').actionLabel,
      'Send',
    );
    expect(
      secondFactorPurposeFor('/trades/initiate').title,
      'Confirm this trade',
    );
    expect(
      secondFactorPurposeFor('/escrow/satisfy').title,
      'Confirm the release',
    );
    expect(
      secondFactorPurposeFor('/something/else').title,
      'Confirm it is you',
    );
  });
}
