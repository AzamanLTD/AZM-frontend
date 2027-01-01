import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PremiumChatState thread(DateTime? expiry) => PremiumChatState(
    messages: [
      ChatMessage(
        id: 'remote',
        localId: 'device',
        senderId: 'friend',
        isMe: false,
        text: 'Meet here',
        kind: MessageKind.text,
        status: MessageStatus.read,
        timestamp: DateTime.utc(2024),
        expiresAt: expiry,
      ),
    ],
  );

  test('neither ID can open an expired row still waiting for cleanup', () {
    final state = thread(DateTime.now().subtract(const Duration(seconds: 1)));
    expect(state.loadedTarget('remote'), FoundMessage.gone);
    expect(state.loadedTarget('device'), FoundMessage.gone);
  });

  test('available messages open and unknown IDs can still page back', () {
    final state = thread(DateTime.now().add(const Duration(days: 1)));
    expect(state.loadedTarget('device'), FoundMessage.here);
    expect(thread(null).loadedTarget('remote'), FoundMessage.here);
    expect(state.loadedTarget('previous'), isNull);
    expect(state.loadedTarget(''), FoundMessage.gone);
  });
}
