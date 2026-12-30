// A group chat tells the server how far the member has read. It may only do
// that for the newest message, while that message is really on screen: the app
// in front, nothing over the chat, and the list at its newest end.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/chat_notice_store.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart' show useSecureStorage;

const _params = ChatContextParams(context: ChatContext.group, contextId: 'g1');

/// An in-memory socket: it records what the app sends and lets the test play
/// the server's events. Nothing touches a network.
class _FakeSocket extends Fake implements io.Socket {
  @override
  bool connected = true;

  final sent = <(String, dynamic)>[];
  final _handlers = <String, List<Function>>{};

  @override
  void emit(String event, [dynamic data]) => sent.add((event, data));

  Function? reactionAck;
  @override
  void emitWithAck(
    String event,
    dynamic data, {
    Function? ack,
    bool binary = false,
  }) {
    sent.add((event, data));
    if (event == 'react_to_message') reactionAck = ack;
  }

  @override
  Function() on(String event, dynamic Function(dynamic) handler) {
    final handlers = _handlers.putIfAbsent(event, () => [])..add(handler);
    return () => handlers.remove(handler);
  }

  void receive(String event, [dynamic data]) {
    for (final handler in [...?_handlers[event]]) {
      handler(data);
    }
  }

  /// The message ids reported as read, in order.
  List<String> get marks => [
    for (final (event, data) in sent)
      if (event == 'group_mark_read' && data['groupId'] == 'g1')
        data['lastMessageId'] as String,
  ];
}

class _FixedAuth extends AuthProvider {
  _FixedAuth({this.signedIn = false});
  final bool signedIn;

  @override
  bool get isAuthenticated => signedIn;

