// What a money ticket's detail page decides, with no widgets involved:
// the state is the server's word, unknown values are "—", and only the
// actions that really exist are offered.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/chat_ticket_detail.dart';

const _me = TicketParty(name: 'Kofi', isYou: true);
const _bella = TicketParty(name: 'Bella');

ChatMessage _msg(
  String type, {
  required bool mine,
  String content = '',
  Map<String, dynamic>? meta,
}) => ChatMessage.fromJson({
  'id': 'm1',
  'senderId': mine ? 1 : 2,
  'senderUsername': mine ? 'Kofi' : 'Bella',
  'content': content,
  'messageType': type,
  'metadata': meta,
  'createdAt': DateTime(2026, 12, 14, 14, 5).toIso8601String(),
}, myUserId: '1');

TicketDetail _request(String status, {required bool mine, String? transfer}) =>
    TicketDetail.fromMessage(
      _msg(
        'FINANCE_MOMENT',
        mine: mine,
        meta: {
          'financeMoment': 'request',
          'title': 'Coffee',
          'amountGhs': '45.00',
          'status': status,
          'transferId': ?transfer,
          'reference': 'AZM-REQ-1',
        },
      ),
      fromMe: mine,
      me: _me,
      peer: _bella,
    )!;

void main() {
  test('Paid only for a status the server confirmed', () {
    expect(_request('PAID', mine: false).state, TicketState.paid);
    expect(_request('PENDING', mine: false).state, TicketState.pending);
    expect(_request('DECLINED', mine: false).state, TicketState.declined);
    expect(_request('EXPIRED', mine: false).state, TicketState.expired);
    expect(_request('SOMETHING', mine: false).state, TicketState.pending);
    expect(_request('SOMETHING', mine: false).paid, isFalse);
  });

  test('a received open request can be paid or declined, nothing else', () {
    final d = _request('PENDING', mine: false, transfer: 't1');
    expect(d.canPay, isTrue);
    expect(d.canDecline, isTrue);
    expect(d.canReceipt || d.canShare || d.canRequestAgain, isFalse);
    expect(d.from.name, 'Kofi');
    expect(d.to.name, 'Bella');
  });

  test('without a server transfer there is nothing to pay', () {
    expect(_request('PENDING', mine: false).canPay, isFalse);
  });

  test('my own open request offers no action: no cancel or reminder exist', () {
    final d = _request('PENDING', mine: true, transfer: 't1');
    expect(
      d.canPay ||
          d.canDecline ||
          d.canReceipt ||
          d.canShare ||
          d.canRequestAgain,
      isFalse,
    );
    expect(d.stateLine, 'Waiting for Bella to pay');
    expect(d.from.name, 'Bella');
    expect(d.to.name, 'Kofi');
  });

  test('a paid ticket offers its receipt and share, and only then', () {
    final d = _request('PAID', mine: false);
    expect(d.canReceipt, isTrue);
    expect(d.canShare, isTrue);
    expect(_request('PENDING', mine: false).canReceipt, isFalse);
    expect(_request('DECLINED', mine: true).canShare, isFalse);
  });

  test('request again only for my own request that closed unpaid', () {
    expect(_request('DECLINED', mine: true).canRequestAgain, isTrue);
    expect(_request('EXPIRED', mine: true).canRequestAgain, isTrue);
    expect(_request('DECLINED', mine: false).canRequestAgain, isFalse);
    expect(_request('PAID', mine: true).canRequestAgain, isFalse);
  });

  test('a transfer reads its direction from who sent it', () {
    final sent = TicketDetail.fromMessage(
      _msg(
        'TRANSFER_COMPLETED',
        mine: true,
        content: 'Taxi',
        meta: {
          'amount': 40.0,
          'currency': 'GHS',
          'reference': 'AZM-TXN-2',
          'status': 'COMPLETED',
        },
      ),
      fromMe: true,
      me: _me,
      peer: _bella,
    )!;
    expect(sent.isRequest, isFalse);
    expect(sent.paid, isTrue);
    expect(sent.from.isYou, isTrue);
    expect(sent.to.name, 'Bella');
    expect(sent.eyebrow, 'You sent Bella');
    expect(sent.amountText(), 'GH\u{20B5} 40.00');
    expect(sent.note, 'Taxi');

    final got = TicketDetail.fromMessage(
      _msg(
        'TRANSFER_COMPLETED',
        mine: false,
        meta: {'amount': 35.0, 'currency': 'GHS'},
      ),
      fromMe: false,
      me: _me,
    )!;
    expect(got.eyebrow, 'Bella sent you');
    expect(got.from.name, 'Bella');
    expect(got.to.isYou, isTrue);
  });

  test('unknown values are a dash, never 0 or invented', () {
    final d = TicketDetail.fromMessage(
      _msg('TRANSFER_COMPLETED', mine: true),
      fromMe: true,
      me: _me,
    )!;
    expect(d.amountText(), '—');
    expect(d.peer.name, '—');
    expect(d.reference, isNull);
    expect(d.method, isNull);
    expect(d.note, isNull);
  });

  test('a bill, split or receipt is not a money ticket', () {
    for (final kind in ['split', 'receipt', 'bill']) {
      expect(
        TicketDetail.fromMessage(
          _msg('FINANCE_MOMENT', mine: false, meta: {'financeMoment': kind}),
          fromMe: false,
          me: _me,
        ),
        isNull,
        reason: kind,
      );
    }
    expect(
      TicketDetail.fromMessage(
        _msg('TEXT', mine: false, content: 'hi'),
        fromMe: false,
        me: _me,
      ),
      isNull,
    );
  });

  test('the receipt record carries only what the thread knows', () {
    final d = _request('PAID', mine: false);
    final e = d.receiptEntry();
    expect(e.ghs, 45.0);
    expect(e.outbound, isTrue, reason: 'I paid their request');
    expect(e.party, 'Bella');
    expect(e.status.name, 'completed');
    expect(e.reference, 'AZM-REQ-1');
    expect(e.feeGhs, isNull, reason: 'the thread does not know the fee');
  });

  test('share text names the state and never a reference it lacks', () {
    final d = TicketDetail.fromMessage(
      _msg(
        'TRANSFER_COMPLETED',
        mine: true,
        meta: {'amount': 40.0, 'currency': 'GHS', 'status': 'COMPLETED'},
      ),
      fromMe: true,
      me: _me,
      peer: _bella,
    )!;
    expect(d.shareText(), contains('GH\u{20B5} 40.00'));
    expect(d.shareText(), contains('Paid'));
    expect(d.shareText(), isNot(contains('Ref')));
  });

  test('date and time are local, readable', () {
    final d = _request('PAID', mine: false);
    expect(d.dateText(), 'Mon 14 Dec 2026');
    expect(d.timeText(), '14:05');
  });
}
