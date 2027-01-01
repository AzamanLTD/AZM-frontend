// The chat server as the app sees it: one friend chat and one group chat whose
// messages page the way the real routes page them, and a socket the test plays
// events on. Nothing touches a network.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

const me = 7;
const friend = 2;

class FakeChatSocket extends Fake implements io.Socket {
  @override
  bool connected = true;

  final sent = <(String, dynamic)>[];
  final _handlers = <String, List<Function>>{};

  @override
  void emit(String event, [dynamic data]) => sent.add((event, data));

  /// The answers the app waits for, by event.
  @override
  final acks = <String, Function>{};

  @override
  void emitWithAck(
    String event,
    dynamic data, {
    Function? ack,
    bool binary = false,
  }) {
    sent.add((event, data));
    if (ack != null) acks[event] = ack;
  }

  @override
  Function() on(String event, dynamic Function(dynamic) handler) {
    final handlers = _handlers.putIfAbsent(event, () => [])..add(handler);
    return () => handlers.remove(handler);
  }

  @override
  void off(String event, [Function? handler]) =>
      _handlers[event]?.remove(handler);

  void receive(String event, [dynamic data]) {
    for (final handler in [...?_handlers[event]]) {
      handler(data);
    }
  }
}

class SignedInMember extends AuthProvider {
  SignedInMember({this.username = 'me', this.displayName});

  final String username;
  final String? displayName;

  @override
  User? get user => User(
    id: '$me',
    username: username,
    displayName: displayName,
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

DateTime timeOf(int n) => DateTime.utc(2025, 12, 1).add(Duration(minutes: n));

Map<String, dynamic> row(int n, {int from = friend, bool isRead = false}) => {
  'id': 'm$n',
  'localId': 'l$n',
  'friendshipId': 'f1',
  'groupId': 'g1',
  'senderId': from,
  'senderUsername': from == me ? 'me' : 'ama',
  'messageType': 'TEXT',
  'content': 'Message $n',
  'status': 'sent',
  'isRead': isRead,
  'createdAt': timeOf(n).toIso8601String(),
};

class FakeChatServer {
  /// Oldest first.
  final messages = <Map<String, dynamic>>[];
  final requests = <String>[];
  bool offline = false;
  Future<void>? holdSearchResponse;
  Future<void>? holdHistoryResponse;
  Map<String, dynamic> directMode = {
    'encryptionRequired': false,
    'encryptionPending': false,
  };

  /// What the HTTP send route was given, in order.
  final posts = <Map<String, dynamic>>[];

  /// The message is stored and the answer never reaches the phone.
  bool loseAnswers = false;

  /// Runs once the next message is stored, before its answer leaves.
  void Function()? onStored;

  /// Today's HTTP send routes do not store the localId of a message.
  bool keepsLocalId = false;

  /// Refuses every send with this body, as a 403.
  Map<String, dynamic>? refusal;

  /// Stores a message of this member the way the server would.
  Map<String, dynamic> store(Map message, {bool withLocalId = true}) {
    final n = 1000 + messages.length;
    final stored = {
      ...row(n, from: me),
      'localId': withLocalId ? message['localId'] : null,
      'content': message['content'],
    };
    messages.add(stored);
    return stored;
  }

  /// Runs while an answer is on its way.
  void Function()? duringRead;

  int get readMarks => requests.where((r) => r.startsWith('PUT')).length;

  void add(int from, int to, {int sender = friend}) {
    for (var n = from; n <= to; n++) {
      messages.add(row(n, from: sender));
    }
  }

  Future<http.Response> _answer(http.Request request) async {
    requests.add('${request.method} ${request.url}');
    if (offline) throw http.ClientException('offline');
    http.Response json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
    final path = request.url.path;
    if (request.method == 'GET' && path.endsWith('/friends')) {
      return json({
        'success': true,
        'friends': [
          if (person != null)
            {'friendshipId': 'f1', 'blockedByMe': false, 'friend': person},
        ],
        'count': person == null ? 0 : 1,
        'hasMore': false,
        'nextCursor': null,
      });
    }
    if (path.endsWith('/read')) return json({'success': true, 'count': 1});
    if (path.endsWith('/unread-count')) return json({'unreadCount': 0});
    if (path.endsWith('/messages/search')) {
      final answer = _found(request);
      if (holdSearchResponse case final pending?) await pending;
      return json(answer);
    }
    if (!path.endsWith('/messages')) return json({'success': true});

    if (request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      posts.add(body);
      if (refusal != null) return http.Response(jsonEncode(refusal), 403);
      final stored = store(body, withLocalId: keepsLocalId);
      final after = onStored;
      onStored = null;
      after?.call();
      if (loseAnswers) throw http.ClientException('lost');
      return json({'success': true, 'message': stored});
    }

    final query = request.url.queryParameters;
    if (holdHistoryResponse case final pending?) await pending;
    final limit = int.parse(query['limit'] ?? '50');
    final newest = messages.reversed.toList();
    final group = path.contains('/group-chats/');
    final skip = group
        ? (query['cursor'] == null
              ? 0
              : newest.indexWhere((m) => m['id'] == query['cursor']) + 1)
        : (int.parse(query['page'] ?? '1') - 1) * limit;
    final page = newest.skip(skip).take(limit).toList();
    final during = duringRead;
    duringRead = null;
    during?.call();
    return json(
      group
          ? {
              'messages': page,
              'nextCursor': page.length == limit ? page.last['id'] : null,
            }
          : {
              ...directMode,
              'messages': page.reversed.toList(),
              if (person != null) 'friend': person,
              'hasMore': skip + limit < newest.length,
            },
    );
  }

  /// What was searched for, in order.
  final searches = <Map<String, dynamic>>[];

  /// As the search route answers: newest first, each row with its chat.
  Map<String, dynamic> _found(http.Request request) {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    searches.add(body);
    final words = '${body['query']}'.toLowerCase();
    final context = body['context'];
    return {
      'success': true,
      'data': [
        for (final m in messages.reversed)
          if ('${m['content']}'.toLowerCase().contains(words))
            {
              'id': m['id'],
              'context': context == 'group' ? 'group' : 'direct',
              'content': m['content'],
              'messageType': m['messageType'],
              'createdAt': m['createdAt'],
              'senderId': m['senderId'],
              'senderName': 'Ama',
              'conversationId': context == 'group' ? 'g1' : 'f1',
            },
      ],
    };
  }

  /// The other person in a one-to-one chat, when the server names them.
  Map<String, dynamic>? person;

  /// Call once per test file, before anything uses the app's API client.
  static void install(FakeChatServer Function() current) {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) => current()._answer(request)),
    );
  }
}

/// Secure storage that really keeps things. Give the same [kept] to a second
/// container to play a restart of the app.
void useSecureStorage(Map<String, String> kept) {
  TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
          final key = (call.arguments as Map)['key'] as String?;
          switch (call.method) {
            case 'read':
              return kept[key];
            case 'write':
              kept[key!] = (call.arguments as Map)['value'] as String;
            case 'delete':
              kept.remove(key);
          }
          return null;
        },
      );
}

/// The plugins and the socket a chat touches.
FakeChatSocket prepareChat() {
  SharedPreferences.setMockInitialValues({'azaman_theme': 1});
  TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
  final socket = FakeChatSocket();
  SocketService.instance.rawSocketForTesting = socket;
  return socket;
}
