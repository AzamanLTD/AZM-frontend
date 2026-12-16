import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';

void main() {
  test('the demo thread shows every ticket case, from both sides', () {
    final raw = DemoSeedData.friendMessages('101')['messages'] as List;
    final msgs = [
      for (final m in raw)
        ChatMessage.fromJson(m as Map<String, dynamic>, myUserId: '1'),
    ];
    final tickets = msgs
        .where(
          (m) =>
              m.kind == MessageKind.peerTransfer ||
              m.kind == MessageKind.transferRequest ||
              m.kind == MessageKind.financeMoment,
        )
        .toList();

    final mineSent = tickets.where(
      (m) => m.isMe && m.kind == MessageKind.peerTransfer,
    );
    final mineRequested = tickets.where(
      (m) => m.isMe && m.kind == MessageKind.transferRequest,
    );
    final received = tickets.where(
      (m) => !m.isMe && m.kind == MessageKind.peerTransfer,
    );
    final theirs = tickets
        .where((m) => !m.isMe && m.kind == MessageKind.financeMoment)
        .map(ChatFinanceData.fromMessage)
        .whereType<ChatFinanceData>()
        .toList();

    expect(mineSent, isNotEmpty, reason: 'I sent');
    expect(mineRequested, isNotEmpty, reason: 'I requested');
    expect(received, isNotEmpty, reason: 'I received');
    expect(
      theirs.any((d) => d.kind == ChatFinanceKind.request && d.open),
      isTrue,
      reason: 'they requested, pending',
    );
    expect(theirs.any((d) => d.confirmedPaid), isTrue, reason: 'paid');
    expect(theirs.any((d) => d.declined), isTrue, reason: 'declined');

    // The detail page opens from every state; the ones the viewer can act on
    // carry the transfer the server made for them.
    expect(
      theirs.any((d) => d.open && d.transferId != null),
      isTrue,
      reason: 'a request waiting on me can be paid or declined',
    );
    final mine = tickets
        .where((m) => m.isMe && m.kind == MessageKind.financeMoment)
        .map(ChatFinanceData.fromMessage)
        .whereType<ChatFinanceData>()
        .toList();
    expect(mine.any((d) => d.declined), isTrue, reason: 'mine, declined');
    expect(mine.any((d) => d.expired), isTrue, reason: 'mine, expired');
  });
}
