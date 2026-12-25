// =============================================================================
// SETTINGS — the chats a person muted or put away, counted only when both
// lists (people and groups) were read.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';

@immutable
class KeptChats {
  const KeptChats({this.chats, this.failed = false});

  /// Null until both lists were read.
  final List<InboxEntry>? chats;
  final bool failed;

  List<InboxEntry>? get muted => _where((c) => c.muted);
  List<InboxEntry>? get archived => _where((c) => c.archived);

  List<InboxEntry>? _where(bool Function(InboxEntry) test) =>
      chats == null ? null : [...chats!.where(test)];
}

final keptChatsProvider = Provider.autoDispose<KeptChats>((ref) {
  final people = ref.watch(friendProvider);
  final groups = ref.watch(groupListProvider);
  final known = groups.valueOrNull;
  if (!people.friendsRead || known == null) {
    return KeptChats(
      failed:
          (!people.friendsRead && people.friendsFailed) ||
          (known == null && groups.hasError && !groups.isLoading),
    );
  }
  return KeptChats(
    chats: [
      for (final friend in people.friends) InboxEntry.fromFriend(friend),
      for (final group in known) InboxEntry.fromGroup(group),
    ]..sort(InboxEntry.compare),
  );
});

/// Reads whichever list is not here yet.
Future<void> readKeptChats(WidgetRef ref) async {
  final people = ref.read(friendProvider);
  final groups = ref.read(groupListProvider);
  await Future.wait([
    if (!people.friendsRead) people.fetchFriends(),
    if (groups.hasError && !groups.isLoading)
      ref.read(groupListProvider.notifier).refresh(),
  ]);
}

/// Changes one chat. Throws when the server did not take it.
Future<void> setKeptChat(
  WidgetRef ref,
  InboxEntry chat, {
  bool? muted,
  bool? archived,
}) => chat.kind == InboxKind.group
    ? ref
          .read(groupListProvider.notifier)
          .setChatPreference(chat.id, muted: muted, archived: archived)
    : ref
          .read(friendProvider)
          .setChatPreference(chat.id, muted: muted, archived: archived);
