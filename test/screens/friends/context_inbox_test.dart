import 'dart:async';
import 'dart:convert';
import 'package:azaman/screens/friends/context_inbox.dart';
import 'package:azaman/screens/marketplace/order_comparison.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_chats/business_unread.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends AuthProvider {
  @override
  User? user;

  void switchTo(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'token',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _Api extends ApiClient {
  bool allowed = true;
  String incomingId = 'm';
  Completer<http.Response>? nextRead;
  int sentAfter = 0;
  bool latestAnswer = false;
  final reads = <String>[];
  final receipts = <Object?>[];
  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (endpoint.endsWith('/my-thread/read')) receipts.add(body['messageIds']);
    reads.add(
      '$endpoint ${headers?['x-azaman-business']} ${body['messageId']}',
    );
    return http.Response('{"success":true,"unreadCount":0}', 200);
  }

  final calls = <String>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('$endpoint ${headers?['x-azaman-business']}');
    final pending = nextRead;
    nextRead = null;
    if (pending != null) return pending.future;
    final message = {
      'id': incomingId,
      'text': 'Bring towels',
      'createdAt': '2026-12-21T08:00:00Z',
      'mine': false,
      'senderType': 'business',
    };
    return http.Response(
      jsonEncode({
        'success': true,
        'unreadCount': 3,
        'canChat': allowed,
        'messages': [
          message,
          for (var i = 0; i < sentAfter; i++)
            {
              ...message,
              'id': 'out$i',
              'mine': true,
              'senderType': 'user',
              'text': 'Dispatch $i',
            },
          if (latestAnswer) {...message, 'id': 'new', 'text': 'Fresh towels'},
        ],
        'conversations': [
          {
            'businessId': 'b',
            'businessName': 'Bay Hotel',
            'unreadCount': 2,
            'member': {
              'id': 'p',
              'name': 'Jo',
              'role': 'Desk',
              'azamanId': 'AZM-123456789',
            },
            'lastMessage': message,
            'lastMessagePreview': 'Reception',
            'lastMessageAt': DateTime.now()
                .toUtc()
                .subtract(const Duration(hours: 3))
                .toIso8601String(),
            'canReply': true,
          },
        ],
        'report': {
          'currency': 'GHS',
          'date': '2026-12-21',
          'previousDate': '2026-11-21',
          'orders': 2,
          'completed': 3,
          'revenueGhs': '100.10',
          'completedWithoutCedi': 1,
          'inProgress': true,
          'monthToDate': {
            'from': '2026-12-01',
            'previousFrom': '2026-11-01',
            'revenueGhs': '200.00',
            'previousRevenueGhs': '0.00',
          },
        },
      }),
      200,
    );
  }
}

