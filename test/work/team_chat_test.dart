import 'dart:async';
import 'dart:convert';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/work/team_chat.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Api extends ApiClient {
  final posts = <String>[];
  final stores = <String?>[];
  bool fail = true;
  Completer<http.Response>? firstHistory;
  int historyReads = 0;
  int badgeReads = 0;
  Completer<http.Response>? badge;
  bool onDuty = true;
  final history = <Map<String, dynamic>>[];
  int? refusal;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    stores.add(headers?['x-azaman-business']);
    if (endpoint.endsWith('/team/unread')) {
      badgeReads++;
      if (badge != null) return badge!.future;
      return http.Response(
        jsonEncode({
          'success': true,
          'canChat': onDuty,
          'unreadCount': onDuty ? 5 : null,
        }),
        200,
      );
    }
    if (endpoint.endsWith('/team')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'canChat': true,
          'members': [
            for (final id in ['one', 'two'])
              {
                'name': 'Same name',
                'id': id,
                'role': 'FRONT_DESK',
                'onDuty': id == 'one',
              },
          ],
        }),
        200,
      );
    }
    expect(endpoint, endsWith('/team/two/messages'));
    historyReads++;
    if (historyReads == 1 && firstHistory != null) return firstHistory!.future;
    if (refusal != null) {
      throw ApiException(message: 'No access', statusCode: refusal!);
    }
    return http.Response(
      jsonEncode({'success': true, 'messages': history}),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    stores.add(headers?['x-azaman-business']);
    if (endpoint.endsWith('/team/two/read')) {
      return http.Response('{"success":true,"unreadCount":0}', 200);
    }
    expect(endpoint, endsWith('/team/two/messages'));
    posts.add(body['requestId']);
    if (fail) return http.Response('{"success":true}', 200);
    return http.Response(
      jsonEncode({
        'success': true,
        'message': {
          'id': 'ok',
          'text': body['text'],
          'mine': true,
          'createdAt': '2026-12-21T12:00:00Z',
        },
      }),
      200,
    );
  }
}

class _Member extends AuthProvider {
  @override
  User? user;
  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'email': '$id@example.com',
      'role': 'USER',
    });
    notifyListeners();
  }
}

