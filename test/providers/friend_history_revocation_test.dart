import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/chat_server_fake.dart' show SignedInMember, me, friend;

class _Api extends Fake implements ApiClient {
  final list = Completer<http.Response>();
  final removal = Completer<http.Response>();

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(endpoint, '/friends/f1');
    return removal.future;
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) => list.future;
}

class _History extends Fake implements DirectHistory {
  final removed = <(String, String)>[];
  final snapshots = <Map<String, String>>[];
  @override
  Future<void> reconcileFriends(
    String user,
    Map<String, String> members,
  ) async {
    expect(user, '$me');
    snapshots.add(members);
  }

  @override
  Future<List<Map<String, dynamic>>> savedConversations(String user) async =>
      [];
  @override
  Future<void> refreshLabels(
    String user,
    List<Map<String, dynamic>> friends,
  ) async {}

  @override
  Future<void> forget(String user, String thread) async {
    removed.add((user, thread));
  }
}

class _Member extends SignedInMember {
  @override
  bool get isAuthenticated => true;

  @override
  bool get sessionUnconfirmed => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const chat = ChatContextParams(context: ChatContext.friend, contextId: 'f1');
  const draft = (room: 'f1', friend: friend);
  late _Api api;
  late _History history;
  late FriendProvider friends;
  late RecentChats recent;
  late ChatDrafts drafts;
  final kept = KeptChat(
    messages: [
      ChatMessage(
        id: 'a',
        localId: 'a',
        senderId: '$me',
        isMe: true,
        text: 'Message sent by me',
        kind: MessageKind.text,
        timestamp: DateTime.utc(2026),
        status: MessageStatus.sent,
      ),
    ],
    hasMore: false,
  );
  final row = {'friendshipId': 'f1', 'blockedByMe': false, 'friendId': friend};

  setUp(() {
    api = _Api();
    history = _History();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => _Member()),
        directHistoryProvider.overrideWithValue(history),
        friendProvider.overrideWith(
          (ref) => FriendProvider(ref, service: FriendService.forTesting(api)),
        ),
      ],
    );
    addTearDown(container.dispose);
    friends = container.read(friendProvider)..friends = [row];
    recent = container.read(recentChatsProvider)..keep(chat, kept);
    drafts = container.read(chatDraftsProvider)
      ..save(draft, const TextEditingValue(text: 'Unsent'));
  });

  test(
    'confirmed removal clears the thread and rejects older inbox reads',
    () async {
      final loading = friends.fetchFriends();
      final removing = friends.removeFriend('f1');
      expect(history.removed, isEmpty);
      expect(recent.of(chat), kept);
      expect(drafts.read(draft), isNotNull);
      api.removal.complete(http.Response('{"success":true}', 200));
      expect(await removing, isTrue);
      api.list.complete(
        http.Response(
          jsonEncode({
            'friends': [row],
          }),
          200,
        ),
      );
      await loading;
      expect(friends.friends, isEmpty);
      expect(history.removed, [('$me', 'f1')]);
      expect(drafts.read(draft), isNull);
      // The page can dispose after the contact was removed from its profile.
      recent.keep(chat, kept);
      expect(recent.of(chat), isNull);
    },
  );

  test('a refused removal leaves offline texts and drafts intact', () async {
    api.removal.complete(http.Response('{"success":false}', 200));
    expect(await friends.removeFriend('f1'), isFalse);
    expect(history.removed, isEmpty);
    expect(recent.of(chat), kept);
    expect(drafts.read(draft), isNotNull);
    expect(friends.friends, [row]);
  });

  test('explicit remote block clears copies, absence alone does not', () async {
    api.list.complete(
      http.Response(
        jsonEncode({
          'friends': [
            {'friendshipId': 'f2', 'blockedByMe': true},
            {'friendshipId': 'f3', 'blockedByMe': false},
          ],
        }),
        200,
      ),
    );
    await friends.fetchFriends();
    expect(history.removed, [('$me', 'f2')]);
    expect(history.snapshots, isEmpty);
    expect(recent.of(chat), kept);
    expect(drafts.read(draft), isNotNull);
  });

  test('an authoritative empty list retires offline and warm copies', () async {
    api.list.complete(
      http.Response(
        '{"success":true,"friends":[],"count":0,"hasMore":false,"nextCursor":null}',
        200,
      ),
    );
    await friends.fetchFriends();
    expect(history.snapshots, [isEmpty]);
    expect(recent.of(chat), isNull);
    expect(drafts.read(draft), isNull);
    recent.keep(chat, kept);
    expect(recent.of(chat), isNull);
  });

  test('only active thread and peer pairs survive a full snapshot', () async {
    api.list.complete(
      http.Response(
        jsonEncode({
          'success': true,
          'friends': [
            {
              ...row,
              'friend': {'id': friend},
            },
            {
              'friendshipId': 'f2',
              'friend': {'id': 8},
              'blockedByMe': true,
            },
          ],
          'count': 2,
          'hasMore': false,
          'nextCursor': null,
        }),
        200,
      ),
    );
    await friends.fetchFriends();
    expect(history.snapshots, [
      {'f1': '$friend'},
    ]);
    expect(recent.of(chat), kept);
    expect(drafts.read(draft), isNotNull);
  });

  for (final entry in {
    'count mismatch': '{"friends":[],"count":1,"hasMore":false}',
    'missing rows': '{"count":0,"hasMore":false}',
    'missing peer':
        '{"friends":[{"friendshipId":"f2"}],"count":1,"hasMore":false}',
    'partial': '{"friends":[],"count":0,"hasMore":true}',
    'contradictory cursor':
        '{"friends":[],"count":0,"hasMore":false,"nextCursor":"x"}',
  }.entries) {
    test('${entry.key} cannot authorize pruning', () async {
      api.list.complete(
        http.Response(
          jsonEncode({'success': true, ...jsonDecode(entry.value) as Map}),
          200,
        ),
      );
      await friends.fetchFriends();
      expect(history.snapshots, isEmpty);
      expect(recent.of(chat), kept);
      expect(drafts.read(draft), isNotNull);
    });
  }
}
