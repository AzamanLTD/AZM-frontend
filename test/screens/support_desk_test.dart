// Writing to Azaman in the app: Help offers it only where the server has it,
// typed words survive a failed send, and sending again is never kept twice.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/support/support_conversation_screen.dart';
import 'package:azaman/screens/support/support_messages_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/utils/friendly_date_time.dart';

/// A small copy of the server's support desk.
class _Server {
  bool hasDesk = true;
  bool offline = false;

  /// Keeps the message, then loses the answer on its way back.
  bool loseAnswer = false;
  Map<String, dynamic>? refusal;
  bool someoneOn = true;
  String? nextOnAt;
  int pageSize = 20;

  /// Holds the next answer back until it is completed.
  Completer<void>? hold;

  final conversations = <Map<String, dynamic>>[];
  final messages = <String, List<Map<String, dynamic>>>{};
  final bodies = <Map<String, dynamic>>[];
  final _kept = <String, String>{};
  int _count = 0;

  Map<String, dynamic> add(
    String id, {
    String topic = 'ORDER',
    String status = 'OPEN',
  }) {
    final row = {
      'id': id,
      'reference': 'S-${1001 + conversations.length}',
      'kind': 'PROBLEM',
      'topic': topic,
      'status': status,
      'unread': false,
    };
    conversations.insert(0, row);
    messages[id] = [];
    return row;
  }

  void say(
    String id,
    String text, {
    bool support = false,
    bool seen = false,
    String? imageUrl,
  }) {
    final n = _count++;
    messages[id]!.add({
      'id': 'm$n',
      'fromSupport': support,
      'text': text,
      'imageUrl': imageUrl,
      'createdAt': DateTime.utc(2026, 12, 24, 9, n).toIso8601String(),
      'seenBySupport': support ? null : seen,
    });
  }

  Map<String, dynamic> _row(Map<String, dynamic> c) {
    final last = messages[c['id']]!.last;
    return {
      ...c,
      'lastMessageAt': last['createdAt'],
      'lastMessage': {
        'fromSupport': last['fromSupport'],
        'text': last['text'],
        'hasImage': last['imageUrl'] != null,
        'at': last['createdAt'],
      },
    };
  }

  Map<String, dynamic> get _desk => {
    'someoneOn': someoneOn,
    'nextOnAt': nextOnAt,
  };

  http.Response _json(int status, Map<String, dynamic> body) =>
      http.Response.bytes(
        utf8.encode(jsonEncode({'success': status < 400, ...body})),
        status,
        headers: {'content-type': 'application/json'},
      );

  http.Response _thread(String id, {String? cursor}) {
    final all = messages[id]!;
    final end = cursor == null ? all.length : int.parse(cursor);
    final start = end > pageSize ? end - pageSize : 0;
    return _json(200, {
      'conversation': _row(conversations.firstWhere((c) => c['id'] == id)),
      'messages': all.sublist(start, end),
      'olderCursor': start == 0 ? null : '$start',
      'desk': _desk,
    });
  }

  Future<http.Response> handle(http.Request req) async {
    final waiting = hold;
    hold = null;
    await waiting?.future;
    if (offline) throw http.ClientException('off');
    if (!hasDesk) return _json(404, {'message': 'Not found'});
    final path = req.url.path.replaceFirst(RegExp('^/api'), '');
    final id = path.split('/').elementAtOrNull(2);
    if (req.method == 'GET') {
      if (id == null) {
        return _json(200, {
          'conversations': [for (final c in conversations) _row(c)],
          'nextCursor': null,
          'desk': _desk,
        });
      }
      return _thread(id, cursor: req.url.queryParameters['cursor']);
    }
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    bodies.add(body);
    if (refusal != null) return _json(429, refusal!);
    final to = _kept.putIfAbsent(body['sendOnceId'] as String, () {
      final to = id ?? 'c${conversations.length + 1}';
      if (id == null) add(to, topic: body['topic'] as String, status: 'NEW');
      say(to, body['text'] as String, imageUrl: body['imageUrl'] as String?);
      return to;
    });
    if (loseAnswer) throw http.ClientException('lost');
    return _thread(to);
  }
}