const _shop = Workplace(
  id: 'shop2',
  businessName: 'Second store',
  vertical: 'Shop',
  roleLabel: 'Cashier',
);
final _selected = StateProvider<Workplace>((ref) => _shop);
Future<void> _open(
  WidgetTester tester,
  _Api api,
  _Member member, {
  bool inbox = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith((_) => member),
        currentWorkplaceProvider.overrideWith((ref) => ref.watch(_selected)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openTeamChat(
                context,
                _shop,
                Colleague({
                  'id': 'two',
                  'name': 'Kojo',
                  'role': 'Cook',
                }, canChat: true),
                fromInbox: inbox,
              ),
              child: const Text('Open team chat'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open team chat'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  final cues = <ChatCue>[];
  setUp(() {
    cues.clear();
    ChatSounds.resetForTesting();
    ChatSounds.debugPlayer = (cue) async {
      cues.add(cue);
    };
  });
  tearDown(ChatSounds.resetForTesting);

  Future<void> badgePage(WidgetTester tester, _Api api, _Member member) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((_) => member),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                WorkUnreadLabel(Text('Work')),
                WorkUnreadLabel(Text('Work again')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'overlapping Work labels share one read, with no background polling',
    (tester) async {
      final api = _Api();
      await badgePage(tester, api, _Member()..select('ama'));
      expect(api.badgeReads, 1);
      expect(find.text('5'), findsNWidgets(2));
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(api.badgeReads, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(minutes: 2));
      await tester.pump();
      expect(api.badgeReads, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(api.badgeReads, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'an off-duty answer expires even while the Work tab stays visible',
    (tester) async {
      final api = _Api()..onDuty = false;
      await badgePage(tester, api, _Member()..select('ama'));
      api.onDuty = true;
      await tester.pump(const Duration(minutes: 14));
      expect(api.badgeReads, 1);
      expect(find.text('5'), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(api.badgeReads, 2);
      expect(find.text('5'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'an old account response cannot replace or reschedule the new count',
    (tester) async {
      final delayed = Completer<http.Response>();
      final api = _Api()..badge = delayed;
      final member = _Member()..select('ama');
      await badgePage(tester, api, member);
      api.badge = null;
      member.select('kwesi');
      await tester.pumpAndSettle();
      delayed.complete(
        http.Response('{"success":true,"canChat":true,"unreadCount":7}', 200),
      );
      await tester.pumpAndSettle();
      expect(find.text('5'), findsNWidgets(2));
      expect(find.text('7'), findsNothing);
      expect(api.badgeReads, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'work polls announce a fresh reply once and stay silent on resume',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api();
      Map<String, dynamic> line(int i, {bool mine = false}) => {
        'id': 'work-$i',
        'text': 'note $i',
        'mine': mine,
        'createdAt': '2026-12-21T12:00:0${i}Z',
      };
      api.history.add(line(1, mine: true));
      await _open(tester, api, _Member()..select('ama'));
      await tester.pumpAndSettle();
      api.history.add(line(2, mine: true));
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(cues, isEmpty);
      api.history.add(line(3));
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(cues, [ChatCue.incoming]);
      await tester.pump(const Duration(seconds: 12));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      api.history.add(line(4));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('note 4'), findsOneWidget);
      expect(cues, [ChatCue.incoming]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a confirmed team send plays once and a repeated id stays silent',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api()..fail = false;
      await _open(tester, api, _Member()..select('ama'));
      for (final draft in ['Hello', 'Second']) {
        await tester.enterText(find.byType(TextField), draft);
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(cues, [ChatCue.sent]);
        expect(
          ChatSounds.lastOutcome(ChatCue.sent),
          draft == 'Hello' ? CueOutcome.requested : CueOutcome.repeated,
        );
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final inbox in [true, false]) {
    testWidgets(
      'staff chat drops the draft permanently on ${inbox ? 'account' : 'workplace'} change',
      (tester) async {
        final api = _Api();
        final member = _Member()..select('ama');
        await _open(tester, api, member, inbox: inbox);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'private draft');
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(TextField)),
          listen: false,
        );
        if (inbox) {
          member.select('kojo');
        } else {
          scope.read(_selected.notifier).state = const Workplace(
            id: 'other',
            businessName: 'Other',
            vertical: 'Shop',
            roleLabel: 'Manager',
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('private draft'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        if (inbox) {
          member.select('ama');
        } else {
          scope.read(_selected.notifier).state = _shop;
        }
        await tester.pump(const Duration(seconds: 13));
        expect(
          find.text('This work conversation is no longer available.'),
          findsOneWidget,
        );
        expect(api.historyReads, 1);
        expect(api.posts, isEmpty);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'a resumed staff chat reloads after a delayed first read without waiting for the timer',
    (tester) async {
      final delayed = Completer<http.Response>();
      final api = _Api()..firstHistory = delayed;
      await _open(tester, api, _Member()..select('ama'));
      expect(api.historyReads, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      delayed.complete(http.Response('{"success":true,"messages":[]}', 200));
      await tester.pump();
      await tester.pump();
      expect(api.historyReads, 2);
      expect(find.text('Start a work conversation'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('a withdrawn conversation clears its draft and stops polling', (
    tester,
  ) async {
    final api = _Api();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _open(tester, api, _Member()..select('ama'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'private draft');
    api.refusal = 410;
    await tester.pump(const Duration(seconds: 13));
    expect(api.historyReads, 2);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.text('This work conversation is no longer available.'),
      findsOneWidget,
    );
    expect(find.text('private draft'), findsNothing);
    await tester.pump(const Duration(seconds: 13));
    expect(api.historyReads, 2);
    await tester.pumpWidget(const SizedBox());
  });
  test(
    'missing workplace is never silently replaced by the first job',
    () async {
      final api = _Api();
      await expectLater(TeamChat(api, '').members(), throwsFormatException);
      expect(api.stores, isEmpty);
    },
  );
  testWidgets('off-duty chat uses a stable identity and retries only on tap', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Api();
    const job = Workplace(
      id: 'shop2',
      businessName: 'Second store',
      vertical: 'Shop',
      roleLabel: 'Cashier',
      highestRole: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((_) => _Member()..select('ama')),
          currentWorkplaceProvider.overrideWithValue(job),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: WorkTeamTab(
              workplace: job,
              tone: WorkTone.of(job),
              bottomInset: 0,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Same name'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('message-two')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Can you cover Friday?');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Send not confirmed'), findsOneWidget);
    expect(api.posts, hasLength(1));
    api.fail = false;
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(api.posts, hasLength(2));
    expect(api.posts.first, api.posts.last);
    expect(cues, isEmpty);
    expect(api.stores, everyElement('shop2'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('Can you cover Friday?'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
}
