import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat_transactions_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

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

class _Account extends AuthProvider {
  @override
  User? user;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'token': 'test',
      'role': 'USER',
    });
    notifyListeners();
  }
}

const _group = ChatContextParams(context: ChatContext.group, contextId: 'room');

class _OpenThread extends StateNotifier<PremiumChatState>
    implements PremiumChatNotifier {
  _OpenThread() : super(const PremiumChatState());

  void removeMember() => state = state.copyWith(noLongerMember: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends Fake implements ApiClient {
  final member = _Account()..select('8');
  final pages = <Completer<http.Response>>[];
  final reads = <Uri>[];
  bool removed = false;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    reads.add(Uri.parse(endpoint));
    final pending = Completer<http.Response>();
    pages.add(pending);
    return pending.future;
  }

  void reply(String id, {bool more = false}) {
    final body = result([
      {
        ...row(id, 'TRANSFER_COMPLETED'),
        'amount': '12.00',
        'currency': 'GHS',
        'expiresAt': '2020-01-01T00:00:00Z',
      },
    ]);
    body['nextCursor'] = more ? 'next' : null;
    body['hasMore'] = more;
    pages.last.complete(http.Response(jsonEncode(body), 200));
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    required bool group,
    _OpenThread? thread,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 1100);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => member),
          apiClientProvider.overrideWithValue(this),
          premiumChatProvider.overrideWith((_, params) {
            if (thread == null || params != _group) {
              throw StateError('Transaction history opened a chat');
            }
            return thread;
          }),
          groupDetailProvider.overrideWith((_, id) async {
            if (!group) throw StateError('Unexpected group lookup');
            return GroupSummary.fromJson({
              'id': id,
              'status': 'ACTIVE',
              'members': [
                {
                  'id': 'm',
                  'userId': 8,
                  if (removed) 'removedAt': '2026-01-01T00:00:00Z',
                },
              ],
            });
          }),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (_, ref, child) {
              if (thread != null) {
                ref.watch(premiumChatProvider(_group).notifier);
              }
              return ChatTransactionsScreen(
                chatId: 'room',
                group: group,
                userId: '8',
              );
            },
          ),
        ),
      ),
    );
    reply('first', more: true);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('first')), findsOneWidget);
    expect(
      reads.single.path,
      group ? '/group-chats/room/messages-v2' : '/friends/chat/room/messages',
    );
    expect(reads.single.queryParameters['view'], 'transactions');
    await tester.tap(find.text('Show older records'));
    await tester.pump();
    expect(
      reads.last.queryParameters[group ? 'cursor' : 'page'],
      group ? 'next' : '2',
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(ChatTransactionsScreen)),
      listen: false,
    );
  }
}

void main() {
  final first = find.byKey(const ValueKey('first'));
  final denied = find.text('This chat is unavailable.');
  final retry = find.text('Couldn’t load records. Try again');

  for (final group in [false, true]) {
    for (final code in [401, 403, 404, 410]) {
      testWidgets(
        'page two refusal $code retires the open history, group $group',
        (tester) async {
          final api = _History();
          await api.open(tester, group: group);
          api.pages.last.completeError(
            ApiException(statusCode: code, message: 'private'),
          );
          await tester.pump();
          expect(first, findsNothing);
          expect(denied, findsOneWidget);
          expect(retry, findsNothing);
          expect(find.textContaining('private'), findsNothing);
        },
      );
    }

    testWidgets(
      'a lost connection retains records and retries the same page, group $group',
      (tester) async {
        final api = _History();
        await api.open(tester, group: group);
        api.pages.last.completeError(TimeoutException('offline'));
        await tester.pump();
        expect(first, findsOneWidget);
        await tester.tap(retry);
        await tester.pump();
        expect(api.reads.last, api.reads[1]);
        api.reply('older');
        await tester.pump();
        expect(first, findsOneWidget);
        expect(find.byKey(const ValueKey('older')), findsOneWidget);
      },
    );
  }

  testWidgets('a returned denial also removes the external records link', (
    tester,
  ) async {
    final api = _History();
    await api.open(tester, group: false);
    api.pages.last.complete(http.Response('{}', 403));
    await tester.pump();
    expect(denied, findsOneWidget);
    expect(first, findsNothing);
    expect(find.text('Payments with this friend'), findsNothing);
  });

  testWidgets('an unavailable token refresh requires a fresh first page', (
    tester,
  ) async {
    final api = _History();
    await api.open(tester, group: false);
    api.pages.last.completeError(
      SessionUnconfirmedException(
        ApiException(statusCode: 401, message: 'offline'),
      ),
    );
    await tester.pump();
    expect(first, findsNothing);
    expect(denied, findsNothing);
    await tester.tap(retry);
    await tester.pump();
    expect(api.reads.last, api.reads.first);
    api.reply('fresh');
    await tester.pump();
    expect(find.byKey(const ValueKey('fresh')), findsOneWidget);
  });

  testWidgets(
    'losing membership invalidates a pending page without another tap',
    (tester) async {
      final api = _History();
      final container = await api.open(tester, group: true);
      api.removed = true;
      container.invalidate(groupDetailProvider('room'));
      await tester.pump();
      await tester.pump();
      expect(first, findsNothing);
      expect(denied, findsOneWidget);
      api.reply('late');
      await tester.pump();
      expect(find.byKey(const ValueKey('late')), findsNothing);
      expect(denied, findsOneWidget);
      expect(api.reads, hasLength(2));
    },
  );

  testWidgets('an open group can revoke access before a detail refresh', (
    tester,
  ) async {
    final api = _History();
    final thread = _OpenThread();
    await api.open(tester, group: true, thread: thread);
    thread.removeMember();
    api.reply('late');
    await tester.pump();
    expect(first, findsNothing);
    expect(denied, findsOneWidget);
    expect(find.byKey(const ValueKey('late')), findsNothing);
  });

  testWidgets('changing accounts and back cannot revive a pending page', (
    tester,
  ) async {
    final api = _History();
    await api.open(tester, group: false);
    api.member.select('9');
    api.member.select('8');
    api.reply('late');
    await tester.pump();
    expect(first, findsNothing);
    expect(denied, findsOneWidget);
    expect(find.byKey(const ValueKey('late')), findsNothing);
  });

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