void main() {
  late _Server server;
  late StreamController<String> news;
  late SupportDrafts drafts;
  late List<String> uploads;

  setUp(() {
    server = _Server();
    news = StreamController<String>.broadcast();
    drafts = SupportDrafts();
    uploads = [];
    addTearDown(news.close);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (_) async => null,
        );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(
    WidgetTester tester,
    String location, {
    Size size = const Size(390, 1800),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/help',
          builder: (_, _) => const SupportScreen(inApp: true),
        ),
        GoRoute(
          path: '/support',
          builder: (_, _) => const SupportMessagesScreen(),
        ),
        GoRoute(
          path: '/support/:id',
          builder: (_, state) =>
              SupportConversationScreen(id: state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supportServiceProvider.overrideWithValue(
            SupportService(
              ApiClient(client: MockClient(server.handle)),
              upload: (picture) async {
                uploads.add(picture.path);
                return 'https://pictures.test/${uploads.length}.jpg';
              },
            ),
          ),
          supportNewsProvider.overrideWithValue(news.stream),
          supportDraftsProvider.overrideWithValue(drafts),
          supportPictureProvider.overrideWithValue(
            () async => File('chosen.jpg'),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  final box = find.byKey(const ValueKey('support_text'));

  group('Help', () {
    testWidgets('a server without the desk: the page is as before', (
      tester,
    ) async {
      server.hasDesk = false;
      await open(tester, '/help');
      expect(find.text('Write to us'), findsOneWidget);
      expect(find.text('support@azaman.me'), findsOneWidget);
      expect(find.text('Your messages'), findsNothing);
      expect(find.text('Send an email'), findsNothing);
    });

    testWidgets('no connection: the address is still there', (tester) async {
      server.offline = true;
      await open(tester, '/help');
      expect(find.text('Write to us'), findsOneWidget);
      expect(find.text('support@azaman.me'), findsOneWidget);
    });

    testWidgets('offers the app and keeps the address', (tester) async {
      await open(tester, '/help');
      expect(find.text('Someone from Azaman is on now.'), findsOneWidget);
      expect(find.text('Send an email'), findsOneWidget);
      expect(find.text('support@azaman.me'), findsOneWidget);
      expect(
        find.text('Your messages'),
        findsNothing,
        reason: 'nothing written yet',
      );
    });

    testWidgets('says when an answer is waiting', (tester) async {
      server
        ..add('c1')
        ..say('c1', 'Hello', support: true);
      server.conversations.single['unread'] = true;
      await open(tester, '/help');
      expect(find.text('You have a new answer'), findsOneWidget);
    });
  });

  group('hours', () {
    test('say who is on, when the next one is, and never a waiting time', () {
      final next = DateTime.utc(2026, 12, 25, 8);
      expect(
        SupportHours.fromJson(const {'someoneOn': true, 'nextOnAt': null}).line,
        'Someone from Azaman is on now.',
      );
      expect(
        SupportHours(someoneOn: false, nextOnAt: next).line,
        'Nobody is on right now. Next on ${friendlyDateTime(next)}.',
      );
      expect(
        const SupportHours(someoneOn: false).line,
        startsWith('Nobody is on right now. Your message waits'),
      );
    });
  });

  group('the form', () {
    Future<void> openForm(WidgetTester tester) async {
      await open(tester, '/help');
      await tap(tester, find.text('Write to us'));
    }

    testWidgets('asks for what is missing before anything is sent', (
      tester,
    ) async {
      await openForm(tester);
      await tap(tester, find.text('Send'));
      expect(find.text('Choose what it is about.'), findsOneWidget);
      await tap(tester, find.text('An order'));
      await tap(tester, find.text('Send'));
      expect(find.text('Write what happened.'), findsOneWidget);
      expect(server.bodies, isEmpty);
    });

    testWidgets('sends, then opens the conversation', (tester) async {
      await openForm(tester);
      await tap(tester, find.text('Feedback'));
      await tap(tester, find.text('Money and payments'));
      await tester.enterText(box, '  I paid twice  ');
      await tap(tester, find.text('Send'));

      final body = {...server.bodies.single};
      expect(body.remove('sendOnceId'), isNotEmpty);
      expect(body, {
        'kind': 'FEEDBACK',
        'topic': 'PAYMENTS',
        'text': 'I paid twice',
      });
      expect(find.byType(SupportConversationScreen), findsOneWidget);
      expect(find.text('I paid twice'), findsOneWidget);
      expect(find.textContaining('S-1001'), findsOneWidget);
      expect(drafts.of(SupportDrafts.form).text, isEmpty);
    });

    testWidgets('a lost answer keeps the words, and is not sent twice', (
      tester,
    ) async {
      server.loseAnswer = true;
      await openForm(tester);
      await tap(tester, find.text('An order'));
      await tester.enterText(box, 'Where is it?');
      await tap(tester, find.text('Send'));
      expect(find.textContaining('never sends it twice'), findsOneWidget);
      expect(find.text('Where is it?'), findsOneWidget);

      server.loseAnswer = false;
      await tap(tester, find.text('Send'));
      expect(server.bodies, hasLength(2));
      expect(server.bodies[0]['sendOnceId'], server.bodies[1]['sendOnceId']);
      expect(server.conversations, hasLength(1));
      expect(server.messages['c1'], hasLength(1));
      expect(find.byType(SupportConversationScreen), findsOneWidget);
    });

    testWidgets('leaving the page keeps what was typed', (tester) async {
      await openForm(tester);
      await tester.enterText(box, 'Half a thought');
      await tester.pageBack();
      await settle(tester);
      await tap(tester, find.text('Write to us'));
      expect(find.text('Half a thought'), findsOneWidget);
    });

    testWidgets('a limit is told in the words of the server', (tester) async {
      server.refusal = {
        'code': 'SUPPORT_LIMIT',
        'message': 'You have opened many conversations today.',
      };
      await openForm(tester);
      await tap(tester, find.text('An order'));
      await tester.enterText(box, 'Again');
      await tap(tester, find.text('Send'));
      expect(
        find.text('You have opened many conversations today.'),
        findsOneWidget,
      );
      expect(find.text('Again'), findsOneWidget);
    });

    testWidgets('a picture is uploaded once, however often it is sent', (
      tester,
    ) async {
      server.loseAnswer = true;
      await openForm(tester);
      await tap(tester, find.text('An order'));
      await tester.enterText(box, 'See this');
      await tap(tester, find.text('Add a picture'));
      expect(find.text('Picture added'), findsOneWidget);
      await tap(tester, find.text('Send'));
      server.loseAnswer = false;
      await tap(tester, find.text('Send'));
      expect(uploads, ['chosen.jpg']);
      expect(server.bodies.last['imageUrl'], 'https://pictures.test/1.jpg');
      expect(server.messages['c1'], hasLength(1));
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await open(tester, '/help', size: const Size(320, 568), textScale: 2);
      await tester.scrollUntilVisible(
        find.text('Write to us'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('Write to us'));
      await tester.ensureVisible(find.text('Send'));
      expect(tester.takeException(), isNull);
    });
  });

  group('a conversation', () {
    setUp(() => server.add('c1'));

    testWidgets('a failed load is a failure that can be tried again', (
      tester,
    ) async {
      server.say('c1', 'Hello');
      server.offline = true;
      await open(tester, '/support/c1');
      expect(box, findsNothing);
      server.offline = false;
      await tap(tester, find.text('Try again'));
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('shows a message only once the server has it', (tester) async {
      server.say('c1', 'Hello', seen: true);
      await open(tester, '/support/c1');
      expect(find.text('Seen by support'), findsOneWidget);

      final hold = server.hold = Completer<void>();
      await tester.enterText(box, 'Any news?');
      await tester.pump();
      await tap(tester, find.byTooltip('Send'));
      expect(server.messages['c1'], hasLength(1));
      expect(find.byTooltip('Sending'), findsOneWidget);
      hold.complete();
      await settle(tester);
      expect(find.text('Any news?'), findsOneWidget);
      expect(tester.widget<TextField>(box).controller!.text, isEmpty);
      expect(server.messages['c1'], hasLength(2));
    });

    testWidgets('changed words after a failure are a new message', (
      tester,
    ) async {
      server.say('c1', 'Hello');
      await open(tester, '/support/c1');
      server.offline = true;
      await tester.enterText(box, 'One');
      await tester.pump();
      await tap(tester, find.byTooltip('Send'));
      expect(tester.widget<TextField>(box).controller!.text, 'One');
      final first = drafts.of('c1');
      expect(first.text, 'One');

      server.offline = false;
      server.loseAnswer = true;
      await tap(tester, find.byTooltip('Send'));
      server.loseAnswer = false;
      await tester.enterText(box, 'One, two');
      await tester.pump();
      await tap(tester, find.byTooltip('Send'));
      expect(server.bodies, hasLength(2));
      expect(
        server.bodies[0]['sendOnceId'],
        isNot(server.bodies[1]['sendOnceId']),
      );
      expect(
        [for (final m in server.messages['c1']!) m['text']],
        ['Hello', 'One', 'One, two'],
      );
    });

    testWidgets('an answer appears when its notice comes in', (tester) async {
      server.say('c1', 'Hello');
      await open(tester, '/support/c1');
      server.say('c1', 'We are looking.', support: true);
      news.add('another');
      await settle(tester);
      expect(find.text('We are looking.'), findsNothing);
      news.add('c1');
      await settle(tester);
      expect(find.text('We are looking.'), findsOneWidget);
    });

    testWidgets('earlier messages are kept when a new one arrives', (
      tester,
    ) async {
      server.pageSize = 2;
      for (final text in ['one', 'two', 'three']) {
        server.say('c1', text);
      }
      await open(tester, '/support/c1');
      expect(find.text('one'), findsNothing);
      await tap(tester, find.text('Show earlier'));
      expect(find.text('one'), findsOneWidget);
      expect(find.text('Show earlier'), findsNothing);
      server.say('c1', 'four', support: true);
      news.add('c1');
      await settle(tester);
      for (final text in ['one', 'two', 'three', 'four']) {
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('a solved one says that writing opens it again', (
      tester,
    ) async {
      server.conversations.single['status'] = 'SOLVED';
      server.say('c1', 'Fixed', support: true);
      await open(tester, '/support/c1');
      expect(
        find.textContaining('Solved. Write again to open it.'),
        findsOneWidget,
      );
    });

    testWidgets('fits a small phone with large text', (tester) async {
      server
        ..say('c1', 'A long question about an order that never came.')
        ..say('c1', 'We are looking into it.', support: true);
      await open(
        tester,
        '/support/c1',
        size: const Size(320, 568),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });
  });

  group('your messages', () {
    testWidgets('lists them, and opens one', (tester) async {
      server
        ..add('c1', topic: 'ACCOUNT', status: 'SOLVED')
        ..say('c1', 'I cannot sign in')
        ..add('c2', topic: 'SOMETHING_NEWER', status: 'WAITING')
        ..say('c2', 'Which day was it?', support: true);
      server.conversations.first['unread'] = true;
      await open(tester, '/support');
      expect(find.text('My account'), findsOneWidget);
      expect(find.text('Solved'), findsOneWidget);
      expect(find.text('New answer'), findsOneWidget);
      expect(find.text('Azaman: Which day was it?'), findsOneWidget);
      await tap(tester, find.text('Azaman: Which day was it?'));
      expect(find.byType(SupportConversationScreen), findsOneWidget);
    });

    testWidgets('a failed load is never an empty list', (tester) async {
      server.offline = true;
      await open(tester, '/support');
      expect(find.text('You have not written to us yet.'), findsNothing);
      server.offline = false;
      await tap(tester, find.text('Try again'));
      expect(find.text('You have not written to us yet.'), findsOneWidget);
    });

    testWidgets('an older server: says so and gives the address', (
      tester,
    ) async {
      server.hasDesk = false;
      await open(tester, '/support');
      expect(find.textContaining('support@azaman.me'), findsOneWidget);
      expect(find.text('You have not written to us yet.'), findsNothing);
    });
  });
}
