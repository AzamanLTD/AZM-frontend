// The pages for paying a shop outside Azaman: the shop's details, the two ways
// to show a payment, the receipt the phone makes, and the wait for an answer.

import 'package:azaman/pay_outside/check_receipt_page.dart';
import 'package:azaman/pay_outside/how_to_pay_page.dart';
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/payment_message.dart';
import 'package:azaman/pay_outside/picture_text.dart';
import 'package:azaman/pay_outside/show_proof_page.dart';
import 'package:azaman/pay_outside/waiting_page.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _momo = ShopAccount(
  isBank: false,
  provider: 'MTN MoMo',
  name: 'MAKOLA TRADING CO',
  number: '0245550142',
  checked: true,
);
const _bank = ShopAccount(
  isBank: true,
  provider: 'Sample Bank',
  name: 'Makola Trading Company',
  number: '1400001234567',
);

OutsideBill _bill({
  List<ShopAccount> accounts = const [_momo, _bank],
  DateTime? heldUntil,
  bool isTest = false,
}) => OutsideBill(
  shopName: 'Makola Trading Co.',
  shopAccent: '#14513F',
  amount: '1788.00',
  reference: 'AZ-INV-2001',
  accounts: accounts,
  heldUntil: heldUntil,
  isTest: isTest,
);

const _sms =
    'Payment made for GHS 1,788.00 to MAKOLA TRADING CO Current Balance: GHS '
    '3412.60 . Available Balance: GHS 3412.60 Reference: AZ-INV-2001. '
    'Transaction ID: 41772093855. Fee charged: GHS0.00 Tax charged: 0.';

class _Reader extends PictureTextReader {
  const _Reader(this.words);
  final String? words;
  @override
  Future<String> read(String path) async =>
      words ?? (throw const PictureTextUnavailable('Paste the message.'));
}

/// Reads one picture after the other.
class _Album extends PictureTextReader {
  _Album(this.pages);
  final List<String> pages;
  @override
  Future<String> read(String path) async => pages.removeAt(0);
}

/// The proof page with the receipt sliding in after it, as in the flow.
class _Desk extends StatefulWidget {
  const _Desk(this.proof, {required this.onSend});
  final Widget Function(
    void Function(ReceiptToCheck),
    Future<void> Function(OutsideProof),
  )
  proof;
  final Future<void> Function(OutsideProof) onSend;
  @override
  State<_Desk> createState() => _DeskState();
}

