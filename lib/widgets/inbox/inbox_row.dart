/// One chat list row (Overhaul 04 §3.6, chat clean-up pass).
///
/// Layout: a 56dp squircle avatar (two overlapping squircles for a group),
/// the name in medium weight with a small member count for groups, one line
/// of preview, and on the right the time with the unread badge under it.
/// No dividers, no card behind the row: the rows sit straight on the list's
/// lower tone ([InboxTone]) with even spacing.
///
/// Unread hierarchy = weight + colour. Transaction context = one 14dp glyph.
/// A thin ring around the avatar appears only when it means something: the
/// friend is online.
library;

import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/experience/motion/az_identity_morph.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/inbox/group_identity_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'package:azaman/widgets/team_badge.dart';

class InboxRow extends ConsumerWidget {
  final InboxEntry entry;
  final VoidCallback onTap;

  /// Row actions (07 §5). Null = no long-press affordance yet.
  final VoidCallback? onLongPress;

  /// Injected clock for deterministic relative times in tests.
  final DateTime? now;

  const InboxRow({
    super.key,
    required this.entry,
    required this.onTap,
    this.onLongPress,
    this.now,
  });

  /// The avatar box (friend squircle and the group pair alike).
  static const double avatarSize = 56;

  /// The squircle corner radius on a 56dp avatar.
  static const double avatarRadius = 16;

  /// The online ring: a 1.5dp hairline with a 2dp gap to the squircle,
  /// the same weight as the story ring.
  static const double onlineRingStroke = 1.5;
  static const double onlineRingGap = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = InboxTone.of(ref.watch(themeProvider));
    final colors = tone.lower;
    final strong = entry.hasUnread;
    final time = InboxEntry.relativeTime(entry.lastAt, now: now);
    final travel = AzMotion.of(context).travel;
    final group = entry.group;

    final Widget avatar = switch (entry.kind) {
      InboxKind.group => AzIdentityMorph(
        tag: AzIdentityTag.group(entry.id),
        travel: travel,
        child: GroupIdentityAvatar(group: group!, tone: tone, size: avatarSize),
      ),
      InboxKind.friend => _FriendAvatar(entry: entry, tone: tone),
    };

    final titleStyle = TextStyle(
      color: colors.textPrimary,
      fontSize: 16,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: -0.2,
      height: 1.25,
    );
    final previewStyle = TextStyle(
      color: strong ? tone.unreadInk : tone.secondaryInk,
      fontSize: 14,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
      height: 1.3,
    );

