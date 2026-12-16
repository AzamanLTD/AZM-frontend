/// A chat list row that slides.
///
///   * Swipe RIGHT: Send. It is the main action, so a long swipe sends
///     straight away (the chat opens on the send sheet); a short one
///     leaves the Send button showing.
///   * Swipe LEFT: Mute and Archive. A short swipe leaves both buttons
///     showing; a long swipe archives. A chat is never deleted from here.
///
/// The row itself stays see-through: only the strip the row has moved off
/// is painted, so the list's ground (and its doodles) show behind the row.
/// Every action is also a semantics action, so nobody has to swipe.
library;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/swipe/az_swipe_row.dart';

/// The chat list's swipe row: the shared [AzSwipeRow] engine with Send on the
/// right and Mute / Archive on the left.
class InboxSwipeRow extends StatelessWidget {
  const InboxSwipeRow({
    super.key,
    required this.rowId,
    required this.child,
    required this.muted,
    required this.archived,
    required this.onMute,
    required this.onArchive,
    this.onSend,
    this.openRow,
  });

  /// Unique per row; [openRow] holds the id of the one row left open.
  final String rowId;
  final Widget child;
  final bool muted;
  final bool archived;
  final VoidCallback onMute;
  final VoidCallback onArchive;

  /// Null for a row with nobody to send to (a group): no right swipe.
  final VoidCallback? onSend;

  /// Opening one row closes whichever other row was open.
  final ValueNotifier<String?>? openRow;

  /// One button's width on the left-swipe side, and the Send button's.
  static const double buttonWidth = AzSwipeRow.buttonWidth;
  static const double sendWidth = AzSwipeRow.startWidth;

  static const _muteFill = AzSwipeColors.quiet;
  static const _archiveFill = AzSwipeColors.info;

  @override
  Widget build(BuildContext context) {
    return AzSwipeRow(
      rowId: rowId,
      openRow: openRow,
      closeKeyPrefix: 'inbox_swipe_close_',
      start: onSend == null
          ? null
          : AzSwipeAction(
              key: const ValueKey('inbox_swipe_send'),
              label: 'Send',
              semanticsLabel: 'Send money',
              icon: HugeIconsSolid.moneySend01,
              color: InboxAction.send.color,
              onTap: onSend!,
            ),
      end: [
        AzSwipeAction(
          key: const ValueKey('inbox_swipe_mute'),
          label: muted ? 'Unmute' : 'Mute',
          icon: muted
              ? HugeIconsSolid.notification01
              : HugeIconsSolid.notificationOff01,
          color: _muteFill,
          onTap: onMute,
        ),
        AzSwipeAction(
          key: const ValueKey('inbox_swipe_archive'),
          label: archived ? 'Unarchive' : 'Archive',
          icon: HugeIconsSolid.archive02,
          color: _archiveFill,
          onTap: onArchive,
        ),
      ],
      child: child,
    );
  }
}
