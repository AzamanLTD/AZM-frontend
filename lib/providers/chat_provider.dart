// =============================================================================
// CHAT PROVIDER — Azaman Phase 11.0 (Consolidated)
//
// Canonical type exports for the chat system. The actual message state
// management lives in premium_chat_provider.dart (PremiumChatNotifier),
// which handles friend, group, trade, and ticket chat contexts.
//
// This file is kept for:
//   • Re-exporting ChatMessage, MessageKind, MessageStatus from models/
//   • Backward-compat type aliases (MessageType, DmMessageStatus)
//   • totalUnreadChatCountProvider (used by the bottom nav)
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_chats/business_unread.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Canonical message types — from models/chat_message.dart
// ─────────────────────────────────────────────────────────────────────────────
import 'package:azaman/models/chat_message.dart';
export 'package:azaman/models/chat_message.dart'
    show ChatMessage, MessageKind, MessageStatus;

// ─────────────────────────────────────────────────────────────────────────────
// Backward-compat aliases — the canonical ChatMessage lives in models/chat_message.dart.
// ─────────────────────────────────────────────────────────────────────────────
typedef MessageType = MessageKind;
typedef DmMessageStatus = MessageStatus;

// ─────────────────────────────────────────────────────────────────────────────
// Unread chat count — used by the bottom navigation bar badge.
// ─────────────────────────────────────────────────────────────────────────────
/// People, groups and chats with businesses. Follows each list as it changes.
/// A muted or put away chat does not call for attention here.
final totalUnreadChatCountProvider = FutureProvider<int>((ref) async {
  ref.watch(authProvider.select((a) => a.user?.id));
  final asked = ref.watch(
    friendProvider.select((p) => p.friendsRead || p.friendsFailed),
  );
  if (!asked) {
    // Chats may not have been opened yet since the app started.
    unawaited(
      Future<void>.microtask(() => ref.read(friendProvider).fetchFriends()),
    );
  }
  final people = ref.watch(
    friendProvider.select((p) => unreadAmong(p.friends)),
  );
  final groups = ref.watch(
    groupListProvider.select(
      (list) => (list.valueOrNull ?? const <GroupSummary>[]).fold<int>(
        0,
        (sum, g) => g.muted || g.archived ? sum : sum + (g.unread ?? 0),
      ),
    ),
  );
  final businesses = ref.watch(businessUnreadProvider).valueOrNull ?? 0;
  return people + groups + businesses;
});

@visibleForTesting
int unreadAmong(List<Map<String, dynamic>> friends) =>
    friends.fold(0, (sum, row) {
      if (row['muted'] == true || row['archived'] == true) return sum;
      return sum + (int.tryParse('${row['unreadCount']}') ?? 0);
    });
