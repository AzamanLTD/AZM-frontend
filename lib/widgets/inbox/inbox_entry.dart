/// Typed inbox row model (Overhaul 04 §3.5).
///
/// Friends arrive from `friendProvider` as raw `Map`s; [InboxEntry.fromFriend]
/// is the single conversion point. No widget reads `friend['...']`.
library;

import 'package:azaman/models/group_mention_bindings.dart';

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';

enum InboxKind { friend, group }

enum InboxSignal {
  none,
  moneyIn,
  moneyOut,
  request,
  susuActive,
  susuConfiguring,
}

class InboxEntry {
  final InboxKind kind;

  /// `friendshipId` for friends, `groupId` for groups.
  final String id;
  final String title;
  final String? avatarUrl;
  final String preview;
  final InboxPreview? previewKind;
  final DateTime? lastAt;
  final int unread;

  /// From the chat-actions gateway (07); false until G1 lands.
  final bool pinned;

  /// The member's own choices for this chat (server-held): muted chats
  /// send no notifications; archived chats move under "Archived".
  final bool muted;
  final bool archived;
  final InboxSignal signal;

  /// The latest message mentions the current user by `@username`.
  final bool mentioned;

  // Friend rows only.
  final int? friendId;
  final bool isOnline;
  final bool isVerifiedVendor;
  final TeamBadge? badge;

  /// The name and handle a friend chose, for finding them by either when the
  /// row shows a nickname.
  final String otherNames;

  // Group rows only.
  final GroupSummary? group;

  const InboxEntry({
    required this.kind,
    required this.id,
    required this.title,
    this.avatarUrl,
    this.preview = '',
    this.previewKind,
    this.lastAt,
    this.unread = 0,
    this.pinned = false,
    this.muted = false,
    this.archived = false,
    this.signal = InboxSignal.none,
    this.mentioned = false,
    this.friendId,
    this.isOnline = false,
    this.isVerifiedVendor = false,
    this.badge,
    this.group,
    this.otherNames = '',
  });

  bool get hasUnread => unread > 0;

