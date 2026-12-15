import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/widgets/chat/chat_recap.dart';

void main() {
  test(
    'the Bella thread has enough in it to offer a Recap, with one of each kind',
    () {
      final raw = (DemoSeedData.friendMessages('101')['messages'] as List)
          .cast<Map<String, dynamic>>();
      final messages = [
        for (final m in raw) ChatMessage.fromJson(m, myUserId: '1'),
      ];
      final recap = ChatRecap.from(messages, hasMore: false);
      expect(recap.worthShowing, isTrue);
      expect(recap.photos, 1);
      expect(recap.voice, 1);
      expect(recap.files, 1);
      expect(recap.links, 1);
    },
  );
}