  @override
  User? get user => User(
    id: '7',
    username: 'me',
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

class _SeededChat extends PremiumChatNotifier {
  _SeededChat(super.ref, super.params, this.count);
  final int count;

  /// There is no server here to read missed messages from.
  @override
  Future<void> catchUp() async {}

  @override
  Future<void> loadMessages({bool loadMore = false}) async {
    if (loadMore) return;
    state = state.copyWith(
      messages: [
        for (var i = count; i > 0; i--)
          ChatMessage(
            id: 'm$i',
            localId: 'm$i',
            senderId: '2',
            senderUsername: 'ama',
            isMe: false,
            text: 'Message $i',
            kind: MessageKind.text,
            timestamp: DateTime(2026, 12, 7, 10, i),
            status: MessageStatus.sent,
          ),
      ],
      isLoading: false,
      hasMore: false,
    );
  }
}

Map<String, dynamic> _incoming(
  String id, {
  String groupId = 'g1',
  String type = 'TEXT',
}) => {
  'id': id,
  'localId': id,
  'groupId': groupId,
  'senderId': 2,
  'senderUsername': 'ama',
  'content': 'Hello $id',
  'type': type,
  'createdAt': DateTime(2026, 12, 7, 12).toIso8601String(),
};

void main() {
  late _FakeSocket socket;

  setUp(() {
    SharedPreferences.setMockInitialValues({'azaman_theme': 1});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    socket = _FakeSocket();
    SocketService.instance.rawSocketForTesting = socket;
  });

  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> open(
    WidgetTester tester, {
    int count = 40,
    bool foreground = true,
    bool signedIn = false,
  }) async {
    if (foreground) lifecycle(tester, [AppLifecycleState.resumed]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _FixedAuth(signedIn: signedIn)),
          premiumChatProvider.overrideWith(
            (ref, p) => _SeededChat(ref, p, count),
          ),
          groupDetailProvider.overrideWith(
            (ref, id) async => GroupSummary(
              id: id,
              name: 'Market Mamas',
              status: 'ACTIVE',
              members: const [],
              updatedAt: DateTime(2026, 12, 1),
            ),
          ),
          susuInitiationStatusProvider.overrideWith((ref, id) async => null),
        ],
        child: const MaterialApp(home: GroupChatScreen(groupId: 'g1')),
      ),
    );
    await settle(tester);
  }

  /// A test that closes the chat at the end, so none of its timers outlive it.
  void chatTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });
  }

  ScrollPosition position(WidgetTester tester) => tester
      .widget<CustomScrollView>(find.byType(CustomScrollView))
      .controller!
      .position;

  chatTest('opening a group marks its newest message once', (tester) async {
    await open(tester);
    expect(socket.marks, ['m40']);

    // Rebuilding and small movements do not repeat it.
    position(tester).jumpTo(4);
    await settle(tester);
    position(tester).jumpTo(0);
    await settle(tester);
    expect(socket.marks, ['m40']);
  });

  chatTest('an empty group marks nothing', (tester) async {
    await open(tester, count: 0);
    expect(socket.marks, isEmpty);
  });

  chatTest('the visible group message clears only its own stored alert', (
    tester,
  ) async {
    useSecureStorage({});
    expect(
      await ChatNoticeStore.save('7', [
        for (final key in ['group:g1', 'friend:g1'])
          ChatNoticeStore.entry(
            owner: '7',
            thread: key,
            message: 'm40',
            created: DateTime.utc(2026, 12, 7),
          )!,
      ]),
      isTrue,
    );
    await open(tester, signedIn: true);
    expect(socket.marks, ['m40']);
    final other = (await ChatNoticeStore.load('7')).single;
    expect(ChatNoticeStore.threadOf(other), 'friend:g1');
  });

  chatTest('a new message on screen is marked', (tester) async {
    await open(tester);
    socket.receive('new_group_message', _incoming('n1'));
    await settle(tester);
    expect(socket.marks, ['m40', 'n1']);
    // The older event would mark it without checking the screen.
    expect(socket.sent.where((e) => e.$1 == 'mark_messages_read'), isEmpty);
  });

  chatTest('a Susu event card is marked like any message', (tester) async {
    await open(tester);
    socket.receive('new_group_message', _incoming('s1', type: 'SUSU_EVENT'));
    await settle(tester);
    expect(socket.marks, ['m40', 's1']);
  });

  chatTest('a message for another group is not marked', (tester) async {
    await open(tester);
    socket.receive('new_group_message', _incoming('x1', groupId: 'g2'));
    await settle(tester);
    expect(socket.marks, ['m40']);
  });

  chatTest('reading older history marks nothing until the member returns', (
    tester,
  ) async {
    await open(tester);
    position(tester).jumpTo(400);
    await settle(tester);
    socket.receive('new_group_message', _incoming('n1'));
    await settle(tester);
    expect(socket.marks, ['m40']);

    // What arrived meanwhile lies below the place the member was reading.
    position(tester).jumpTo(position(tester).minScrollExtent);
    await settle(tester);
    expect(socket.marks, ['m40', 'n1']);
  });

  chatTest('nothing is marked in the background', (tester) async {
    await open(tester);
    lifecycle(tester, [AppLifecycleState.inactive]);
    socket.receive('new_group_message', _incoming('n1'));
    await settle(tester);
    expect(socket.marks, ['m40']);

    lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.paused]);
    socket.receive('new_group_message', _incoming('n2'));
    await settle(tester);
    expect(socket.marks, ['m40']);

    lifecycle(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await settle(tester);
    expect(socket.marks, ['m40', 'n2']);
  });

  chatTest('nothing is marked before the app is known to be in front', (
    tester,
  ) async {
    await open(tester, foreground: false);
    expect(socket.marks, isEmpty);
    lifecycle(tester, [AppLifecycleState.resumed]);
    await settle(tester);
    expect(socket.marks, ['m40']);
  });

  chatTest('nothing is marked while a page or a dialog covers the chat', (
    tester,
  ) async {
    await open(tester);
    final context = tester.element(find.byType(GroupChatScreen));
    final navigator = Navigator.of(context);

    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Up'))),
    );
    await settle(tester);
    socket.receive('new_group_message', _incoming('n1'));
    await settle(tester);
    expect(socket.marks, ['m40']);
    navigator.pop();
    await settle(tester);
    expect(socket.marks, ['m40', 'n1']);

    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Over')),
    );
    await settle(tester);
    socket.receive('new_group_message', _incoming('n2'));
    await settle(tester);
    expect(socket.marks, ['m40', 'n1']);
    navigator.pop();
    await settle(tester);
    expect(socket.marks, ['m40', 'n1', 'n2']);
  });

  chatTest('the group composer plays the sent clip once after the receipt', (
    tester,
  ) async {
    await open(tester);
    final heard = <ChatCue>[];
    ChatSounds.resetForTesting();
    addTearDown(ChatSounds.resetForTesting);
    ChatSounds.debugPlayer = (cue) async => heard.add(cue);
    await tester.enterText(find.byType(EditableText), 'On my way');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('chat_composer_send')));
    await settle(tester);
    final sent = socket.sent
        .singleWhere((e) => e.$1 == 'send_group_message')
        .$2;
    expect(heard, isEmpty);
    expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.waiting);
    for (var i = 0; i < 2; i++) {
      socket.receive('message_ack', {
        'localId': sent['localId'],
        'id': 'mine',
        'createdAt': DateTime(2026, 12, 7, 13).toIso8601String(),
      });
      await settle(tester);
      expect(heard, [ChatCue.sent]);
    }
  });

  chatTest('a fast group reaction plays once through the real message menu', (
    tester,
  ) async {
    await open(tester);
    final heard = <ChatCue>[];
    ChatSounds.resetForTesting();
    addTearDown(ChatSounds.resetForTesting);
    ChatSounds.debugPlayer = (cue) async => heard.add(cue);
    await tester.longPress(find.text('Message 40', findRichText: true).last);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('chat_menu_react_👍')));
    expect(heard, isEmpty);
    expect(socket.reactionAck, isNotNull);
    socket.reactionAck!({'ok': true});
    await settle(tester);
    expect(heard, [ChatCue.reaction]);
    socket.receive('reaction_updated', {
      'messageId': 'm40',
      'groupId': 'g1',
      'reactions': {
        '👍': [7],
      },
    });
    await settle(tester);
    expect(heard, [ChatCue.reaction]);
    expect(ChatSounds.lastOutcome(ChatCue.reaction), CueOutcome.requested);
  });

  chatTest('a message still being sent is marked only once it is stored', (
    tester,
  ) async {
    await open(tester);
    final chat = ProviderScope.containerOf(
      tester.element(find.byType(GroupChatScreen)),
    ).read(premiumChatProvider(_params).notifier);
    final heard = <ChatCue>[];
    ChatSounds.resetForTesting();
    addTearDown(ChatSounds.resetForTesting);
    ChatSounds.debugPlayer = (cue) async => heard.add(cue);
    await chat.sendTextMessage('On my way');
    await settle(tester);
    expect(socket.marks, ['m40']);

    expect(heard, isEmpty);
    final sent = socket.sent.lastWhere((e) => e.$1 == 'send_group_message').$2;
    socket.receive('message_ack', {
      'localId': sent['localId'],
      'id': 'mine',
      'createdAt': DateTime(2026, 12, 7, 13).toIso8601String(),
    });
    await settle(tester);
    expect(socket.marks, ['m40', 'mine']);
    expect(heard, [ChatCue.sent]);
    socket.receive('message_ack', {'localId': sent['localId'], 'id': 'mine'});
    await settle(tester);
    expect(heard, [ChatCue.sent]);
    expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.requested);
  });

  chatTest('offline nothing is sent, and a reconnect checks again', (
    tester,
  ) async {
    socket.connected = false;
    await open(tester);
    expect(socket.marks, isEmpty);

    socket.connected = true;
    socket.receive('connect');
    await settle(tester);
    expect(socket.marks, ['m40']);

    // In history when the connection returns: still nothing to claim.
    position(tester).jumpTo(400);
    await settle(tester);
    socket.receive('connect');
    await settle(tester);
    expect(socket.marks, ['m40']);
  });
}
