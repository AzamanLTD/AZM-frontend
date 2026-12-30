import 'package:azaman/models/chat_message.dart';
import 'package:azaman/screens/chat_transactions_screen.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(String id, String type) => {
  'id': id,
  'senderId': 8,
  'type': type,
  'createdAt': '2026-12-28T19:00:00Z',
  'content': 'A message',
};

Map<String, dynamic> result(List<Map<String, dynamic>> rows) => {
  'success': true,
  'view': 'transactions',
  'messages': rows,
};

void main() {
  test('record menus never expose deletion, ordinary messages still do', () {
    for (final type in [
      'TRANSFER_REQUEST',
      'TRANSFER_SENT',
      'TRANSFER_COMPLETED',
      'TRANSFER_DECLINED',
      'TICKET_LINK',
      'BILL_PAY_REQUEST',
      'SUSU_EVENT',
      'FINANCE_MOMENT',
      'PAYMENT_TRANSFER',
      'MONEY_REQUEST',
      'ESCROW_TICKET',
      'TEXT',
    ]) {
      final message = ChatMessage.fromJson(row('a', type), myUserId: '8');
      expect(
        ChatMenuActions.of(message, isMe: true).delete,
        type == 'TEXT',
        reason: type,
      );
    }
  });

  for (final group in [false, true]) {
    test(
      'a conversation timer cannot hide durable records (group: $group)',
      () {
        const old = '2020-03-01T00:00:00Z';
        final records = [
          'TRANSFER_SENT',
          'TRANSFER_COMPLETED',
          'TRANSFER_DECLINED',
          'TRANSFER_REQUEST',
          'BILL_PAY_REQUEST',
          'TICKET_LINK',
          if (group) ...[
            'SUSU_EVENT',
            'FINANCE_MOMENT',
            'PAYMENT_TRANSFER',
            'MONEY_REQUEST',
            'ESCROW_TICKET',
          ],
        ];
        Map<String, dynamic> timed(String id, String type) => {
          ...row(id, type),
          'expiresAt': old,
          'disappearAfterSeconds': 60,
          'metadata': {'expiresAt': old, 'type': 'TRANSFER_COMPLETED'},
        };
        final page = ChatRecordPage.parse(
          result([
            for (final type in records) timed(type, type),
            {...timed('removed', 'TRANSFER_SENT'), 'deletedAt': old},
            {...timed('ordinary', 'TEXT'), 'content': 'TRANSFER_SENT'},
            timed('', 'TRANSFER_SENT'),
          ]),
          '8',
          group,
          null,
        );
        expect(
          page.messages.map((m) => m.id),
          group ? records : records.reversed,
        );
        for (final m in page.messages) {
          expect(m.isExpired, isFalse);
          expect(m.disappearAfterSeconds, isNull);
          expect(m.expiresAt, isNull);
          expect(m.metadata?['expiresAt'], old);
        }
        final ordinary = ChatMessage.fromJson(
          timed('ordinary', 'TEXT'),
          myUserId: '8',
        );
        expect(ordinary.isExpired, isTrue);
        expect(ordinary.isTransactionRecord, isFalse);
        expect(
          ChatMessage.fromJson(
            timed('', 'TRANSFER_SENT'),
            myUserId: '8',
          ).expiresAt,
          isNotNull,
        );
      },
    );
  }

  test('direct pages show latest first and exclude non-records', () {
    final page = ChatRecordPage.parse(
      result([
        row('a', 'TRANSFER_REQUEST'),
        row('b', 'TEXT'),
        row('c', 'TRANSFER_COMPLETED'),
      ])..['hasMore'] = true,
      '8',
      false,
      null,
    );
    expect(page.messages.map((m) => m.id), ['c', 'a']);
    expect(page.next, '2');
  });

  test('groups keep server order and cursor', () {
    final page = ChatRecordPage.parse(
      result([row('a', 'SUSU_EVENT'), row('b', 'FINANCE_MOMENT')])
        ..['nextCursor'] = 'b',
      '8',
      true,
      null,
    );
    expect(page.messages.map((m) => m.id), ['a', 'b']);
    expect(page.next, 'b');
  });

  test(
    'ignored filters and repeated cursors cannot fake a successful page',
    () {
      expect(
        () =>
            ChatRecordPage.parse(result([])..remove('view'), '8', false, null),
        throwsFormatException,
      );
      expect(
        () => ChatRecordPage.parse(
          result([row('a', 'SUSU_EVENT')])..['nextCursor'] = 'a',
          '8',
          true,
          'a',
        ),
        throwsFormatException,
      );
    },
  );
}
