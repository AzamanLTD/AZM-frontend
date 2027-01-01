import 'package:azaman/pay_outside/payment_message.dart';
import 'package:flutter_test/flutter_test.dart';

// The wording is the networks' own. Names, numbers and IDs are made up.
const _mtnName =
    'Payment made for GHS 298.00 to MAKOLA TRADING CO Current Balance: GHS '
    '1037.64 . Available Balance: GHS 1037.64 Reference: AZ-INV-2001. '
    'Transaction ID: 51200000001. Fee charged: GHS0.00 Tax charged: 0.';
const _mtnNumber =
    'Payment made for GHS 1,062.50 to MAKOLA TRADING VENTURES 233240000001. '
    'Current Balance: GHS 7,411.57. Available Balance: GHS 7,411.57. '
    'Reference: 2. Transaction ID: 51200000002. Fee charged: GHS 0.62 TAX '
    'charged: GHS 0.00.';
const _mtnMerchant =
    'Your payment of GHS 5.00 to FIT N FINE GYM LIMITED has been completed at '
    '2026-12-09 07:36:18. Reference: . Your new balance: GHS 47.95. Fee was '
    'GHS 0.50 Tax charged: GHS0. Financial Transaction Id: 40100000001. '
    'External Transaction Id: 99900000001.';
const _mtnPush =
    'Your payment of GHS 150.00 to VODAFONE PUSH has been completed at '
    '2026-12-12 08:15:42. Your new balance: GHS 820.45. Fee was GHS 1.00 Tax '
    'was GHS 0.00. Reference: YAW MENSAH, 233500000001,1. Financial '
    'Transaction Id: 40100000002. External Transaction Id: 40100000002.';
const _mtnShort =
    'Payment for GHS36.00 to Sika Shop .Current Balance: GHS 0.00. '
    'Transaction Id: 51200000003. Fee charged: GHS0.00,Tax Charged 0.Download '
    'the MoMo App for a Faster & Easier Experience.';
const _telecel =
    '0000010000000001 Confirmed. GHS25.00 sent to 0240000001 - KWAME BOATENG '
    'on MTN MOBILE MONEY on 2026-12-15 at 14:22:08. Your Telecel Cash balance '
    'is GHS180.45. You were charged GHS0.13. Your E-levy charge is GHS0.00. '
    'Do more with Telecel Cash! Reference: Lunch .';
const _received =
    'Payment received for GHS 41.00 from SAMUEL ASANTE Current Balance: GHS '
    '7445.59 . Available Balance: GHS 7445.59. Reference: 1. Transaction ID: '
    '51200000004. TRANSACTION FEE: 0.00';

PaymentMessage _one(String text) {
  final all = readPaymentMessages(text);
  expect(all, hasLength(1), reason: text);
  return all.single;
}

