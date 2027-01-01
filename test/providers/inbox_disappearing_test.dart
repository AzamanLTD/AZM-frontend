import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/chat_server_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secret = 'private @me';
  const url = 'https://example.org/private.png';
  const label = 'Disappearing message';
  test('a disabled timer leaves an ordinary preview intact', () {
    expect(
      InboxPreview.isDisappearing({
        'messageType': 'TEXT',
        'disappearAfterSeconds': 0,
      }),
      isFalse,
    );
  });
  final message = {
    ...row(1),
    'content': secret,
    'expiresAt': '2045-01-01T00:00:00Z',
    'mediaUrl': url,
  };

  test(
    'REST inbox does not retain a timed photo, caption, mention or flat preview',
    () {
      final saved = InboxPreview.friendRow({
        'friendshipId': 'f1',
        'latestMessage': {...message, 'messageType': 'IMAGE'},
        'lastMessage': secret,
      });
      final entry = InboxEntry.fromFriend(saved, currentUsername: 'me');
      expect(entry.preview, label);
      expect(entry.previewKind, isNull);
      expect(entry.mentioned, isFalse);
      expect(saved.toString(), isNot(contains(secret)));
      expect(saved.toString(), isNot(contains(url)));
      expect(saved['lastMessage'], label);
      expect(entry.lastAt, timeOf(1));
    },
  );

  test(
    'a live answer uses the same privacy rule without changing unread counts or payment signals',
    () {
      final socket = FakeChatSocket();
      SocketService.instance.rawSocketForTesting = socket;
      addTearDown(() => SocketService.instance.rawSocketForTesting = null);
      final scope = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => SignedInMember())],
      );
      addTearDown(scope.dispose);
      final provider = scope.read(friendProvider);
      provider.friends = [
        {'friendshipId': 'f1', 'unreadCount': 0},
      ];
      socket.receive('friend_message', message);
      final saved = provider.friends.single;
      expect(saved['lastMessage'], label);
      expect(saved.toString(), isNot(contains(secret)));
      expect(saved.toString(), isNot(contains(url)));
      expect(InboxEntry.fromFriend(saved).unread, 1);
      socket.receive('friend_message', {
        ...message,
        'messageType': 'TRANSFER_SENT',
      });
      final payment = InboxEntry.fromFriend(provider.friends.single);
      expect(payment.preview, 'Transfer');
      expect(payment.signal, InboxSignal.moneyIn);
      expect(payment.unread, 2);
      socket.receive('friend_message', row(3));
      expect(
        InboxEntry.fromFriend(provider.friends.single).preview,
        'Message 3',
      );
    },
  );

  test(
    'group summaries discard both timed originals and server placeholders with stale content',
    () {
      for (final raw in [
        message,
        {...row(2), 'content': secret, 'messageType': 'DISAPPEARING'},
        {...row(3), 'content': '[TRANSFER SENT]', 'disappearAfterSeconds': 60},
        {
          ...row(4),
          'content': secret,
          'messageType': 'STICKER',
          'expiresAt': 'invalid',
        },
      ]) {
        final latest = GroupLatest.parse(raw)!;
        expect(latest.content, label);
        expect(latest.type, 'DISAPPEARING');
        expect(latest.id, raw['id']);
      }
      expect(
        GroupLatest.parse({
          ...message,
          'messageType': 'SUSU_EVENT',
          'content': '[SUSU EVENT]',
        })!.content,
        '[SUSU EVENT]',
      );
      expect(GroupLatest.parse(row(6))!.content, 'Message 6');
    },
  );
}
