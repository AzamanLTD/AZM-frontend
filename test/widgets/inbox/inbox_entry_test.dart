import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';

GroupSummary _group({String? susuStatus, String? description}) => GroupSummary(
  id: 'g1',
  name: 'Market Mamas',
  description: description,
  status: 'ACTIVE',
  susuGroupId: susuStatus == null ? null : 's1',
  susuStatus: susuStatus,
  members: [
    GroupMember(
      id: 'm1',
      userId: 1,
      username: 'ama',
      role: 'ADMIN',
      joinedAt: DateTime(2026),
    ),
    GroupMember(
      id: 'm2',
      userId: 2,
      username: 'kofi',
      role: 'MEMBER',
      joinedAt: DateTime(2026),
    ),
  ],
  updatedAt: DateTime(2026, 10, 1),
);

void main() {
  group('fromFriend', () {
    test('private fallbacks cannot leak through legacy rows or search', () {
      final row = {
        'friend': {
          'displayName': 'private@example.org',
          'username': 'member_3f9a01b2c4d5',
        },
        'username': 'member_3f9a01b2c4d5',
        'friendUsername': 'private@example.org',
      };
      final hidden = InboxEntry.fromFriend(row);
      expect(hidden.title, 'Unknown');
      expect(hidden.otherNames, isEmpty);
      expect(
        InboxEntry.fromFriend({...row, 'friendUsername': 'ama_27'}).title,
        'ama_27',
      );
      expect(InboxEntry.fromFriend({...row, 'nickname': 'Mum'}).title, 'Mum');
    });

    test('reads the live /friends keys', () {
      final e = InboxEntry.fromFriend({
        'friendshipId': 'f-9',
        'unreadCount': '3',
        'friend': {
          'id': 42,
          'username': 'kofi',
          'profilePictureUrl': 'https://x/p.png',
          'isOnline': true,
          'isVerifiedVendor': true,
        },
        'latestMessage': {
          'content': 'hey @ama',
          'createdAt': '2026-10-03T10:00:00Z',
          'kind': 'MONEY',
          'isMe': false,
        },
      }, currentUsername: 'ama');
      expect(e.kind, InboxKind.friend);
      expect(e.id, 'f-9');
      expect(e.title, 'kofi');
      expect(e.friendId, 42);
      expect(e.unread, 3);
      expect(e.avatarUrl, 'https://x/p.png');
      expect(e.isOnline, isTrue);
      expect(e.isVerifiedVendor, isTrue);
      expect(e.preview, 'hey @ama');
      expect(e.mentioned, isTrue);
      expect(e.signal, InboxSignal.moneyIn);
      expect(e.lastAt, DateTime.utc(2026, 10, 3, 10));
    });

    test('money sent by me is moneyOut; REQUEST maps to request', () {
      expect(
        InboxEntry.fromFriend({
          'latestMessage': {'kind': 'TRANSFER', 'isMe': true},
        }).signal,
        InboxSignal.moneyOut,
      );
      expect(
        InboxEntry.fromFriend({
          'latestMessage': {'kind': 'REQUEST'},
        }).signal,
        InboxSignal.request,
      );
    });

    test('missing keys default — never invent', () {
      final e = InboxEntry.fromFriend({
        'id': 'legacy',
        'lastMessage': 'yo',
        'lastMessageTime': 'not-a-date',
      });
      expect(e.id, 'legacy');
      expect(e.title, 'Unknown');
      expect(e.preview, 'yo');
      expect(e.unread, 0);
      expect(e.friendId, isNull);
      expect(e.lastAt, isNull);
      expect(e.signal, InboxSignal.none);
      expect(e.mentioned, isFalse);
      expect(e.pinned, isFalse);
      expect(e.muted, isFalse);
    });
  });

  group('fromGroup', () {
    test(
      'Susu status drives the signal; preview falls back to who is in it',
      () {
        expect(
          InboxEntry.fromGroup(_group(susuStatus: 'ACTIVE')).signal,
          InboxSignal.susuActive,
        );
        expect(
          InboxEntry.fromGroup(_group(susuStatus: 'CONFIGURING')).signal,
          InboxSignal.susuConfiguring,
        );
        final plain = InboxEntry.fromGroup(_group());
        expect(plain.signal, InboxSignal.none);
        // The member count moved beside the group name; the preview now
        // says who is in the group instead of repeating the count.
        expect(plain.preview, 'ama, kofi');
        expect(InboxEntry.activeMemberCount(_group()), 2);
        expect(
          InboxEntry.fromGroup(_group(description: 'Weekly savings')).preview,
          'Weekly savings',
        );
        expect(plain.kind, InboxKind.group);
        expect(plain.group, isNotNull);
      },
    );
  });

  group('a group\'s newest message', () {
    InboxEntry row(Object? latest, {Object? unread = 3}) =>
        InboxEntry.fromGroup(
          GroupSummary.fromJson({
            'id': 'g1',
            'name': 'Market Mamas',
            'description': 'Weekly savings',
            'updatedAt': '2026-10-01T00:00:00Z',
            'latestMessage': latest,
            'unreadCount': unread,
          }),
          currentUsername: 'esi',
        );
    Map<String, dynamic> said(Map<String, dynamic> over) => {
      'id': 'm1',
      'messageType': 'TEXT',
      'content': 'hello',
      'createdAt': '2026-10-05T10:00:00Z',
      'senderId': 2,
      'senderUsername': 'ama',
      'isFromMe': false,
      ...over,
    };

    test('is shown with who wrote it, its time and the unread count', () {
      final e = row(said({'content': 'hello @esi'}));
      expect(e.preview, 'ama: hello @esi');
      expect(e.lastAt, DateTime.utc(2026, 10, 5, 10));
      expect(e.unread, 3);
      expect(e.mentioned, isTrue);
    });

    test(
      'mine says You; media is named; a nameless sender is not invented',
      () {
        expect(row(said({'isFromMe': true})).preview, 'You: hello');
        expect(
          row(said({'messageType': 'IMAGE', 'content': ''})).preview,
          'ama: Photo',
        );
        expect(row(said({'senderUsername': null})).preview, 'hello');
      },
    );

    test('nobody wrote yet, or an older server: the description stays', () {
      final e = row(null, unread: null);
      expect(e.preview, 'Weekly savings');
      expect(e.unread, 0);
      expect(e.lastAt, DateTime.utc(2026, 10));
    });
  });

  test('compare: pinned first, then recency, undated last', () {
    final a = InboxEntry(
      kind: InboxKind.friend,
      id: 'a',
      title: 'a',
      lastAt: DateTime(2026, 1, 1),
    );
    final b = InboxEntry(
      kind: InboxKind.friend,
      id: 'b',
      title: 'b',
      lastAt: DateTime(2026, 1, 5),
    );
    const c = InboxEntry(kind: InboxKind.friend, id: 'c', title: 'c');
    final d = InboxEntry(
      kind: InboxKind.group,
      id: 'd',
      title: 'd',
      lastAt: DateTime(2025),
      pinned: true,
    );
    final sorted = [a, b, c, d]..sort(InboxEntry.compare);
    expect(sorted.map((e) => e.id), ['d', 'b', 'a', 'c']);
  });

  test('relativeTime keeps the inbox format', () {
    final now = DateTime(2026, 10, 10, 12);
    expect(InboxEntry.relativeTime(null), '');
    expect(
      InboxEntry.relativeTime(
        now.subtract(const Duration(seconds: 20)),
        now: now,
      ),
      'now',
    );
    expect(
      InboxEntry.relativeTime(
        now.subtract(const Duration(minutes: 5)),
        now: now,
      ),
      '5m',
    );
    expect(
      InboxEntry.relativeTime(now.subtract(const Duration(hours: 3)), now: now),
      '3h',
    );
    expect(
      InboxEntry.relativeTime(now.subtract(const Duration(days: 2)), now: now),
      '2d',
    );
    expect(InboxEntry.relativeTime(DateTime(2026, 9, 1), now: now), '1/9');
  });
}
