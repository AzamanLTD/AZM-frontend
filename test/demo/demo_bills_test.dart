import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/services/bills/demo_bills_gateway.dart';

Future<double> _balance() async {
  final res = await DemoServer.get('/auth/me/1');
  return (jsonDecode(res!.body)['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoBillsGateway.providerAnswers = const Duration(seconds: 6);
    DemoBillsGateway.personAnswers = const Duration(seconds: 15);
  });

  test(
    'the live demo opens with a saved meter and a request waiting',
    () async {
      final g = DemoBillsGateway.session();
      final hub = await g.hub();
      expect(hub.savedAccounts.single.id, 'acct-1');
      expect(hub.requests.single.state, BillRequestState.pending);
      expect(hub.requests.single.isIncoming, isTrue);
    },
  );

  test(
    'a payment takes the money at the answer and is held until the provider confirms',
    () async {
      final g = DemoBillsGateway.session();
      final before = await _balance();
      final quote = await g.quote(accountId: 'acct-1');
      final receipt = await g.pay(quoteId: quote.quoteId);
      expect(receipt.state, BillPaymentState.processing);
      expect(receipt.reference, isNull);
      expect(await _balance(), lessThan(before));
      expect(
        (await g.hub()).recentPayments.first.state,
        BillPaymentState.processing,
      );

      DemoBillsGateway.providerAnswers = Duration.zero;
      final again = DemoBillsGateway.session();
      final q2 = await again.quote(accountId: 'acct-1');
      await again.pay(quoteId: q2.quoteId);
      final settled = (await again.hub()).recentPayments;
      expect(settled.first.state, BillPaymentState.paid);
      expect(settled.first.reference, isNotNull);
    },
  );

  test('a failed or offline payment changes nothing', () async {
    final g = DemoBillsGateway.session();
    final quote = await g.quote(accountId: 'acct-1');
    final before = await _balance();
    DemoState.instance.failNext = true;
    await expectLater(g.pay(quoteId: quote.quoteId), throwsA(anything));
    DemoState.instance.network = DemoNetwork.offline;
    await expectLater(
      g.pay(quoteId: quote.quoteId),
      throwsA(isA<http.ClientException>()),
    );
    DemoState.instance.network = DemoNetwork.normal;
    expect(await _balance(), before);
    expect((await g.hub()).recentPayments, isEmpty);
  });

  test(
    'a request to Ibrah is declined and to Bella is paid, each on its own clock',
    () async {
      DemoBillsGateway.personAnswers = Duration.zero;
      DemoBillsGateway.providerAnswers = Duration.zero;
      final g = DemoBillsGateway.session();
      final ibrah = await g.sendRequest(
        accountId: 'acct-1',
        recipientName: 'Ibrah',
        amount: 50,
      );
      expect(ibrah.state, BillRequestState.pending);
      final bella = await g.sendRequest(
        accountId: 'acct-1',
        recipientName: 'Bella',
        amount: 50,
      );
      var list = await g.requests();
      expect(
        list.firstWhere((r) => r.id == ibrah.id).state,
        BillRequestState.declined,
      );
      expect(
        list.firstWhere((r) => r.id == bella.id).state,
        BillRequestState.acceptedAwaitingPayment,
      );
      list = await g.requests();
      expect(
        list.firstWhere((r) => r.id == bella.id).state,
        BillRequestState.paid,
      );
    },
  );

  test(
    'accepting a request is not paying: the wallet moves when the payment lands',
    () async {
      final g = DemoBillsGateway.session();
      final before = await _balance();
      final updated = await g.respondToRequest(
        requestId: 'req-demo-in',
        accept: true,
      );
      expect(updated.state, BillRequestState.acceptedAwaitingPayment);
      expect(await _balance(), before);
      DemoBillsGateway.providerAnswers = Duration.zero;
      // The timer was set with the old delay; wait it out through a new session.
      await Future<void>.delayed(const Duration(seconds: 7));
      final r = (await g.requests()).firstWhere((r) => r.id == 'req-demo-in');
      expect(r.state, BillRequestState.paid);
      expect(await _balance(), lessThan(before));
      await expectLater(
        g.respondToRequest(requestId: 'req-demo-in', accept: false),
        throwsA(isA<BillsUnavailableException>()),
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('reset forgets the payments', () async {
    final g = DemoBillsGateway.session();
    final quote = await g.quote(accountId: 'acct-1');
    await g.pay(quoteId: quote.quoteId);
    DemoState.instance.reset();
    expect((await g.hub()).recentPayments, isEmpty);
  });
}
