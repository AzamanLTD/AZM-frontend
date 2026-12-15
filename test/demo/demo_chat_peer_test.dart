// The demo chat server stand-in: delivered, then typing, then read and a reply,
// in that order, and nothing at all once the chat is closed.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_chat_peer.dart';
import 'package:azaman/models/chat_message.dart';

void main() {
  testWidgets('plays delivered, typing, then read and a reply', (tester) async {
    {
      final log = <String>[];
      final peer = DemoChatPeer(
        peerName: 'Lamar',
        peerId: '3',
        onStatus: (id, s) => log.add('$id:${s.name}'),
        onTyping: (t) => log.add(t ? 'typing' : 'idle'),
        onReply: (m) => log.add('reply:${m.senderUsername}:${m.isMe}'),
      );
      peer.play('local-1');
      expect(log, isEmpty);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(log, ['local-1:delivered']);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(log.last, 'typing');
      await tester.pump(const Duration(seconds: 3));
      expect(log.sublist(1), [
        'typing',
        'idle',
        'local-1:read',
        'reply:Lamar:false',
      ]);
      peer.dispose();
    }
  });

  testWidgets('closing the chat stops everything', (tester) async {
    {
      var calls = 0;
      final peer = DemoChatPeer(
        onStatus: (_, __) => calls++,
        onTyping: (_) => calls++,
        onReply: (_) => calls++,
      )..play('x');
      peer.dispose();
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 0);
    }
  });

  testWidgets('replies rotate and are never from me', (tester) async {
    {
      final replies = <ChatMessage>[];
      final peer = DemoChatPeer(
        onStatus: (_, __) {},
        onTyping: (_) {},
        onReply: replies.add,
      );
      peer
        ..play('a')
        ..play('b');
      await tester.pump(const Duration(seconds: 6));
      expect(replies.length, 2);
      expect(replies[0].text, isNot(replies[1].text));
      expect(replies.every((m) => !m.isMe), isTrue);
    }
  });
}
