// The chats of a business with its customers: who waits stands first, a
// colleague's answer carries their name, and a message counts as sent when the
// server has it, once.

import 'dart:async';

import 'package:azaman/business_chats/customer_chat_screen.dart';
import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_chats/customer_chats_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

final _now = DateTime(2026, 12, 25, 12);

class _Staff extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': 'staff',
    'username': 'staff',
    'role': 'USER',
  });
}

Json _line(
  String id,
  String text,
  DateTime at, {
  String? by,
  bool ours = false,
}) => {
  'id': id,
  'text': text,
  'createdAt': at.toUtc().toIso8601String(),
  'senderId': ours ? 'staff' : 'c1',
  'senderType': ours ? 'business' : 'user',
  'by': by,
};

class _Server extends BusinessServer {
  final chats = <Json>[
    {
      'id': 'k1',
      'user': {'id': 'c1', 'name': 'Abena'},
      'lastMessagePreview': 'Is it\nopen?',
      'lastMessageTime': _now.toUtc().toIso8601String(),
      'unreadCount': 2,
    },
    {
      'id': 'k2',
      'user': {'id': 'c2', 'name': 'Kojo'},
      'lastMessagePreview': 'Thank you',
      'lastMessageTime': _now
          .subtract(const Duration(days: 2))
          .toUtc()
          .toIso8601String(),
      'unreadCount': 0,
    },
  ];

  List<Json> lines = [
    _line('m1', 'Hello', _now.subtract(const Duration(days: 1))),
    _line(
      'm2',
      'Good morning',
      _now.subtract(const Duration(hours: 3)),
      ours: true,
      by: 'Esi',
    ),
    _line('m3', 'Is it open?', _now.subtract(const Duration(hours: 1))),
  ];
  int status = 200;
  final asked = <Map<String, String>>[];

  @override
  String get kind => 'RETAIL';

  @override
  Answer read(String path, Map<String, String> query) {
    if (status != 200) {
      return (status, {'success': false, 'message': 'Not for you.'});
    }
    switch (path) {
      case '/direct-messages/business-inbox':
        return (200, {'success': true, 'conversations': chats});
      case '/direct-messages/thread':
        asked.add(query);
        final before = query['before'];
        final limit = int.parse(query['limit']!);
        final all = [
          for (final l in lines)
            if (before == null ||
                DateTime.parse(
                  '${l['createdAt']}',
                ).isBefore(DateTime.parse(before)))
              l,
        ];
        final from = all.length > limit ? all.length - limit : 0;
        return (
          200,
          {'success': true, 'messages': all.sublist(from), 'more': from > 0},
        );
    }
    return (404, {'message': 'Not here'});
  }

  @override
  Answer act(String method, String path, Json body) {
    final line = _line('s${said.length}', '${body['text']}', _now, ours: true);
    lines = [...lines, line];
    return (200, {'success': true, 'message': line});
  }
}

late StreamController<void> _signals;

