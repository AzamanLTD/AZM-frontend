/// Sends unsent chat messages whether or not their chat is open.
///
/// While a friend or group chat has messages waiting, this keeps the chat's
/// own [premiumChatProvider] alive. That is the one place that sends, so a
/// message can never go out from two places at once.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/connectivity_service.dart';

/// Watched by the signed-in shell to keep it running. It exposes nothing.
final chatOutboxSenderProvider = Provider<void>((ref) {
  final me = ref.watch(authProvider.select((auth) => auth.user?.id)) ?? '';
  if (me.isEmpty || AppConfig.demoMode) return;

  final outbox = ref.read(chatOutboxProvider);
  final chats = <ChatContextParams, ProviderSubscription<PremiumChatState>>{};
  var closed = false;
  var queued = false;

  void follow() {
    queued = false;
    if (closed) return;
    final waiting = {
      for (final unsent in outbox.items)
        if (!unsent.failed) ?_chatOf(unsent.chat),
    };
    for (final chat in waiting) {
      chats[chat] ??= ref.container.listen(
        premiumChatProvider(chat),
        (_, __) {},
      );
    }
    chats.removeWhere((chat, subscription) {
      if (waiting.contains(chat)) return false;
      subscription.close();
      return true;
    });
  }

  // After the change that caused it: that change may come from a chat.
  void queueFollow() {
    if (queued || closed) return;
    queued = true;
    scheduleMicrotask(follow);
  }

  outbox.addListener(queueFollow);
  unawaited(outbox.open(me).then((_) => queueFollow()));

  final lifecycle = AppLifecycleListener(
    onResume: () => unawaited(outbox.recoverStorage(me)),
  );

  ref.listen(connectivityProvider, (_, next) {
    if (next.valueOrNull != true) return;
    unawaited(outbox.recoverStorage(me));
    for (final chat in chats.keys) {
      unawaited(
        ref.container.read(premiumChatProvider(chat).notifier).resumeSending(),
      );
    }
  });

  ref.onDispose(() {
    closed = true;
    lifecycle.dispose();
    outbox.removeListener(queueFollow);
    for (final subscription in chats.values) {
      subscription.close();
    }
  });
});

ChatContextParams? _chatOf(String key) {
  final at = key.indexOf(':');
  if (at < 0) return null;
  final id = key.substring(at + 1);
  return switch (key.substring(0, at)) {
    'friend' => ChatContextParams(context: ChatContext.friend, contextId: id),
    'group' => ChatContextParams(context: ChatContext.group, contextId: id),
    _ => null,
  };
}