  /// Keys mirror the existing `_buildFriendTile` / `_friendSortTime` reads on
  /// the live `/friends` payload. A missing key defaults — never invents.
  static InboxEntry fromFriend(
    Map<String, dynamic> friend, {
    String currentUsername = '',
  }) {
    final f = friend['friend'] is Map<String, dynamic>
        ? friend['friend'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final latest = friend['latestMessage'] is Map<String, dynamic>
        ? friend['latestMessage'] as Map<String, dynamic>
        : null;

    // Someone this member has blocked: the row stays and says so.
    final blocked = friend['blockedByMe'] == true;

    final title =
        PersonName.of(f, nickname: friend['nickname']) ??
        PersonName.publicLabel(friend['username']) ??
        PersonName.publicLabel(friend['friendUsername']) ??
        'Unknown';
    final rawPreview = blocked
        ? 'Blocked'
        : (latest?['content'] ?? friend['lastMessage'] ?? '').toString();
    final rawAt = latest?['createdAt'] ?? friend['lastMessageTime'];
    final lastAt = rawAt is DateTime
        ? rawAt
        : DateTime.tryParse(rawAt?.toString() ?? '');

    final unreadRaw = friend['unreadCount'];
    final unread = unreadRaw is int
        ? unreadRaw
        : int.tryParse('$unreadRaw') ?? 0;

    final friendIdRaw = f['id'] ?? friend['friendId'] ?? friend['userId'];
    final friendId = friendIdRaw is int
        ? friendIdRaw
        : int.tryParse('$friendIdRaw');

    // The backend sends messageType and isFromMe (REST and live updates);
    // `kind`/`isMe` are the older names, still read.
    final type = latest?['messageType']?.toString().toUpperCase();
    final previewKind = blocked
        ? null
        : InboxPreview.of(type ?? latest?['kind']?.toString(), rawPreview);
    final preview = previewKind?.text(rawPreview) ?? rawPreview;
    final kind =
        latest?['kind']?.toString().toUpperCase() ??
        switch (type) {
          'TRANSFER_SENT' || 'TRANSFER_COMPLETED' => 'TRANSFER',
          'TRANSFER_REQUEST' => 'REQUEST',
          _ => null,
        };
    final isMe = latest?['isMe'] == true || latest?['isFromMe'] == true;
    final signal = switch (kind) {
      _ when blocked => InboxSignal.none,
      'MONEY' ||
      'TRANSFER' => isMe ? InboxSignal.moneyOut : InboxSignal.moneyIn,
      'REQUEST' => InboxSignal.request,
      _ => InboxSignal.none,
    };

    return InboxEntry(
      kind: InboxKind.friend,
      id: friend['friendshipId']?.toString() ?? friend['id']?.toString() ?? '',
      title: title,
      avatarUrl: f['profilePictureUrl']?.toString(),
      preview: preview,
      previewKind: previewKind,
      lastAt: lastAt,
      unread: unread,
      signal: signal,
      mentioned:
          currentUsername.isNotEmpty && preview.contains('@$currentUsername'),
      friendId: friendId,
      muted: friend['muted'] == true,
      archived: friend['archived'] == true,
      isOnline: !blocked && f['isOnline'] == true,
      isVerifiedVendor: f['isVerifiedVendor'] == true,
      badge: TeamBadge.parse(f['teamBadge']),
      otherNames: [
        ?PersonName.publicLabel(f['displayName']),
        PersonName.handle(f['username']?.toString()),
      ].join(' ').trim(),
    );
  }

  /// Members who have not left: the list payload also carries removed ones.
  static int activeMemberCount(GroupSummary g) =>
      g.members.where((m) => m.removedAt == null).length;

  /// The newest message and who wrote it ("ama: on my way"). While nobody has
  /// written, or an older server does not say: the group's description, or
  /// else who is in it ("ama, esi, akos").
  static String groupPreview(GroupSummary g) {
    final latest = g.latest;
    if (latest != null) {
      final said = _latestText(latest);
      final by = latest.fromMe ? 'You' : latest.senderUsername ?? '';
      return by.isEmpty ? said : '$by: $said';
    }
    final d = g.description?.trim();
    if (d != null && d.isNotEmpty) return d;
    final names = [
      for (final m in g.members)
        if (m.removedAt == null && (m.name ?? '').isNotEmpty) m.name!,
    ];
    return names.join(', ');
  }

  static String _latestText(GroupLatest m) {
    final text = m.content.trim();
    return InboxPreview.of(m.type, text)?.text(text) ??
        (text.isEmpty ? 'Message' : text);
  }

  static InboxEntry fromGroup(
    GroupSummary g, {
    String currentUsername = '',
    int? currentUserId,
  }) => InboxEntry(
    kind: InboxKind.group,
    id: g.id,
    title: g.name,
    avatarUrl: g.avatarUrl,
    preview: groupPreview(g),
    previewKind: InboxPreview.of(g.latest?.type, g.latest?.content ?? ''),
    lastAt: g.latest?.createdAt ?? g.updatedAt,
    unread: g.unread ?? 0,
    mentioned:
        g.latest != null &&
        !g.latest!.fromMe &&
        (g.latest!.mentionedIds?.contains(currentUserId) ??
            (currentUsername.isNotEmpty &&
                groupMentionToken
                    .allMatches(g.latest!.content)
                    .any(
                      (m) =>
                          m[2]!.toLowerCase() == currentUsername.toLowerCase(),
                    ))),
    signal: g.isSusuActive
        ? InboxSignal.susuActive
        : (g.isSusuConfiguring
              ? InboxSignal.susuConfiguring
              : InboxSignal.none),
    muted: g.muted,
    archived: g.archived,
    group: g,
  );

  /// Pinned first, then most-recent activity; undated rows sink.
  static int compare(InboxEntry a, InboxEntry b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    final at = a.lastAt, bt = b.lastAt;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return bt.compareTo(at);
  }

  /// Relative time as the inbox has always shown it: now / 5m / 3h / 2d / d/m.
  static String relativeTime(DateTime? dt, {DateTime? now}) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final diff = (now ?? DateTime.now()).difference(local);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${local.day}/${local.month}';
  }
}
