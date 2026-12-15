import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/services/api_client.dart';

Future<double> _balance() async {
  final res = await DemoServer.get('/auth/me/1');
  return (jsonDecode(res!.body)['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('a confirmed send lowers the balance and shows in history', () async {
    final before = await _balance();
    final res = await DemoServer.post('/friends/transfer/send', {
      'friendshipId': 101,
      'amount': 20.0,
    });
    expect(res!.statusCode, 200);
    expect(await _balance(), before - 20);
    final hist = jsonDecode((await DemoServer.get('/wallet/history'))!.body);
    expect(hist['history'].first['description'], 'Sent to Bella');
  });

  test('a failed send changes nothing', () async {
    final before = await _balance();
    DemoState.instance.failNext = true;
    await expectLater(
      DemoServer.post('/friends/transfer/send', {
        'friendshipId': 101,
        'amount': 20.0,
      }),
      throwsA(isA<ApiException>()),
    );
    expect(await _balance(), before);
  });

  test('too large a send is refused for low balance', () async {
    await expectLater(
      DemoServer.post('/friends/transfer/send', {
        'friendshipId': 101,
        'amount': 99999.0,
      }),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'INSUFFICIENT_FUNDS'),
      ),
    );
  });

  test('unverified account: limit on sends, no withdrawals', () async {
    DemoWallet.current.kyc = DemoKyc.unverified;
    await DemoServer.post('/friends/transfer/send', {
      'friendshipId': 101,
      'amount': 10.0,
    });
    await expectLater(
      DemoServer.post('/friends/transfer/send', {
        'friendshipId': 101,
        'amount': 500.0,
      }),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'KYC_REQUIRED'),
      ),
    );
    await expectLater(
      DemoServer.post('/wallet/withdraw', {'amount': 5.0}),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 's', 403)),
    );
    final kyc = jsonDecode((await DemoServer.get('/kyc/status'))!.body);
    expect(kyc['data']['status'], 'UNVERIFIED');
  });

  test('a deposit lands only once it has settled', () async {
    final before = await _balance();
    await DemoServer.post('/deposit/fiat/initiate/moolre', {
      'amountGhs': 154.2,
    });
    expect(await _balance(), before);
    final w = DemoWallet.current;
    w.deposits.single.settled = false;
    DemoWallet.current.deposits.clear();
    w.deposits.add(
      DemoDeposit(
        'DEP-1',
        154.2,
        DateTime.now().subtract(const Duration(seconds: 1)),
      ),
    );
    expect(await _balance(), closeTo(before + 10, 0.001));
  });

  kycFlowTests();

  test('reset restores the balance', () async {
    await DemoServer.post('/friends/transfer/send', {
      'friendshipId': 101,
      'amount': 20.0,
    });
    DemoState.instance.reset();
    expect(await _balance(), 12450.0);
  });
}

void kycFlowTests() {
  test('KYC form: pending now, verified once the server finishes', () async {
    DemoState.instance.reset();
    DemoWallet.current.kyc = DemoKyc.unverified;
    await DemoServer.post('/kyc/initialize', {
      'firstName': 'Kwame',
      'lastName': 'Mensah',
      'idType': 'passport',
      'idNumber': 'G1234567',
      'dob': '1990-01-01',
    });
    var s = jsonDecode((await DemoServer.get('/kyc/status'))!.body);
    expect(s['kyc']['status'], 'PENDING');
    expect(s['kyc']['idNumber'], endsWith('567'));
    DemoWallet.current.kycVerifyAt = DateTime.now().subtract(
      const Duration(seconds: 1),
    );
    s = jsonDecode((await DemoServer.get('/kyc/status'))!.body);
    expect(s['kyc']['status'], 'VERIFIED');
  });
}
