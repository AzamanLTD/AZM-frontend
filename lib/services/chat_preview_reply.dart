import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_outbox.dart';

final _sending = <(ProviderContainer, String, String)>{};
final _personalThread = RegExp(r'^(friend|group):([a-zA-Z0-9_-]+)$');

/// True means the reply was queued on this phone. Only the normal chat
/// acknowledgement can say that it arrived. No composer or read marks here.
Future<bool> sendPreviewReply(
  ProviderContainer container, {
  required String ownerId,
  required String threadKey,
  required String text,
}) async {
  final match = _personalThread.firstMatch(threadKey);
  final key = (container, ownerId, threadKey);
  if (AppConfig.demoMode ||
      ownerId.isEmpty ||
      text.trim().isEmpty ||
      match == null ||
      !_sending.add(key)) {
    return false;
  }

  ProviderSubscription<PremiumChatState>? chat;
  ProviderSubscription<bool>? session;
  try {
    final ready = Completer<void>();
    void finish() {
      if (!ready.isCompleted) ready.complete();
    }

    var retired = false;
    session = container.listen(
      authProvider.select(
        (auth) =>
            auth.isAuthenticated &&
            !auth.sessionUnconfirmed &&
            auth.user?.id == ownerId,
      ),
      (_, valid) {
        if (!valid) {
          retired = true;
          finish();
        }
      },
    );
    if (!session.read()) return false;
    final outbox = container.read(chatOutboxProvider);
    final loading = outbox.open(ownerId);
    final generation = outbox.generation;
    await loading;
    if (retired || generation != outbox.generation) return false;

    // Reuse an open chat. A cold chat loads its usual newest page once, to
    // check membership and the disappearing timer without visiting the screen.
    final provider = premiumChatProvider(
      ChatContextParams(
        context: match[1] == 'friend' ? ChatContext.friend : ChatContext.group,
        contextId: match[2]!,
      ),
    );
    chat = container.listen(provider, (_, state) {
      if (!state.isLoading) finish();
    });
    final notifier = container.read(provider.notifier);
    if (chat.read().isLoading) {
      await ready.future.timeout(const Duration(seconds: 10));
    }
    if (retired ||
        generation != outbox.generation ||
        !identical(notifier, container.read(provider.notifier))) {
      return false;
    }
    return await notifier.queuePreviewReply(ownerId, text);
  } on TimeoutException {
    return false;
  } on StateError {
    // The signed-in provider container may have been disposed while loading.
    return false;
  } finally {
    chat?.close();
    session?.close();
    _sending.remove(key);
  }
}
