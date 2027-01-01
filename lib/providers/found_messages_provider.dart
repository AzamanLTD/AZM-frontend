/// Messages the server found for the words somebody typed.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/widgets/team_badge.dart';

/// One found message, with what a row of results needs.
class FoundText {
  const FoundText({
    required this.id,
    required this.conversationId,
    required this.inGroup,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.at,
    this.expiresAt,
    this.senderAvatar,
    this.badge,
  });

  final String id;
  final String conversationId;
  final bool inGroup;
  final int? senderId;
  final String senderName;
  final String? senderAvatar;
  final TeamBadge? badge;
  final String text;
  final DateTime? at;
  final DateTime? expiresAt;

  bool visibleAt(DateTime now) => expiresAt?.isAfter(now) ?? true;

  /// What people wrote. Money cards, tickets and lines the server writes are
  /// left out: they have their own pages and obey the money lock.
  static const _written = {
    'TEXT',
    'LINK',
    'IMAGE',
    'VIDEO',
    'AUDIO',
    'DOCUMENT',
  };

  /// Null for a row this list does not show.
  static FoundText? of(Map<String, dynamic> row, {DateTime? now}) {
    if (row['deletedAt'] != null || row['isDeleted'] == true) return null;
    final deadline = row['expiresAt'];
    final expiry = deadline == null
        ? null
        : DateTime.tryParse(deadline.toString());
    // A malformed deadline must never turn a disappearing message permanent.
    if (deadline != null &&
        (expiry == null || !expiry.isAfter(now ?? DateTime.now()))) {
      return null;
    }
    final id = row['id']?.toString() ?? '';
    final chat = row['conversationId']?.toString() ?? '';
    final text = row['content']?.toString().trim() ?? '';
    final type = row['messageType']?.toString().toUpperCase() ?? 'TEXT';
    final context = row['context'];
    if (id.isEmpty || chat.isEmpty || text.isEmpty) return null;
    if (!_written.contains(type)) return null;
    if (context != 'direct' && context != 'group') return null;
    return FoundText(
      id: id,
      conversationId: chat,
      expiresAt: expiry,
      inGroup: context == 'group',
      senderId: int.tryParse('${row['senderId']}'),
      senderName: row['senderName']?.toString() ?? '',
      senderAvatar: row['senderAvatar']?.toString(),
      badge: TeamBadge.parse(row['senderTeamBadge']),
      text: text,
      at: DateTime.tryParse(row['createdAt']?.toString() ?? '')?.toLocal(),
    );
  }

  /// [text] from a little before the first of [words], so the found part is
  /// seen on one line of a long message.
  String around(String words) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ');
    final at = line.toLowerCase().indexOf(words.trim().toLowerCase());
    if (at <= 24) return line;
    final from = line.indexOf(' ', at - 18);
    return '…${line.substring(from < 0 || from >= at ? at : from + 1)}';
  }
}

/// Where to look: every chat, or one.
typedef FoundWhere = ({String words, String? group, String? friendship});

final foundMessageClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Waits until the typing stops, then asks once. Words typed since then have
/// their own answer, so an old answer never shows under new words.
final foundMessagesProvider = FutureProvider.autoDispose
    .family<List<FoundText>, FoundWhere>((ref, where) async {
      final now = ref.read(foundMessageClockProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      // A refresh cancels the old deadline, so do not keep displaying its
      // results during the next request or after a failed retry.
      if (ref.state.hasValue) {
        ref.state = const AsyncData<List<FoundText>>([]);
        ref.state = const AsyncLoading();
      }
      bool Function()? stillWanted;
      if (where.friendship case final id?) {
        final thread = premiumChatProvider(
          ChatContextParams(context: ChatContext.friend, contextId: id),
        );
        if (where.group != null || !ref.exists(thread)) return const [];
        final allowed = ref.read(thread.notifier).guardFriendSearch();
        if (!allowed()) return const [];
        stillWanted = () => !disposed && allowed();
      }
      final typed = Completer<void>();
      final still = Timer(const Duration(milliseconds: 280), typed.complete);
      ref.onDispose(still.cancel);
      await typed.future;
      if (stillWanted != null && !stillWanted()) return const [];
      final rows = await MessageActionService.searchMessages(
        query: where.words,
        stillWanted: stillWanted,
        context: where.group != null
            ? 'group'
            : where.friendship != null
            ? 'direct'
            : 'all',
        conversationId: where.group ?? where.friendship,
      );
      if (disposed || (stillWanted != null && !stillWanted())) return const [];
      final received = now();
      var visible = [for (final row in rows) ?FoundText.of(row, now: received)];
      if (!visible.any((hit) => hit.expiresAt != null)) return visible;

      // One local timer for the nearest deadline. A suspended phone may skip
      // timers, so catch up on resume without repeating the search request.
      Timer? deadline;
      void prune() {
        if (disposed) return;
        deadline?.cancel();
        final at = now();
        final remaining = visible.where((hit) => hit.visibleAt(at)).toList();
        DateTime? next;
        for (final hit in remaining) {
          final expiry = hit.expiresAt;
          if (expiry != null && (next == null || expiry.isBefore(next))) {
            next = expiry;
          }
        }
        if (next != null) {
          // Long deadlines can overflow a browser's timer range.
          final delay = next.difference(at);
          const day = Duration(days: 1);
          deadline = Timer(delay > day ? day : delay, prune);
        }
        if (remaining.length != visible.length) {
          visible = remaining;
          ref.state = AsyncData(visible);
        }
      }

      final lifecycle = AppLifecycleListener(onResume: prune);
      ref.onDispose(() {
        deadline?.cancel();
        lifecycle.dispose();
      });
      prune();
      return visible;
    });