Future<_Api> _open(
  WidgetTester t,
  Widget child, {
  bool allowed = true,
  _Auth? auth,
}) async {
  SharedPreferences.setMockInitialValues({});
  final api = _Api()..allowed = allowed;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        if (auth != null) authProvider.overrideWith((ref) => auth),
        apiClientProvider.overrideWithValue(api),
        shopReplyEventsProvider.overrideWithValue(const Stream.empty()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(height: 580, child: child),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Widget _inbox({required bool work, String query = ''}) => CustomScrollView(
  slivers: [ContextInbox(work: work, query: query)],
);

void main() {
  for (final work in [false, true]) {
    testWidgets(
      'account changes clear previews and reject delayed replies (work: $work)',
      (t) async {
        final auth = _Auth()..switchTo('a');
        final api = await _open(t, _inbox(work: work), auth: auth);
        final preview = find.text(work ? 'Jo' : 'Bay Hotel');
        expect(preview, findsOneWidget);
        final old = Completer<http.Response>();
        api.nextRead = old;
        final refresh = t
            .state<ContextInboxState>(find.byType(ContextInbox))
            .refresh();
        final current = Completer<http.Response>();
        api.nextRead = current;
        auth.switchTo('b');
        await t.pump();
        expect(preview, findsNothing);
        current.complete(
          http.Response(
            '{"success":true,"canChat":true,"conversations":[]}',
            200,
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(ListTile), findsNothing);
        old.completeError(Exception('previous account'));
        await refresh;
        await t.pumpAndSettle();
        expect(
          find.textContaining('Could not load conversations'),
          findsNothing,
        );
        expect(find.byType(ListTile), findsNothing);
        auth.switchTo(null);
        await t.pump();
        await t.pump(const Duration(seconds: 16));
        expect(api.calls, hasLength(3));
      },
    );
  }

  testWidgets('a cached business reply is not read until visible', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = await _open(t, _inbox(work: false));
    api.sentAfter = 35;
    final stamp = find.byKey(const ValueKey('inbox-time-b-store'));
    expect(t.widget<Text>(stamp).data, '3h');
    expect(
      t.getCenter(stamp).dy,
      closeTo(t.getCenter(find.text('Bay Hotel')).dy, 1),
    );
    await t.tap(find.text('Bay Hotel'));
    await t.pumpAndSettle();
    expect(api.reads, isEmpty);
    final list = t.widget<ListView>(
      find
          .ancestor(
            of: find.text('Dispatch 34'),
            matching: find.byType(ListView),
          )
          .first,
    );
    list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(api.reads, ['/direct-messages/my-thread/read null null']);
    expect(api.receipts, [
      ['m'],
    ]);
  });

  testWidgets('store read acknowledgements exclude unseen and outgoing rows', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = await _open(t, _inbox(work: false));
    api.sentAfter = 35;
    api.latestAnswer = true;
    await t.tap(find.text('Bay Hotel'));
    await t.pumpAndSettle();
    expect(api.receipts, [
      ['new'],
    ]);
    final list = t.widget<ListView>(
      find
          .ancestor(
            of: find.text('Fresh towels'),
            matching: find.byType(ListView),
          )
          .first,
    );
    list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(api.receipts, [
      ['new'],
      ['m'],
    ]);
    list.controller!.jumpTo(0);
    await t.pumpAndSettle();
    expect(api.receipts, hasLength(2));
  });

  testWidgets('Work inbox opens the right job without selecting it in Work', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = await _open(t, _inbox(work: true));
    expect(api.reads, isEmpty);
    expect(find.text('2'), findsOneWidget);
    final stamp = find.byKey(const ValueKey('inbox-time-b-p'));
    expect(t.getCenter(stamp).dy, closeTo(t.getCenter(find.text('Jo')).dy, 1));
    expect(t.getCenter(stamp).dx, greaterThan(t.getCenter(find.text('Jo')).dx));
    await t.tap(find.text('Jo'));
    await t.pumpAndSettle();
    expect(api.calls.last, '/business-os/employees/team/p/messages b');
    expect(api.reads, ['/business-os/employees/team/p/read b m']);
    expect(find.textContaining('Add friend'), findsOneWidget);
    await t.tap(find.textContaining('Add friend'));
    await t.pumpAndSettle();
    expect(find.textContaining('Your work messages stay here'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
  });
  testWidgets('work chat waits for an incoming row to scroll into view', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = await _open(t, _inbox(work: true));
    api.sentAfter = 35;
    await t.tap(find.text('Jo'));
    await t.pumpAndSettle();
    expect(api.reads, isEmpty);
    final list = find
        .ancestor(
          of: find.textContaining('Dispatch 34'),
          matching: find.byType(ListView),
        )
        .first;
    t
        .widget<ListView>(list)
        .controller!
        .jumpTo(t.widget<ListView>(list).controller!.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(api.reads, ['/business-os/employees/team/p/read b m']);
    await t.pump(const Duration(seconds: 13));
    await t.pumpAndSettle();
    expect(api.reads, hasLength(1));
  });
  testWidgets('off duty hides all work previews even on a stale response', (
    t,
  ) async {
    await _open(t, _inbox(work: true), allowed: false);
    expect(find.text('Jo'), findsNothing);
    expect(find.textContaining('Clock in'), findsOneWidget);
  });
  testWidgets('Marketplace opens support and never offers friendship', (
    t,
  ) async {
    final api = await _open(t, _inbox(work: false));
    await t.tap(find.text('Bay Hotel'));
    await t.pumpAndSettle();
    expect(api.calls.last, '/direct-messages/my-thread?businessId=b null');
    expect(find.text('Bring towels'), findsOneWidget);
    expect(find.textContaining('Add friend'), findsNothing);
    expect(find.byTooltip('Send reply'), findsOneWidget);
  });
  testWidgets('a business that answered shows how many wait, until read', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = await _open(t, _inbox(work: false));
    expect(find.text('2'), findsOneWidget);
    await t.tap(find.text('Bay Hotel'));
    await t.pumpAndSettle();
    expect(api.reads, ['/direct-messages/my-thread/read null null']);
    // A notice about the chat on screen makes no banner; any other does.
    const about = {'type': 'STORE_MESSAGE', 'businessId': 'b'};
    expect(OpenBusinessChat.isAbout(about), isTrue);
    expect(OpenBusinessChat.isAbout({...about, 'businessId': 'c'}), isFalse);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(OpenBusinessChat.isAbout(about), isFalse);
  });
  testWidgets('answers read behind a closed screen are not marked seen', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final api = await _open(
      t,
      const ProductQuestionScreen.support(
        businessId: 'b',
        name: 'Bay Hotel',
        canReply: true,
      ),
    );
    expect(api.reads, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(api.reads, hasLength(1));
  });
  testWidgets('the name at the top of the chat opens the business', (t) async {
    SharedPreferences.setMockInitialValues({});
    final api = _Api();
    final updates = StreamController<void>.broadcast();
    addTearDown(updates.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const ProductQuestionScreen.support(
            businessId: 'b',
            name: 'Bay Hotel',
            canReply: true,
          ),
        ),
        GoRoute(
          path: '/business/:id',
          builder: (_, state) =>
              Scaffold(body: Text('page of ${state.pathParameters['id']}')),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          shopReplyEventsProvider.overrideWithValue(updates.stream),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('business-chat-heading')));
    await t.pumpAndSettle();
    expect(find.text('page of b'), findsOneWidget);
    const about = {'type': 'STORE_MESSAGE', 'businessId': 'b'};
    expect(OpenBusinessChat.isAbout(about), isFalse);
    expect(api.reads, hasLength(1));
    api.incomingId = 'second';
    updates.add(null);
    await t.pumpAndSettle();
    expect(api.reads, hasLength(1));
    router.pop();
    await t.pumpAndSettle();
    expect(OpenBusinessChat.isAbout(about), isTrue);
    expect(api.reads, hasLength(2));
    expect(find.text('Bring towels'), findsOneWidget);
  });
  testWidgets('search narrows the loaded rows without another request', (
    t,
  ) async {
    for (final work in [true, false]) {
      final api = await _open(t, _inbox(work: work, query: '  BAY '));
      expect(find.byType(ListTile), findsOneWidget);
      expect(api.calls, hasLength(1));
      await t.pumpWidget(const SizedBox());

      // The preview is on the row, so it can be found by it too.
      await _open(t, _inbox(work: work, query: work ? 'towels' : 'reception'));
      expect(find.byType(ListTile), findsOneWidget);
      await t.pumpWidget(const SizedBox());

      await _open(t, _inbox(work: work, query: 'nobody'));
      expect(find.byType(ListTile), findsNothing);
      expect(find.text('No conversations match your search.'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets('off duty stays locked while searching', (t) async {
    await _open(t, _inbox(work: true, query: 'jo'), allowed: false);
    expect(find.text('Jo'), findsNothing);
    expect(find.textContaining('Clock in'), findsOneWidget);
  });
  testWidgets('Ghana periods preserve null, partial and zero sales', (t) async {
    final api = await _open(t, const OrderComparison('b'));
    expect(api.calls.single, '/business/order-report b');
    expect(find.text('GH₵ 100.10'), findsOneWidget);
    expect(find.textContaining('1 without cedi'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await t.tap(find.text('Month to date'));
    await t.pumpAndSettle();
    expect(find.text('GH₵ 0.00'), findsOneWidget);
    expect(find.text('GH₵ 200.00'), findsOneWidget);
  });
}
