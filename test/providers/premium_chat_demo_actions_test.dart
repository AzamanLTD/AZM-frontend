// In demo mode there is no chat server to answer a reaction, an edit or a
// delete. The demo stand-in answers a moment later, and until it does nothing
// changes on screen (the same rule as the real server).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/socket_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppConfig.enableDemoMode();
    SocketService.instance.rawSocketForTesting = null;
  });

  Future<(ProviderContainer, PremiumChatNotifier, ProviderSubscription)>
  open() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(authProvider)
        .setUser(
          User(
            id: DemoSeedData.demoUserId,
            username: DemoSeedData.demoUsername,
            email: 'pyrax@demo.azaman.app',
            token: DemoSeedData.demoToken,
            role: 'USER',
            azmBalance: 0,
            availableBalance: 0,
          ),
        );
    const params = ChatContextParams(
      context: ChatContext.friend,
      contextId: '101',
    );
    final sub = container.listen(premiumChatProvider(params), (_, __) {});
    final notifier = container.read(premiumChatProvider(params).notifier);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return (container, notifier, sub);
  }

  test(
    'a reaction appears only after the demo server answers, and toggles',
    () async {
      final (_, notifier, sub) = await open();
      final id = 'm101-1';
      expect(
        sub.read().messages.firstWhere((m) => m.id == id).reactions,
        isEmpty,
      );
      notifier.reactToMessage(id, '❤️');
      // Not yet: nothing shows before the server confirms.
      expect(
        sub.read().messages.firstWhere((m) => m.id == id).reactions,
        isEmpty,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final mine = sub.read().messages.firstWhere((m) => m.id == id).reactions;
      expect(mine['❤️'], [int.parse(DemoSeedData.demoUserId.toString())]);

      notifier.reactToMessage(id, '❤️');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        sub.read().messages.firstWhere((m) => m.id == id).reactions,
        isEmpty,
      );
    },
  );

  test('edit and delete are answered the same way', () async {
    final (_, notifier, sub) = await open();
    notifier.editMessage('m101-2', 'Yes, 6pm works');
    expect(
      sub.read().messages.firstWhere((m) => m.id == 'm101-2').isEdited,
      isFalse,
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final edited = sub.read().messages.firstWhere((m) => m.id == 'm101-2');
    expect(edited.text, 'Yes, 6pm works');
    expect(edited.isEdited, isTrue);

    notifier.deleteMessage('m101-2');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(
      sub.read().messages.firstWhere((m) => m.id == 'm101-2').isDeleted,
      isTrue,
    );
  });

  test('closing the chat cancels a pending answer', () async {
    final (container, notifier, _) = await open();
    notifier.reactToMessage('m101-1', '🔥');
    container.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
}