void main() {
  group('network hints for manual review', () {
    const generic =
        'You have sent GHS 25.00 to MTN SHOP. Trans ID: 51200000001. '
        'Reference: Telecel Cash.';

    for (final entry in {
      'AT-Money': MomoNetwork.at,
      'AirtelTigo Money': MomoNetwork.at,
      'T-CASH': MomoNetwork.telecel,
      'VodaCash': MomoNetwork.telecel,
      'VF Cash': MomoNetwork.telecel,
      'MTN MoMo': MomoNetwork.mtn,
    }.entries) {
      test('a ${entry.key} header is separate from the customer', () {
        final message = _one('From: ${entry.key}\n$generic');
        expect(message.senderId, entry.key);
        expect(message.senderName, isNull);
        expect(message.network, entry.value);
        expect(message.amount, '25.00');
      });
    }

    test(
      'a shop name, reference or unrelated sender cannot pick a network',
      () {
        expect(_one(generic).network, isNull);
        expect(_one('Sender ID: AcmePay\n$generic').network, isNull);
        expect(_one('G-Money\n$generic').network, isNull);
        expect(
          _one(
            'You have sent GHS 25.00 to\nAT Money\nTrans ID: 51200000001.',
          ).senderId,
          isNull,
        );
      },
    );

    test('conflicting provider clues leave the network unknown', () {
      expect(_one('AT-Money\n$_telecel').network, isNull);
      expect(_one('Telecel Cash\n$_mtnMerchant').network, isNull);
      expect(_one('From: T-CASH\n$_telecel').network, MomoNetwork.telecel);
    });

    test('a header does not follow a different transaction in a paste', () {
      final messages = readPaymentMessages(
        'From: AT-Money\n$_mtnName\n$_telecel',
      );
      expect(messages, hasLength(2));
      expect(messages.map((m) => m.senderId), everyElement(isNull));
      expect(messages.last.network, MomoNetwork.telecel);
    });

    test('a recognized sender does not override a reversal', () {
      final message = _one('From: T-CASH\n$generic Payment reversed.');
      expect(message.kind, PaymentMessageKind.notDone);
    });
  });

  group('MTN MoMo', () {
    test('a payment to a name', () {
      final m = _one(_mtnName);
      expect(m.kind, PaymentMessageKind.sent);
      expect(m.amount, '298.00');
      expect(m.receiverName, 'MAKOLA TRADING CO');
      expect(m.receiverNumber, isNull);
      expect(m.transactionId, '51200000001');
      expect(m.paidAt, isNull, reason: 'this message prints no time');
      expect(m.network, MomoNetwork.mtn);
    });

    test('a payment to a name and number', () {
      final m = _one(_mtnNumber);
      expect(m.amount, '1062.50');
      expect(m.receiverName, 'MAKOLA TRADING VENTURES');
      expect(m.receiverNumber, '0240000001');
      expect(m.transactionId, '51200000002');
    });

    test('a merchant payment keeps the network ID, not the outside one', () {
      final m = _one(_mtnMerchant);
      expect(m.kind, PaymentMessageKind.sent);
      expect(m.amount, '5.00');
      expect(m.receiverName, 'FIT N FINE GYM LIMITED');
      expect(m.transactionId, '40100000001');
      expect(m.paidAt, DateTime.utc(2026, 12, 9, 7, 36, 18));
    });

    test('money sent to another network names the real receiver', () {
      final m = _one(_mtnPush);
      expect(m.amount, '150.00');
      expect(m.receiverName, 'YAW MENSAH');
      expect(m.receiverNumber, '0500000001');
      expect(m.network, MomoNetwork.mtn);
    });

    test('the short wording', () {
      final m = _one(_mtnShort);
      expect(m.amount, '36.00');
      expect(m.receiverName, 'Sika Shop');
      expect(m.transactionId, '51200000003');
    });
  });

  test('Telecel Cash', () {
    final m = _one(_telecel);
    expect(m.kind, PaymentMessageKind.sent);
    expect(m.amount, '25.00');
    expect(m.receiverName, 'KWAME BOATENG');
    expect(m.receiverNumber, '0240000001');
    expect(m.transactionId, '0000010000000001');
    expect(m.paidAt, DateTime.utc(2026, 12, 15, 14, 22, 8));
    expect(m.network, MomoNetwork.telecel);
  });

  test('a wording nobody has seen still gives the parts it can', () {
    final m = _one(
      'You have sent GHS 50.00 to 0270000001 ESI QUAYE. Trans ID: '
      'PP261215.1020.A12345. Your available AT Money balance is GHS 20.00.',
    );
    expect(m.kind, PaymentMessageKind.sent);
    expect(m.amount, '50.00');
    expect(m.receiverNumber, '0270000001');
    expect(m.receiverName, 'ESI QUAYE');
    expect(m.transactionId, 'PP261215.1020.A12345');
    expect(m.network, MomoNetwork.at);
  });

  test('a number in brackets', () {
    final m = _one(
      'You have sent GHS 100.00 to JOHN DOE (0240000001) on 15/12/2026 at '
      '2:30 PM. Transaction ID: 51200000001',
    );
    expect(m.receiverName, 'JOHN DOE');
    expect(m.receiverNumber, '0240000001');
    expect(m.paidAt, DateTime.utc(2026, 12, 15, 14, 30));
  });

  test('a receipt with labels on their own', () {
    final m = _one(
      'Transfer successful\nAmount GH₵ 120.00\nTo KOFI MENSAH\n'
      'Transaction ID 51200000009\nDate 24/12/2026 5:41 PM\n'
      'New balance GH₵ 900.10',
    );
    expect(m.kind, PaymentMessageKind.sent);
    expect(m.amount, '120.00');
    expect(m.receiverName, 'KOFI MENSAH');
    expect(m.transactionId, '51200000009');
    expect(m.paidAt, DateTime.utc(2026, 12, 24, 17, 41));
  });

  group('the balance', () {
    const figures = {
      _mtnName: ['1037.64', '103764'],
      _mtnNumber: ['7,411.57', '7411.57', '741157'],
      _mtnMerchant: ['47.95', '4795'],
      _mtnPush: ['820.45', '82045'],
      _telecel: ['180.45', '18045'],
    };
    test('is in nothing that comes back', () {
      figures.forEach((text, balances) {
        final m = _one(text);
        final all = [
          '${m.amountPesewas}', m.amount, m.receiverName, m.receiverNumber, //
          m.transactionId, '${m.paidAt}',
        ].join('|');
        for (final balance in balances) {
          expect(all, isNot(contains(balance)));
        }
      });
    });

    test('is never taken for the amount when the amount is missing', () {
      for (final text in [
        'Your new balance: GHS 820.45. Transaction ID: 51200000001.',
        'Current Balance GHS 1025.14 Available Balance GHS 1025.14. '
            'Transaction ID: 51200000001.',
        'Telecel Cash wallet balance is GHS80.37. Transaction ID: 51200000001',
        'BAL: 80.37 Transaction ID: 51200000001',
        'Available balance GH₵80.37\nTransaction ID: 51200000001',
        'Balance after payment GH₵80.37\nTransaction ID: 51200000001',
        'Your balance is now GHS 1O25.14. Transaction ID: 51200000001',
      ]) {
        final m = _one(text);
        expect(m.amountPesewas, isNull, reason: text);
        expect(m.transactionId, '51200000001', reason: text);
      }
    });

    test('nor is a fee', () {
      final m = _one(
        'Fee charged: GHS 0.62 TAX charged: GHS 0.10. You were charged '
        'GHS0.13. Your E-levy charge is GHS0.20. Transaction ID: 51200000001.',
      );
      expect(m.amountPesewas, isNull);
    });
  });

  group('messages that are not proof of paying', () {
    test('money that came in', () {
      expect(_one(_received).kind, PaymentMessageKind.received);
      expect(
        _one(
          '0000010000000003 Confirmed. You have received GHS150.00 from MTN '
          'MOBILE MONEY on 2026-12-14 at 09:05:44. Your Telecel Cash balance '
          'is GHS205.58.',
        ).kind,
        PaymentMessageKind.received,
      );
    });

    test('cash at an agent', () {
      expect(
        _one(
          'Cash Out made for GHS200.00 to BOAFO AGENT. Current Balance: '
          'GHS572.58 Financial Transaction Id: 51200000001. Fee charged: '
          'GHS2.00.',
        ).kind,
        PaymentMessageKind.cash,
      );
    });

    test('a payment that did not go through', () {
      expect(
        _one(
          'Your payment of GHS 50.00 to MAKOLA TRADING has failed at '
          '2026-12-09 07:36:18. Financial Transaction Id: 51200000001.',
        ).kind,
        PaymentMessageKind.notDone,
      );
    });

    test('anything else', () {
      expect(readPaymentMessages(''), isEmpty);
      expect(readPaymentMessages('See you tomorrow. Bring rice.'), isEmpty);
    });
  });

  group('text read from a picture', () {
    test('broken lines and the letter O for a nought', () {
      final m = _one(
        'Payment made for GHS 5O.OO to\nMAKOLA TRADING CO Current\nBalance: '
        'GHS 1O37.64 . Available\nBalance: GHS 1O37.64. Reference: n.\n'
        'Transaction ID: 512OOO0000l. Fee',
      );
      expect(m.amount, '50.00');
      expect(m.receiverName, 'MAKOLA TRADING CO');
      expect(m.transactionId, '51200000001');
    });

    test('a thread gives every payment, and the right one for the bill', () {
      final all = readPaymentMessages(
        'MobileMoney Today 10:02\n$_received\n$_mtnName\n10:40\n$_mtnShort',
      );
      expect(all.map((m) => m.transactionId), [
        '51200000004',
        '51200000001',
        '51200000003',
      ]);
      expect(
        messageForBill(all, expectedPesewas: 29800)?.transactionId,
        '51200000001',
      );
      expect(
        messageForBill(all, expectedPesewas: 4100)?.transactionId,
        '51200000003',
        reason: 'money that came in is not the payment, even if it is as much',
      );
      expect(messageForBill(const [], expectedPesewas: 1), isNull);
    });
  });

  group('whose account it went to', () {
    PaymentMessage to({String? name, String? number}) => PaymentMessage(
      kind: PaymentMessageKind.sent,
      receiverName: name,
      receiverNumber: number,
    );

    test('a number settles it', () {
      expect(
        receiverAgrees(
          to(name: 'SOMEBODY ELSE', number: '0240000001'),
          name: 'Makola Trading',
          number: '+233240000001',
        ),
        isTrue,
      );
      expect(
        receiverAgrees(to(number: '0240000001'), number: '0240000002'),
        isFalse,
      );
    });

    test('names in another order, shortened, or with a company ending', () {
      for (final (printed, ours) in [
        ('MENSAH KWAME', 'Kwame Mensah'),
        ('K MENSAH', 'Kwame Mensah'),
        ('MAKOLA TRADING LTD', 'Makola Trading Co.'),
        ('AMAS KITCHEN', "Ama's Kitchen"),
      ]) {
        expect(
          receiverAgrees(to(name: printed), name: ours),
          isTrue,
          reason: printed,
        );
      }
      expect(
        receiverAgrees(to(name: 'KOFI BOATENG'), name: 'Kwame Mensah'),
        isFalse,
      );
      expect(
        receiverAgrees(to(name: 'K M'), name: 'Kwame Mensah'),
        isFalse,
        reason: 'initials alone say too little',
      );
    });

    test('says nothing when it cannot tell', () {
      expect(receiverAgrees(to(), name: 'Kwame Mensah'), isNull);
      expect(
        receiverAgrees(to(number: '024****001'), number: '0240000001'),
        isNull,
      );
    });
  });

  group('every other part', () {
    test('the reference, however it is printed', () {
      expect(_one(_mtnName).reference, 'AZ-INV-2001');
      expect(_one(_mtnNumber).reference, '2');
      expect(_one(_telecel).reference, 'Lunch');
      expect(_one(_mtnMerchant).reference, '', reason: 'left empty');
      expect(
        _one(_mtnPush).reference,
        '1',
        reason: 'the receiver in front of it is not the reference',
      );
      expect(_one(_mtnShort).reference, isNull, reason: 'never printed');
      expect(
        _one(
          'You have sent GHS 5.00 to ESI. Ref: AZM-20261224-482719365 Trans '
          'ID: 51200000001',
        ).reference,
        'AZM-20261224-482719365',
      );
    });

    test('the bill it was written for', () {
      const bill = 'AZM-20261224-482719365';
      PaymentMessage wrote(String? reference) =>
          PaymentMessage(kind: PaymentMessageKind.sent, reference: reference);
      for (final right in [
        bill,
        'azm 20261224 482719365',
        '20261224482719365',
        '482719365',
        'AZM-2O261224-482719365',
        'Food AZM-20261224-482719365',
      ]) {
        expect(referenceAgrees(wrote(right), bill), isTrue, reason: right);
      }
      expect(referenceAgrees(wrote('AZM-20261224-482719356'), bill), isFalse);
      expect(referenceAgrees(wrote(''), bill), isFalse);
      expect(referenceAgrees(wrote(null), bill), isNull);
      expect(referenceAgrees(wrote('1'), 'INV-261224-A3F1'), isFalse);
    });

    test('the reference finds the bill among equal payments', () {
      String paid(String id, String reference) =>
          'Payment made for GHS 20.00 to MAKOLA TRADING CO. Reference: '
          '$reference. Transaction ID: $id. ';
      final all = readPaymentMessages(
        paid('51200000001', 'AZM-20261224-482719365') +
            paid('51200000002', 'Lunch'),
      );
      expect(
        messageForBill(
          all,
          expectedPesewas: 2000,
          reference: 'AZM-20261224-482719365',
        )?.transactionId,
        '51200000001',
      );
    });

    test('who the message came from and who paid', () {
      final m = _one('Mobile Money\nToday 10:02\n$_received');
      expect(m.senderId, 'Mobile Money');
      expect(m.senderName, 'SAMUEL ASANTE');
      expect(_one('From: T-CASH\n$_telecel').senderId, 'T-CASH');
      expect(_one('Sender ID: AcmePay\n$_mtnName').senderId, 'AcmePay');
      expect(_one(_mtnName).senderId, isNull);
      expect(_one(_mtnName).senderName, isNull);
      expect(
        _one(
          'You have sent GHS 5.00 from your wallet to ESI QUAYE. Trans ID: '
          '51200000001.',
        ).senderName,
        isNull,
      );
      final both = _one(
        'Payment made for GHS 5.00 from KOFI BADU (0240000009) to ESI QUAYE. '
        'Transaction ID: 51200000001.',
      );
      expect(both.senderName, 'KOFI BADU');
      expect(both.senderNumber, '0240000009');
      expect(both.receiverName, 'ESI QUAYE');
    });

    test('a message that is there twice counts once', () {
      expect(readPaymentMessages('$_mtnName\n$_mtnName'), hasLength(1));
      final turnedBack = _one(
        '$_mtnShort Your payment of GHS 36.00 to Sika Shop was reversed. '
        'Transaction ID: 51200000003.',
      );
      expect(turnedBack.kind, PaymentMessageKind.notDone);
      expect(turnedBack.receiverName, 'Sika Shop');
    });
  });

  group('a message in several pictures', () {
    // Another phone's small screen, photographed as the message is scrolled.
    const first =
        'MobileMoney\nPayment made for\nGHS 298.00 to\nMAKOLA TRADING CO\n'
        'Current Balance: GHS\nOptions Back';
    const second =
        'MAKOLA TRADING CO\nCurrent Balance: GHS\n1037.64 . Available\n'
        'Balance: GHS 1037.64\nReference: AZ-INV-\nOptions Back';
    const third =
        'Balance: GHS 1037.64\nReference: AZ-INV-2001.\nTransaction ID:\n'
        '51200000001. Fee\ncharged: GHS0.00';

    test('gives the whole payment, in whatever order they come', () {
      for (final order in [
        [first, second, third],
        [third, first, second],
        [second, third, first],
      ]) {
        final m = _one(joinPictures(order));
        expect(m.kind, PaymentMessageKind.sent);
        expect(m.amount, '298.00');
        expect(m.receiverName, 'MAKOLA TRADING CO');
        expect(m.transactionId, '51200000001');
        expect(m.senderId, 'MobileMoney');
        expect(m.missing, isEmpty);
        expect('${m.reference}|${m.amount}', isNot(contains('1037')));
      }
    });

    test('the same picture twice changes nothing', () {
      expect(
        _one(joinPictures([_mtnName, _mtnName])).transactionId,
        '51200000001',
      );
      expect(joinPictures(const []), isEmpty);
      expect(joinPictures(const ['', '  ']), isEmpty);
    });

    test('says what is still missing', () {
      expect(_one(first).missing, [
        PaymentPart.transactionId,
        PaymentPart.reference,
      ]);
      expect(_one(third).missing, [PaymentPart.amount, PaymentPart.receiver]);
      expect(_one(_mtnShort).missing, isEmpty);
    });

    test('notices a transaction ID that runs out of the picture', () {
      final cut = _one(
        'Payment made for GHS 298.00 to MAKOLA TRADING CO. Reference: 1. '
        'Transaction ID: 51200',
      );
      expect(cut.transactionId, '51200');
      expect(cut.transactionIdCut, isTrue);
      expect(cut.missing, [PaymentPart.transactionId]);
      expect(_one(_mtnName).transactionIdCut, isFalse);
    });
  });

  test('a day that does not exist is not a day', () {
    expect(
      _one(
        'You have sent GHS 5.00 to ESI. 2026-02-31 10:00. Trans ID: 512000001',
      ).paidAt,
      isNull,
    );
  });
}
