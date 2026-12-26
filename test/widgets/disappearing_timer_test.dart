// The timer sheet marks a choice only once the server has it, and says why
// when it does not.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/disappearing_message_timer_sheet.dart';
import 'package:azaman/widgets/group_chat/group_note_line.dart';

import '../support/chat_server_fake.dart';

const _params = ChatContextParams(context: ChatContext.group, contextId: 'g1');

late Future<http.Response> Function(http.Request) _timer;
late List<Object?> _asked;

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late FakeChatSocket socket;
  late ProviderContainer c;

  http.runWithClient(
    () => apiClient,
    () => MockClient((request) async {
      if (request.url.path.endsWith('/group-chats/g1/disappearing')) {
        _asked.add((jsonDecode(request.body) as Map)['seconds']);
        return _timer(request);
      }
      return _json(200, {
        'success': true,
        'messages': [],
        'disappearAfterSeconds': 3600,
      });
    }),
  );

  setUp(() {
    socket = prepareChat();
    _asked = [];
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  int? timer() => c.read(premiumChatProvider(_params)).disappearAfterSeconds;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    c = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => SignedInMember())],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(premiumChatProvider(_params));
              return Center(
                child: TextButton(
                  onPressed: () => showDisappearTimerSheet(context, _params),
                  child: const Text('open'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 30));
  }

  bool marked(WidgetTester tester, int seconds) =>
      tester.widget<ListTile>(find.byKey(ValueKey('timer-$seconds'))).selected;

  testWidgets('opens on the timer the server holds, and waits for its yes', (
    tester,
  ) async {
    final answer = Completer<http.Response>();
    _timer = (_) => answer.future;
    await open(tester);
    expect(marked(tester, 3600), isTrue);

    await tester.tap(find.byKey(const ValueKey('timer-86400')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_asked, [86400]);
    expect(marked(tester, 86400), isFalse);
    expect(timer(), 3600);

    answer.complete(_json(200, {'success': true}));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(timer(), 86400);
    expect(find.text('Disappearing messages'), findsNothing);
    await end(tester);
  });

  testWidgets('a refusal is said in the sheet and nothing changes', (
    tester,
  ) async {
    _timer = (_) async => _json(403, {
      'success': false,
      'code': 'ADMIN_ONLY',
      'message': 'Only an admin can change this.',
    });
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('timer-0')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_asked, [0]);
    expect(find.byKey(const ValueKey('timer-refused')), findsOneWidget);
    expect(marked(tester, 3600), isTrue);
    expect(timer(), 3600);
    await end(tester);
  });

  testWidgets('a change by somebody else moves the mark, off included', (
    tester,
  ) async {
    _timer = (_) async => _json(200, {'success': true});
    await open(tester);
    for (final (context, id, seconds, mark) in [
      ('group', 'g1', 60, 60),
      ('group', 'g2', 300, 60),
      ('friend', 'g1', 300, 60),
      ('group', 'g1', null, 0),
    ]) {
      socket.receive('chat_timer_changed', {
        'context': context,
        'contextId': id,
        'seconds': seconds,
        'byId': friend,
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(marked(tester, mark), isTrue, reason: '$context $id $seconds');
    }
    await end(tester);
  });

  test('my own change reads as mine', () {
    String line(int? seconds) => groupNoteText(
      ChatMessage.fromJson({
        'id': 'n1',
        'groupId': 'g1',
        'senderId': null,
        'messageType': 'SYSTEM',
        'content': 'ama changed the timer',
        'metadata': {'kind': 'CHAT_TIMER', 'actorId': me, 'seconds': seconds},
        'createdAt': timeOf(1).toIso8601String(),
      }, myUserId: '$me'),
      group: null,
      myUserId: '$me',
    );
    expect(line(null), 'You turned off disappearing messages');
    expect(line(3600), 'You set new messages to disappear after 1 hour');
  });
}