class _DeskState extends State<_Desk> {
  ReceiptToCheck? _receipt;
  @override
  Widget build(BuildContext context) => AzPaperStage(
    accent: null,
    onBack: () => setState(() => _receipt = null),
    faces: [
      KeyedSubtree(
        key: const ValueKey('proof'),
        child: widget.proof(
          (receipt) => setState(() => _receipt = receipt),
          widget.onSend,
        ),
      ),
      if (_receipt case final receipt?)
        CheckReceiptPage(
          key: const ValueKey('check'),
          bill: _bill(),
          read: receipt.read,
          readFrom: receipt.from,
          onMore: receipt.more,
          onSend: widget.onSend,
        ),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(390, 844),
  double text = 1,
  Brightness brightness = Brightness.light,
  bool still = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _press(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  final copied = <String>[];
  setUp(() {
    copied.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          if (call.method == 'Clipboard.getData') return {'text': _sms};
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  group('how to pay', () {
    testWidgets('shows the account and copies each line as it is typed', (
      tester,
    ) async {
      var paid = 0;
      await _pump(tester, HowToPayPage(bill: _bill(), onPaid: () => paid++));
      expect(find.text('024 555 0142'), findsOneWidget);
      expect(find.text('MAKOLA TRADING CO'), findsOneWidget);
      expect(find.text('Account checked by Azaman'), findsOneWidget);
      for (final line in [
        'MTN MoMo number',
        'Name on the account',
        'Amount',
        'Write this as the reference',
      ]) {
        await tester.tap(find.bySemanticsLabel('Copy $line'));
        await tester.pump();
        expect(find.bySemanticsLabel('$line copied'), findsOneWidget);
      }
      expect(copied, [
        '0245550142',
        'MAKOLA TRADING CO',
        '1788.00',
        'AZ-INV-2001',
      ]);
      await _press(tester, 'pay-i-have-paid');
      expect(paid, 1);
    });

    testWidgets('the bank account is one tap away', (tester) async {
      await _pump(tester, HowToPayPage(bill: _bill(), onPaid: () {}));
      await tester.tap(find.bySemanticsLabel('Sample Bank'));
      await tester.pump();
      expect(find.text('1400001234567'), findsOneWidget);
      expect(find.text('024 555 0142'), findsNothing);
      expect(find.text('Account checked by Azaman'), findsNothing);
      expect(find.byKey(const ValueKey('pay-open-menu')), findsNothing);
    });

    testWidgets('dials the network the customer pays with', (tester) async {
      final dialled = <Uri>[];
      await _pump(
        tester,
        HowToPayPage(
          bill: _bill(),
          onPaid: () {},
          openDialler: (uri) async {
            dialled.add(uri);
            return dialled.length > 1;
          },
        ),
      );
      await _press(tester, 'pay-open-menu');
      final mtn = find.bySemanticsLabel('MTN MoMo  *170#');
      await tester.ensureVisible(mtn);
      await tester.tap(mtn);
      await tester.pump();
      expect('${dialled.single}', 'tel:*170%23');
      expect(find.text('Open your phone and dial *170#.'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a shop without details sends nobody anywhere', (tester) async {
      await _pump(
        tester,
        HowToPayPage(
          bill: _bill(accounts: const []),
          onPaid: () {},
        ),
      );
      expect(find.text('Pay at the business'), findsOneWidget);
      expect(find.byKey(const ValueKey('pay-i-have-paid')), findsNothing);
      expect(find.byKey(const ValueKey('pay-open-menu')), findsNothing);
    });

    testWidgets('a test shop says not to send money', (tester) async {
      await _pump(
        tester,
        HowToPayPage(bill: _bill(isTest: true), onPaid: () {}),
      );
      expect(
        find.text('This is a test shop. Do not send money.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('pay-open-menu')), findsNothing);
    });

    testWidgets('counts the kept time down, then says what follows', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 12, 24, 14);
      await _pump(
        tester,
        HowToPayPage(
          bill: _bill(heldUntil: now.add(const Duration(minutes: 5))),
          onPaid: () {},
          now: () => now,
        ),
      );
      expect(find.textContaining('Kept for you for 5:00'), findsOneWidget);
      now = now.add(const Duration(minutes: 4, seconds: 59));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Kept for you for 0:01'), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Still yours, until somebody else buys it'),
        findsOneWidget,
      );
    });
  });

  group('showing the payment', () {
    late List<OutsideProof> sent;
    setUp(() => sent = []);
    Widget page({
      String? words = _sms,
      PictureTextReader? reader,
      Uint8List? picture,
      int chosen = 1,
      List<(bool, bool, int)>? asked,
    }) => _Desk(
      (onCheck, onSend) => ShowProofPage(
        bill: _bill(),
        reader: reader ?? _Reader(words),
        pick: ({required small, required camera, required most}) async {
          asked?.add((small, camera, most));
          return [
            for (var i = 0; i < chosen; i++)
              XFile.fromData(picture ?? Uint8List(0), path: '/none/a.png'),
          ];
        },
        onSend: onSend,
        onCheck: onCheck,
      ),
      onSend: (proof) async => sent.add(proof),
    );

    testWidgets('a screenshot becomes a receipt without the balance', (
      tester,
    ) async {
      await _pump(tester, page());
      await _press(tester, 'proof-pick');
      expect(find.byType(CheckReceiptPage), findsOneWidget);
      expect(find.textContaining('1,788.00'), findsOneWidget);
      expect(find.text('41772093855'), findsOneWidget);
      expect(find.textContaining('3412'), findsNothing);
      expect(find.byKey(const ValueKey('receipt-left-out')), findsOneWidget);
      await _press(tester, 'receipt-send');
      final proof = sent.single as DetailsProof;
      expect(proof.amount, '1788.00');
      expect(proof.transactionId, '41772093855');
      expect(proof.receiverName, 'MAKOLA TRADING CO');
      expect(proof.network, MomoNetwork.mtn);
      expect(proof.paidAt, isNull);
      expect(proof.reference, 'AZ-INV-2001');
      expect(proof.readFrom, ReadFrom.picture);
      expect(proof.typed, isEmpty);
      expect(proof.missing, isEmpty);
    });

    testWidgets('several pictures of one message make one receipt', (
      tester,
    ) async {
      final asked = <(bool, bool, int)>[];
      await _pump(
        tester,
        page(
          chosen: 2,
          asked: asked,
          reader: _Album([
            'MobileMoney\nPayment made for GHS 1,788.00 to MAKOLA TRADING CO '
                'Current Balance: GHS 3412.60',
            'Current Balance: GHS 3412.60 Reference: AZ-INV-2001. '
                'Transaction ID: 41772093855. Fee charged: GHS0.00',
          ]),
        ),
      );
      await _press(tester, 'proof-pick');
      expect(asked, [(false, false, mostPictures)]);
      expect(find.byKey(const ValueKey('receipt-missing')), findsNothing);
      expect(find.textContaining('3412'), findsNothing);
      await _press(tester, 'receipt-send');
      final proof = sent.single as DetailsProof;
      expect(proof.amount, '1788.00');
      expect(proof.transactionId, '41772093855');
      expect(proof.senderId, 'MobileMoney');
    });

    testWidgets('a part that is not in the picture is asked for', (
      tester,
    ) async {
      final asked = <(bool, bool, int)>[];
      await _pump(
        tester,
        page(
          asked: asked,
          reader: _Album([
            'Payment made for GHS 1,788.00 to MAKOLA TRADING CO',
            'Options Back',
            'TRADING CO Current Balance: GHS 3412.60 Reference: 7. '
                'Transaction ID: 41772093855. Fee',
          ]),
        ),
      );
      await _press(tester, 'proof-photo');
      expect(
        find.textContaining(
          'does not show the transaction ID and the reference',
        ),
        findsOneWidget,
      );
      await _press(tester, 'receipt-add-picture');
      expect(find.textContaining('does not show the'), findsNWidgets(2));
      expect(find.textContaining('either'), findsOneWidget);
      await _press(tester, 'receipt-add-photo');
      expect(find.byKey(const ValueKey('receipt-missing')), findsNothing);
      expect(find.text('41772093855'), findsOneWidget);
      expect(find.textContaining('3412'), findsNothing);
      expect(asked.map((a) => a.$2), [true, false, true]);
      await _press(tester, 'receipt-send');
      expect((sent.single as DetailsProof).reference, '7');
    });

    testWidgets('and can be typed, or left out', (tester) async {
      const short = 'Payment made for GHS 1,788.00 to MAKOLA TRADING CO';
      await _pump(tester, page(words: short));
      await _press(tester, 'proof-pick');
      await _press(tester, 'receipt-send');
      final bare = sent.removeLast() as DetailsProof;
      expect(bare.transactionId, isNull);
      expect(bare.missing, [PaymentPart.transactionId, PaymentPart.reference]);

      await _press(tester, 'receipt-change');
      await tester.enterText(
        find.byKey(const ValueKey('receipt-id')),
        '41772093855',
      );
      await _press(tester, 'receipt-done');
      await _press(tester, 'receipt-send');
      final typed = sent.single as DetailsProof;
      expect(typed.missing, isEmpty);
      expect(typed.readFrom, ReadFrom.picture);
      expect(typed.typed, {'transactionId'});
    });

    testWidgets('a recognized pasted sender still needs explicit review', (
      tester,
    ) async {
      await _pump(tester, page());
      await _press(tester, 'proof-paste');
      await tester.enterText(
        find.byKey(const ValueKey('proof-message')),
        'From: AT-Money\nYou have sent GHS 1788.00 to MAKOLA TRADING CO. '
        'Trans ID: 41772093855. Reference: AZ-INV-2001. '
        'Current balance: GHS 3412.60.',
      );
      await tester.pumpAndSettle();
      await _press(tester, 'proof-read');
      expect(find.byType(CheckReceiptPage), findsOneWidget);
      expect(find.textContaining('3412'), findsNothing);
      expect(sent, isEmpty);
      await _press(tester, 'receipt-send');
      final details = sent.single as DetailsProof;
      expect(details.readFrom, ReadFrom.message);
      expect(details.network, MomoNetwork.at);
      expect(details.senderName, isNull);
      expect(details.senderId, 'AT-Money');
    });

    testWidgets('a pasted message works the same', (tester) async {
      await _pump(tester, page());
      await _press(tester, 'proof-paste');
      await _press(tester, 'proof-read');
      expect(find.byType(CheckReceiptPage), findsNothing);
      await _press(tester, 'proof-read');
      await _press(tester, 'receipt-send');
      expect((sent.single as DetailsProof).readFrom, ReadFrom.message);
    });

    testWidgets('messages that show no payment are explained', (tester) async {
      for (final (words, says) in [
        ('See you tomorrow', 'There is no payment in this picture'),
        (
          'Payment received for GHS 41.00 from SAMUEL ASANTE Transaction ID: '
              '51200000004.',
          'money you received',
        ),
        (
          'Your payment of GHS 5.00 to MAKOLA has failed. Transaction ID: '
              '51200000004.',
          'did not go through',
        ),
      ]) {
        await _pump(tester, page(words: words));
        await _press(tester, 'proof-pick');
        expect(find.textContaining(says), findsOneWidget);
        expect(find.byType(CheckReceiptPage), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      expect(sent, isEmpty);
    });

    testWidgets('a phone that cannot read pictures can still type', (
      tester,
    ) async {
      await _pump(tester, page(words: null));
      await _press(tester, 'proof-pick');
      expect(find.text('Paste the message.'), findsOneWidget);
      await _press(tester, 'proof-type');
      expect(find.text('What you paid'), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-send')), findsNothing);
    });

    testWidgets('the whole screenshot is shown before it goes', (tester) async {
      final asked = <(bool, bool, int)>[];
      final png = Uint8List.fromList([
        ...[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], //
        0,
      ]);
      await _pump(tester, page(picture: png, asked: asked));
      await tester.tap(find.bySemanticsLabel(RegExp('^Send the screenshot')));
      await tester.pump();
      expect(find.byKey(const ValueKey('proof-paste')), findsNothing);
      await _press(tester, 'proof-pick');
      expect(asked, [(true, false, mostPictures)]);
      expect(find.byKey(const ValueKey('proof-preview-0')), findsOneWidget);
      expect(sent, isEmpty);
      await _press(tester, 'proof-add');
      expect(asked.last, (true, false, mostPictures - 1));
      expect(find.byKey(const ValueKey('proof-preview-1')), findsOneWidget);
      await _press(tester, 'proof-send');
      expect((sent.single as PictureProof).pictures, [png, png]);
      await _press(tester, 'proof-remove-1');
      expect(find.byKey(const ValueKey('proof-preview-1')), findsNothing);
      tester.takeException();
    });

    testWidgets('a file that is not a picture is refused', (tester) async {
      await _pump(tester, page(picture: Uint8List.fromList([1, 2, 3])));
      await tester.tap(find.bySemanticsLabel(RegExp('^Send the screenshot')));
      await tester.pump();
      await _press(tester, 'proof-pick');
      expect(find.textContaining('Choose a JPEG or PNG'), findsOneWidget);
    });
  });

  group('the receipt', () {
    CheckReceiptPage page({
      PaymentMessage? read,
      Future<void> Function(DetailsProof)? onSend,
    }) => CheckReceiptPage(
      bill: _bill(),
      read: read,
      readFrom: read == null ? ReadFrom.typed : ReadFrom.message,
      onSend: onSend ?? (_) async {},
    );
    const good = PaymentMessage(
      kind: PaymentMessageKind.sent,
      amountPesewas: 178800,
      receiverName: 'MAKOLA TRADING CO',
      transactionId: '41772093855',
    );

    testWidgets('what was typed is checked and marked as typed', (
      tester,
    ) async {
      DetailsProof? sent;
      await _pump(tester, page(onSend: (proof) async => sent = proof));
      await _press(tester, 'receipt-done');
      expect(find.textContaining('Write the amount you sent'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('receipt-amount')),
        '1,788',
      );
      await _press(tester, 'receipt-done');
      expect(find.textContaining('Write the transaction ID'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('receipt-id')),
        ' pp2612.A1 ',
      );
      await _press(tester, 'receipt-done');
      expect(find.byKey(const ValueKey('receipt-left-out')), findsNothing);
      expect(
        find.text('—'),
        findsNWidgets(4),
        reason: 'to, reference, network and time',
      );
      await _press(tester, 'receipt-send');
      expect(sent!.amount, '1788.00');
      expect(sent!.transactionId, 'PP2612.A1');
      expect(sent!.receiverName, isNull);
      expect(sent!.readFrom, ReadFrom.typed);
    });

    testWidgets('changing the amount by hand is not passed off as read', (
      tester,
    ) async {
      DetailsProof? sent;
      await _pump(
        tester,
        page(read: good, onSend: (proof) async => sent = proof),
      );
      await _press(tester, 'receipt-change');
      await tester.enterText(
        find.byKey(const ValueKey('receipt-amount')),
        '1700.5',
      );
      await _press(tester, 'receipt-done');
      expect(find.textContaining('The bill is'), findsOneWidget);
      expect(find.textContaining('You sent less'), findsOneWidget);
      await _press(tester, 'receipt-send');
      expect(sent!.amount, '1700.50');
      expect(sent!.typed, {'amount'}, reason: 'the shop sees which part');
    });

    testWidgets('another receiver is pointed out, not refused', (tester) async {
      await _pump(
        tester,
        page(
          read: const PaymentMessage(
            kind: PaymentMessageKind.sent,
            amountPesewas: 178800,
            receiverName: 'KOFI BOATENG',
            transactionId: '41772093855',
          ),
        ),
      );
      expect(find.text('Another name on the payment'), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-send')), findsOneWidget);
      await _pump(tester, page(read: good));
    });

    testWidgets('a receipt that did not go stays, with the reason', (
      tester,
    ) async {
      await _pump(
        tester,
        page(
          read: good,
          onSend: (_) async => throw ApiException(
            message: 'The shop changed its account. Look again before you pay.',
            statusCode: 409,
          ),
        ),
      );
      await _press(tester, 'receipt-send');
      expect(find.textContaining('changed its account'), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-send')), findsOneWidget);
    });
  });

  group('waiting for the shop', () {
    WaitingPage page(
      OutsideState state, {
      Future<void> Function()? onRemind,
      bool late = false,
    }) => WaitingPage(
      bill: _bill(),
      answer: OutsideAnswer(
        state: state,
        sentAt: DateTime(2026, 12, 24, 14, 33),
        problem: state == OutsideState.problem
            ? 'We looked and cannot find this payment.'
            : null,
        canRemind: onRemind != null,
        canAskAzaman: late,
      ),
      onRemind: onRemind,
      onAskAzaman: () {},
      onSendAgain: () {},
      onSeeBill: () {},
      onMessage: () {},
    );

    testWidgets('never calls it paid before the shop does', (tester) async {
      var reminded = 0;
      await _pump(
        tester,
        page(OutsideState.waiting, onRemind: () async => reminded++),
      );
      expect(
        find.text('Makola Trading Co. is checking its account'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('Your bill is stamped paid.*still to come'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('waiting-bill')), findsNothing);
      expect(find.byKey(const ValueKey('waiting-ask')), findsNothing);
      await _press(tester, 'waiting-remind');
      expect(reminded, 1);
      expect(find.text('Makola Trading Co. was reminded.'), findsOneWidget);
    });

    testWidgets('says what the shop found wrong', (tester) async {
      await _pump(tester, page(OutsideState.problem, late: true));
      expect(
        find.text('We looked and cannot find this payment.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('waiting-again')), findsOneWidget);
      expect(find.byKey(const ValueKey('waiting-ask')), findsOneWidget);
    });

    testWidgets('leads back to the bill once it is confirmed', (tester) async {
      await _pump(tester, page(OutsideState.confirmed));
      expect(find.byKey(const ValueKey('waiting-bill')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Your bill is stamped paid.*done')),
        findsOneWidget,
      );
    });

    testWidgets('holds still when less motion is asked for', (tester) async {
      await _pump(tester, page(OutsideState.waiting), still: true);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('every page fits a small phone at twice the text size', (
    tester,
  ) async {
    final pages = <Widget>[
      HowToPayPage(
        bill: _bill(heldUntil: DateTime.now(), isTest: true),
        onPaid: () {},
      ),
      ShowProofPage(bill: _bill(), onSend: (_) async {}, onCheck: (_) {}),
      CheckReceiptPage(
        bill: _bill(),
        read: readPaymentMessages('Payment made for GHS 1,788.00 to X').single,
        readFrom: ReadFrom.picture,
        onSend: (_) async {},
        onMore: ({required camera}) async => null,
      ),
      CheckReceiptPage(
        bill: _bill(),
        read: readPaymentMessages(_sms).single,
        readFrom: ReadFrom.picture,
        onSend: (_) async {},
      ),
      CheckReceiptPage(
        bill: _bill(),
        read: null,
        readFrom: ReadFrom.typed,
        onSend: (_) async {},
      ),
      for (final state in OutsideState.values)
        WaitingPage(
          bill: _bill(),
          answer: OutsideAnswer(
            state: state,
            sentAt: DateTime(2026, 12, 24, 14, 33),
          ),
          onMessage: () {},
        ),
    ];
    for (final brightness in Brightness.values) {
      for (final page in pages) {
        await _pump(
          tester,
          page,
          size: const Size(320, 640),
          text: 2,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull, reason: '$page');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