Future<void> _open(
  WidgetTester tester,
  _Server server,
  Widget page, {
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  _signals = StreamController<void>.broadcast();
  addTearDown(_signals.close);
  await showPage(
    tester,
    server,
    page,
    text: text,
    size: size,
    more: [
      authProvider.overrideWith((_) => _Staff()),
      azClockProvider.overrideWithValue(() => _now),
      customerChatSignalsProvider.overrideWithValue(_signals.stream),
    ],
  );
}

const _chat = CustomerChatScreen(businessId: 'b1', customerId: 'c1');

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

  testWidgets(
    'staff hear the customer once, never a colleague or a covered conversation',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final server = _Server();
      await _open(tester, server, _chat);
      expect(cues, isEmpty);
      server.lines.add(
        _line('colleague', 'I am here', _now, ours: true, by: 'Esi'),
      );
      _signals.add(null);
      await settle(tester);
      expect(cues, isEmpty);
      server.lines.add(
        _line('reply', 'Thank you', _now.add(const Duration(seconds: 1))),
      );
      _signals.add(null);
      await settle(tester);
      expect(cues, [ChatCue.incoming]);
      final nav = Navigator.of(tester.element(find.byType(CustomerChatScreen)));
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())),
      );
      await tester.pumpAndSettle();
      server.lines.add(
        _line('covered', 'One more', _now.add(const Duration(seconds: 2))),
      );
      _signals.add(null);
      await settle(tester);
      nav.pop();
      await tester.pumpAndSettle();
      expect(cues, [ChatCue.incoming]);
    },
  );

  testWidgets('who waits stands first, and one answer settles it', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, const CustomerChatsScreen(businessId: 'b1'));
    expect(find.text('Waiting for an answer'), findsOneWidget);
    expect(find.text('Is it open?'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(
      tester.getTopLeft(byKey('chat-c1')).dy,
      lessThan(tester.getTopLeft(byKey('chat-c2')).dy),
    );

    // A colleague answered; the signal says look again.
    server.chats[0]['unreadCount'] = 0;
    _signals.add(null);
    await settle(tester);
    expect(find.text('Waiting for an answer'), findsNothing);
    expect(find.text('All answered'), findsOneWidget);
  });

  testWidgets('a notice opens its chat on top of the list', (tester) async {
    await _open(
      tester,
      _Server(),
      const CustomerChatsScreen(businessId: 'b1', customerId: 'c1'),
    );
    expect(find.byType(CustomerChatScreen), findsOneWidget);
    final seam = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
    expect(seam, findsOneWidget);
    expect(
      tester.getTopLeft(seam).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(byKey('chat-back')).dy),
    );
    expect(
      tester.getBottomLeft(seam).dy,
      lessThan(tester.getTopLeft(byKey('chat-text')).dy),
    );
    await tapKey(tester, 'chat-back');
    expect(find.byType(CustomerChatScreen), findsNothing);
    expect(byKey('chat-c1'), findsOneWidget);
  });

  testWidgets('a colleague’s answer is ours and says who', (tester) async {
    await _open(tester, _Server(), _chat);
    expect(find.text('Esi'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Good morning')).dx,
      greaterThan(tester.getCenter(find.text('Is it open?')).dx),
    );
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('sent when the server has it; a retry is the same message', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final server = _Server()..refuse = (500, 'OOPS', 'Try later.');
    await _open(tester, server, _chat);
    await typeIn(tester, 'chat-text', '  Yes, until eight ');
    await tapKey(tester, 'chat-send');
    expect(find.textContaining('Not sent.'), findsOneWidget);
    final first = server.last.body;
    expect(first['text'], 'Yes, until eight');
    expect(first['businessId'], 'b1');
    expect(first['userId'], 'c1');

    await tester.tap(find.text('Yes, until eight'));
    await settle(tester);
    expect(server.said, hasLength(2));
    expect(server.last.body['localId'], first['localId']);
    expect(find.textContaining('Not sent.'), findsNothing);
    expect(find.text('Yes, until eight'), findsOneWidget);
    expect(cues, isEmpty);

    // Another one is another message.
    await typeIn(tester, 'chat-text', 'Come in');
    await tapKey(tester, 'chat-send');
    expect(server.last.body['localId'], isNot(first['localId']));
    expect(find.text('Come in'), findsOneWidget);
    expect(cues, [ChatCue.sent]);
  });

  testWidgets('nothing empty is sent', (tester) async {
    final server = _Server();
    await _open(tester, server, _chat);
    await typeIn(tester, 'chat-text', '   ');
    await tapKey(tester, 'chat-send');
    expect(server.said, isEmpty);
  });

  testWidgets('a long chat reads older parts as somebody scrolls', (
    tester,
  ) async {
    final server = _Server()
      ..lines = [
        for (var i = 0; i < 90; i++)
          _line('m$i', 'Line $i', _now.subtract(Duration(minutes: 90 - i))),
      ];
    await _open(tester, server, _chat);
    expect(find.text('Line 89'), findsOneWidget);
    expect(server.asked, hasLength(1));
    for (var i = 0; i < 14; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await settle(tester);
    }
    expect(find.text('Line 0'), findsOneWidget);
    // Two older parts, each asked for once.
    expect(server.asked.where((q) => q['before'] != null), hasLength(2));

    // What comes in later joins what is there.
    server.lines = [...server.lines, _line('new', 'One more', _now)];
    _signals.add(null);
    await settle(tester);
    expect(find.text('Line 0'), findsOneWidget);
  });

  testWidgets('somebody who may no longer read it keeps nothing of it', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, _chat);
    expect(find.text('Is it open?'), findsOneWidget);
    server.status = 403;
    _signals.add(null);
    await settle(tester);
    expect(find.text('Is it open?'), findsNothing);
    expect(byKey('chat-text'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await _open(
      tester,
      _Server(),
      const CustomerChatsScreen(businessId: 'b1'),
      text: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'chat-c1');
    expect(tester.takeException(), isNull);
  });
}