    return Semantics(
      label:
          '${entry.title}${entry.badge == null ? '' : ', ${entry.badge!.spoken}'}. ${strong ? '${entry.unread} unread. ' : ''}${entry.preview}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('inbox_row_${entry.kind.name}_${entry.id}'),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AzSpace.lg + 4,
              vertical: 10,
            ),
            child: Row(
              children: [
                avatar,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                if (entry.pinned)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: AzSpace.xs,
                                    ),
                                    child: Icon(
                                      HugeIconsStroke.pin,
                                      size: 12,
                                      color: tone.secondaryInk,
                                    ),
                                  ),
                                Flexible(
                                  child: Text.rich(
                                    chatGlyphs(entry.title),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: titleStyle,
                                  ),
                                ),
                                if (group != null &&
                                    !GroupIdentityAvatar.usesCluster(group))
                                  Padding(
                                    key: const ValueKey(
                                      'inbox_row_member_count',
                                    ),
                                    padding: const EdgeInsets.only(left: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          HugeIconsStroke.userMultiple,
                                          size: 13,
                                          color: tone.secondaryInk,
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          '${InboxEntry.activeMemberCount(group)}',
                                          style: TextStyle(
                                            color: tone.secondaryInk,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (entry.isVerifiedVendor)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: AzSpace.xs,
                                    ),
                                    child: Icon(
                                      HugeIconsSolid.checkmarkBadge01,
                                      size: 14,
                                      color: tone.unreadInk,
                                    ),
                                  ),
                                if (entry.badge case final badge?)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: TeamBadgePill(
                                      badge,
                                      ink: colors.textPrimary,
                                      paper: tone.lowerFill,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (time.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              time,
                              style: TextStyle(
                                color: strong
                                    ? tone.unreadInk
                                    : tone.secondaryInk,
                                fontSize: 11,
                                fontWeight: strong
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (entry.signal != InboxSignal.none)
                            _SignalGlyph(signal: entry.signal, tone: tone)
                          else if (entry.previewKind case final kind?
                              when kind != InboxPreview.sticker)
                            Padding(
                              padding: const EdgeInsets.only(right: AzSpace.xs),
                              child: Icon(
                                kind.icon,
                                size: 16,
                                color: previewStyle.color,
                                key: ValueKey('inbox_preview_${kind.name}'),
                              ),
                            ),
                          if (entry.mentioned)
                            Padding(
                              padding: const EdgeInsets.only(right: AzSpace.xs),
                              child: Text(
                                '@',
                                key: const ValueKey('inbox_row_mention'),
                                style: previewStyle.copyWith(
                                  color: tone.unreadInk,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Text.rich(
                              chatGlyphs(
                                entry.preview.isEmpty
                                    ? 'Start chatting...'
                                    : entry.preview,
                              ),
                              key: entry.previewKind == InboxPreview.sticker
                                  ? const ValueKey('inbox_preview_sticker')
                                  : null,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: previewStyle,
                            ),
                          ),
                          if (entry.muted)
                            Padding(
                              padding: const EdgeInsets.only(left: AzSpace.xs),
                              child: Icon(
                                HugeIconsStroke.notificationOff01,
                                size: 14,
                                color: tone.secondaryInk,
                              ),
                            ),
                          if (strong)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: ChatUnreadBadge(
                                count: entry.unread,
                                fontSize: 11,
                                color: tone.badgeFill,
                                textColor: tone.badgeInk,
                                glow: false,
                                entrance: false,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A friend's squircle, with a thin ring when they are online.
class _FriendAvatar extends StatelessWidget {
  final InboxEntry entry;
  final InboxTone tone;

  const _FriendAvatar({required this.entry, required this.tone});

  /// How far the ring's outer edge sits outside the squircle: the gap,
  /// then the hairline (the border paints inward from this edge).
  static const double _ringReach =
      InboxRow.onlineRingGap + InboxRow.onlineRingStroke;

  @override
  Widget build(BuildContext context) {
    const size = InboxRow.avatarSize;
    final face = ChatAvatar(
      imageUrl: entry.avatarUrl,
      name: entry.title,
      size: size,
      cornerRadius: InboxRow.avatarRadius,
      fallbackFill: tone.muted,
      fallbackInk: tone.mutedInk,
      // FriendChatScreen already uses this tag for its header avatar.
      heroTag: entry.friendId != null ? 'avatar-${entry.friendId}' : null,
    );
    if (!entry.isOnline) return face;
    // The ring sits just outside the squircle, so every row's avatar keeps
    // the same size and the names stay aligned.
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -_ringReach,
            top: -_ringReach,
            right: -_ringReach,
            bottom: -_ringReach,
            child: IgnorePointer(
              child: DecoratedBox(
                key: const ValueKey('inbox_row_online_ring'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    InboxRow.avatarRadius + _ringReach,
                  ),
                  border: Border.all(
                    color: tone.onlineRing,
                    width: InboxRow.onlineRingStroke,
                  ),
                ),
              ),
            ),
          ),
          face,
        ],
      ),
    );
  }
}

class _SignalGlyph extends StatelessWidget {
  final InboxSignal signal;
  final InboxTone tone;

  const _SignalGlyph({required this.signal, required this.tone});

  @override
  Widget build(BuildContext context) {
    final dark = tone.lower.isDark;
    final (IconData? icon, Color? color) = switch (signal) {
      // Money in keeps its green only where it reads; on the light
      // lower tone it takes the ink like every other glyph.
      InboxSignal.moneyIn => (
        HugeIconsStroke.arrowDownLeft01,
        dark ? tone.lower.success : tone.unreadInk,
      ),
      InboxSignal.moneyOut => (
        HugeIconsStroke.arrowUpRight01,
        tone.secondaryInk,
      ),
      InboxSignal.request => (HugeIconsStroke.invoice03, tone.unreadInk),
      InboxSignal.susuActive => (HugeIconsSolid.coins01, tone.unreadInk),
      InboxSignal.susuConfiguring => (
        HugeIconsSolid.coins01,
        tone.secondaryInk,
      ),
      InboxSignal.none => (null, null),
    };
    if (icon == null) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('inbox_signal_${signal.name}'),
      padding: const EdgeInsets.only(right: AzSpace.xs),
      child: Icon(icon, size: 14, color: color),
    );
  }
}
