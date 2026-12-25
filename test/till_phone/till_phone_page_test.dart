// The customer's side of a till: the code turns into the basket and the basket
// into the receipt on one page; nothing is called paid before the server says
// so; and "Not mine" lets go at once.

import 'package:azaman/services/socket_service.dart';
import 'package:azaman/till_phone/till_paper.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/till_phone/till_phone_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/till_phone_server.dart';

Future<TillSocket> _show(
  WidgetTester tester,
  TillPhoneServer server,
  Widget page, {
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  final socket = TillSocket();
  addTearDown(socket.close);
  await showPage(
    tester,
    server,
    page,
    text: text,
    size: size,
    more: [socketServiceProvider.overrideWithValue(socket)],
  );
  await settle(tester);
  return socket;
}

/// The page goes, so none of its timers is left.
Future<void> _leave(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

String _words(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data!;

void main() {
  testWidgets('the code, then the basket, then the receipt on one page', (
    tester,
  ) async {
    final server = TillPhoneServer();
    final socket = await _show(tester, server, const TillPhonePage());
    expect(_words(tester, 'shopping-code-digits'), '482 067');
    expect(find.textContaining('Nothing is paid with this code'), findsOne);

    socket.basket(server.basket(revision: 0));
    await settle(tester);
    expect(byKey('shopping-code-digits'), findsNothing);
    expect(_words(tester, 'till-phone-title'), "Ama's Shop");
    expect(_words(tester, 'till-phone-state'), 'Live');
    expect(byKey('till-basket-empty'), findsOne);

    server.lines = [('Butter bread', 2, '36.00'), ('Fresh milk', 1, '24.50')];
    server.total = '60.50';
    socket.basket(server.basket(revision: 1));
    await settle(tester);
    expect(find.text('Butter bread'), findsOne);
    expect(_words(tester, 'till-total'), 'GH₵\u00a060.50');
    expect(find.text('Paid'), findsNothing);

    server.status = 'DONE';
    socket.basket(server.basket(revision: 1));
    await settle(tester);
    expect(_words(tester, 'till-phone-state'), 'Paid');
    expect(_words(tester, 'till-receipt-number'), 'AZM-20261225-000418206');
    expect(byKey('till-stamp-PAID'), findsOne);
    expect(find.text('Change'), findsOne);
    expect(byKey('till-not-mine'), findsNothing);
    expect(byKey('till-receipt-share'), findsOne);
    expect(byKey('till-phone-done'), findsOne);
    await _leave(tester);
  });

  testWidgets('what is taken off is struck through and not counted', (
    tester,
  ) async {
    final server = TillPhoneServer()
      ..lines = [('Butter bread', 1, '18.00')]
      ..total = '18.00'
      ..off = [('Bath soap', 1)];
    await _show(tester, server, const TillPhonePage.basket('k1'));
    expect(find.text('Taken off'), findsOne);
    final off = tester.widget<Text>(find.text('Bath soap'));
    expect(off.style?.decoration, TextDecoration.lineThrough);
    expect(_words(tester, 'till-total'), 'GH₵\u00a018.00');
    await _leave(tester);
  });

  testWidgets('a message that comes late changes nothing', (tester) async {
    final server = TillPhoneServer()
      ..lines = [('Rice', 3, '60.00')]
      ..total = '60.00'
      ..revision = 5;
    final socket = await _show(
      tester,
      server,
      const TillPhonePage.basket('k1'),
    );
    server.total = '20.00';
    socket.basket(server.basket(revision: 4));
    socket.basket({...server.basket(revision: 9), 'id': 'another'});
    await settle(tester);
    expect(_words(tester, 'till-total'), 'GH₵\u00a060.00');
    await _leave(tester);
  });

  testWidgets('"Not mine" goes back to the code and says what happened', (
    tester,
  ) async {
    final server = TillPhoneServer();
    await _show(tester, server, const TillPhonePage.basket('k1'));
    await tapKey(tester, 'till-not-mine');
    expect(server.last.path, '/me/shopping-code');
    expect(
      server.said[server.said.length - 2].path,
      '/me/till-baskets/k1/not-mine',
    );
    expect(byKey('shopping-code-digits'), findsOne);
    expect(find.textContaining('no longer sees you'), findsOne);
    await _leave(tester);
  });

  testWidgets('"Not mine" a moment too late shows the receipt', (tester) async {
    final server = TillPhoneServer();
    await _show(tester, server, const TillPhonePage.basket('k1'));
    server.paidMeanwhile = true;
    await tapKey(tester, 'till-not-mine');
    await settle(tester);
    expect(byKey('till-stamp-PAID'), findsOne);
    await _leave(tester);
  });

  testWidgets('asked by number: nothing of the basket before the yes', (
    tester,
  ) async {
    final server = TillPhoneServer()..status = 'ASKING';
    await _show(tester, server, const TillPhonePage.basket('k1'));
    expect(byKey('till-question'), findsOne);
    expect(byKey('till-total'), findsNothing);
    server
      ..lines = [('Rice', 1, '20.00')]
      ..total = '20.00';
    await tapKey(tester, 'till-yes');
    expect(server.last.path, '/me/till-baskets/k1/yes');
    expect(_words(tester, 'till-total'), 'GH₵\u00a020.00');
    await _leave(tester);
  });

  testWidgets(
    'no line: it says that this is the last it saw, then catches up',
    (tester) async {
      final server = TillPhoneServer()
        ..lines = [('Rice', 1, '20.00')]
        ..total = '20.00';
      final socket = await _show(
        tester,
        server,
        const TillPhonePage.basket('k1'),
      );
      server.away = true;
      socket.drop();
      await settle(tester);
      expect(_words(tester, 'till-phone-state'), 'Waiting');
      expect(find.textContaining('what we last saw'), findsOne);
      expect(find.text('Paid'), findsNothing);

      server
        ..away = false
        ..status = 'DONE';
      socket.back();
      await settle(tester);
      expect(_words(tester, 'till-phone-state'), 'Paid');
      await _leave(tester);
    },
  );

  testWidgets('with the live line down the page asks by itself', (
    tester,
  ) async {
    final server = TillPhoneServer();
    final socket = await _show(tester, server, const TillPhonePage());
    socket.isConnected = false;
    server.openNow = true;
    // The page counts real seconds between two looks.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4100)),
    );
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(byKey('till-not-mine'), findsOne);
    await _leave(tester);
  });

  testWidgets('no code: it says why and can be tried again', (tester) async {
    final server = TillPhoneServer()..away = true;
    await _show(tester, server, const TillPhonePage());
    expect(byKey('till-phone-fault'), findsOne);
    expect(byKey('shopping-code-digits'), findsNothing);
    server.away = false;
    await tapKey(tester, 'till-phone-again');
    expect(byKey('shopping-code-digits'), findsOne);
    await _leave(tester);
  });

  testWidgets('a sale the shop took back says so and is not called paid', (
    tester,
  ) async {
    final server = TillPhoneServer()..receiptStatus = 'TAKEN_BACK';
    await _show(tester, server, const TillPhonePage.receipt('s1'));
    expect(byKey('till-stamp-TAKEN BACK'), findsOne);
    expect(byKey('till-receipt-back'), findsOne);
    expect(find.text('Was paid'), findsOne);
    expect(find.text('Paid'), findsNothing);
    await _leave(tester);
  });

  testWidgets('a testing business: a test, and never "Paid"', (tester) async {
    final server = TillPhoneServer()..testing = true;
    await _show(tester, server, const TillPhonePage.receipt('s1'));
    expect(byKey('till-stamp-TEST'), findsOne);
    expect(byKey('till-receipt-test'), findsOne);
    expect(find.text('Paid'), findsNothing);
    expect(byKey('till-phone-state'), findsNothing);
    expect(find.text('Testing'), findsWidgets);
    await _leave(tester);
  });

  testWidgets('a scanned link is kept only when they say so', (tester) async {
    final server = TillPhoneServer()..kept = false;
    await _show(tester, server, const TillPhonePage.link('tok'));
    expect(server.said, isEmpty);
    expect(byKey('till-receipt-share'), findsNothing);
    await tapKey(tester, 'till-receipt-keep');
    expect(server.last.path, '/me/till-receipts/keep');
    expect(server.last.body, {'link': 'tok'});
    expect(byKey('till-receipt-keep'), findsNothing);
    expect(byKey('till-receipt-share'), findsOne);
    await _leave(tester);
  });

  testWidgets('taking a receipt off is asked first', (tester) async {
    final server = TillPhoneServer();
    await _show(tester, server, const TillPhonePage.receipt('s1'));
    await tapKey(tester, 'till-receipt-away');
    expect(server.said, isEmpty);
    await tester.tap(find.text('Keep it'));
    await settle(tester);
    expect(server.said, isEmpty);
    expect(byKey('till-receipt-away'), findsOne);
    await _leave(tester);
  });

  testWidgets('everything fits at twice the text size on a small phone', (
    tester,
  ) async {
    final server = TillPhoneServer()
      ..lines = [
        ('A very long name of something sold by weight', 12, '1204.00'),
      ]
      ..total = '1204.00';
    for (final page in const [
      TillPhonePage(key: ValueKey(1)),
      TillPhonePage.basket('k1', key: ValueKey(2)),
      TillPhonePage.receipt('s1', key: ValueKey(3)),
    ]) {
      await _show(tester, server, page, text: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      await _leave(tester);
    }
  });

  testWidgets('the picture that is shared holds the whole receipt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: SharedTillReceipt(
            receipt: TillReceipt.read(TillPhoneServer().receipt()),
          ),
        ),
      ),
    );
    expect(find.text("Ama's Shop"), findsOne);
    expect(find.byType(PaperLine), findsNWidgets(2));
    expect(byKey('till-total'), findsOne);
  });
}
