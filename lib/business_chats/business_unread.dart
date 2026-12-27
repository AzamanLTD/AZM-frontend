// lib/business_chats/business_unread.dart
// =============================================================================
// ANSWERS FROM BUSINESSES THAT WAIT FOR THIS PERSON.
//
// The number on the Marketplace tab of Chats, and a part of the number on the
// Chats button. It is read again when a business writes, when the connection
// comes back, when the app comes to the front and when a chat was read.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

/// When to look again. Its own provider so a test can speak in its place.
final businessUnreadSignalsProvider = Provider<Stream<void>>((ref) {
  final live = ref.watch(socketServiceProvider);
  final signals = StreamController<void>.broadcast();
  final heard = [
    live.supportUpdates.listen(signals.add),
    live.connections.listen(signals.add),
  ];
  final screen = AppLifecycleListener(onResume: () => signals.add(null));
  ref.onDispose(() {
    for (final one in heard) {
      one.cancel();
    }
    screen.dispose();
    signals.close();
  });
  return signals.stream;
});

/// Null while nobody could say (no connection): then nothing is shown.
final businessUnreadProvider = FutureProvider<int?>((ref) async {
  final person = ref.watch(authProvider.select((a) => a.user?.id));
  if (AppConfig.demoMode || person == null) return null;
  final signals = ref
      .watch(businessUnreadSignalsProvider)
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(signals.cancel);
  try {
    final res = await ref
        .read(apiClientProvider)
        .get('/direct-messages/my-unread');
    final data = jsonDecode(res.body);
    return data['success'] == true ? data['unreadCount'] as int? : null;
  } catch (_) {
    return null;
  }
});

/// The business whose chat is on screen, so a banner does not say what the
/// person is reading already.
abstract final class OpenBusinessChat {
  static String? id;

  /// Whether a notice that came in is about the chat on screen.
  static bool isAbout(Object? payload) =>
      id != null &&
      payload is Map &&
      payload['type'] == 'STORE_MESSAGE' &&
      payload['businessId'] == id;
}
