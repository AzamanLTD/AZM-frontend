/// One row of the Notification Center: a tonal squircle badge for what the
/// notification is about, the title and body, the time, and the swipe buttons
/// that really exist for it.
///
/// The row sits straight on the lower tone like a chat list row, and slides
/// with the same [AzSwipeRow] the chat list uses, so a swipe feels the same
/// in both places. Unread is shown three ways that do not rely on colour
/// alone: a bolder title, a dot, and the word "Unread" in the spoken label.
library;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/swipe/az_swipe_row.dart';

/// The badge colour and symbol for each kind. One look per kind, the same in
/// the list and in the filters, so a payment request is always the same
/// colour.
extension NotificationKindLook on NotificationKind {
  IconData get icon => switch (this) {
    NotificationKind.paymentRequest => HugeIconsStroke.moneyReceive01,
    NotificationKind.bill => HugeIconsStroke.invoice01,
    NotificationKind.order => HugeIconsStroke.shoppingBag01,
    NotificationKind.orderCancelled => HugeIconsStroke.cancel01,
    NotificationKind.chat => HugeIconsStroke.message01,
    NotificationKind.susu => HugeIconsStroke.coins01,
    NotificationKind.friendRequest => HugeIconsStroke.userAdd01,
    NotificationKind.security => HugeIconsStroke.lockKey,
    NotificationKind.money => HugeIconsStroke.moneyReceiveFlow01,
    NotificationKind.social => HugeIconsStroke.userGroup,
    NotificationKind.system => HugeIconsStroke.notification01,
  };

  Color get color => switch (this) {
    NotificationKind.paymentRequest => const Color(0xFFB45309),
    NotificationKind.bill => const Color(0xFF6D28D9),
    NotificationKind.order => const Color(0xFF0369A1),
    NotificationKind.orderCancelled => const Color(0xFFB45309),
    NotificationKind.chat => const Color(0xFF1D4ED8),
    NotificationKind.susu => const Color(0xFFBE123C),
    NotificationKind.friendRequest => const Color(0xFF0F766E),
    NotificationKind.security => const Color(0xFFB91C1C),
    NotificationKind.money => const Color(0xFF15803D),
    NotificationKind.social => const Color(0xFF7C3AED),
    NotificationKind.system => const Color(0xFF52525B),
  };

  String get label => switch (this) {
    NotificationKind.paymentRequest => 'Payment request',
    NotificationKind.bill => 'Bill',
    NotificationKind.order => 'Order',
    NotificationKind.orderCancelled => 'Cancelled',
    NotificationKind.chat => 'Message',
    NotificationKind.susu => 'Susu',
    NotificationKind.friendRequest => 'Friend request',
    NotificationKind.security => 'Security',
    NotificationKind.money => 'Money',
    NotificationKind.social => 'Social',
    NotificationKind.system => 'Update',
  };
}

/// The squircle badge: a 48dp tonal tile with a 22dp stroke icon, the same
/// size as the icons in the rest of the app's lists.
class NotificationBadge extends StatelessWidget {
  const NotificationBadge({
    super.key,
    required this.kind,
    required this.read,
    required this.dark,
  });

  final NotificationKind kind;
  final bool read;
  final bool dark;

  static const double size = 48;
  static const double iconSize = 22;

  @override
  Widget build(BuildContext context) {
    // In dark mode the colour is lifted so the icon still reads on the tile.
    final ink = dark ? Color.lerp(kind.color, Colors.white, 0.4)! : kind.color;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: ink.withValues(alpha: read ? 0.10 : 0.18),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      child: Icon(
        kind.icon,
        size: iconSize,
        color: read ? ink.withValues(alpha: 0.72) : ink,
      ),
    );
  }
}

String notificationTimeAgo(DateTime dt, DateTime now) {
  final diff = now.difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// The colour a swipe button wears. The last button on the left is the
/// harmless one; Decline and Delete are the red ones.
Color swipeColorFor(NotificationSwipeAction a) => switch (a) {
  NotificationSwipeAction.pay ||
  NotificationSwipeAction.payBill => AzSwipeColors.go,
  NotificationSwipeAction.track ||
  NotificationSwipeAction.open ||
  NotificationSwipeAction.review ||
  NotificationSwipeAction.reply => AzSwipeColors.info,
  NotificationSwipeAction.markRead => AzSwipeColors.go,
  NotificationSwipeAction.mute ||
  NotificationSwipeAction.unmute ||
  NotificationSwipeAction.dismiss => AzSwipeColors.quiet,
  NotificationSwipeAction.decline ||
  NotificationSwipeAction.delete => AzSwipeColors.danger,
};

class NotificationRow extends StatelessWidget {
  const NotificationRow({
    super.key,
    required this.notification,
    required this.plan,
    required this.ink,
    required this.inkSecondary,
    required this.dark,
    required this.now,
    required this.onTap,
    required this.onAction,
    this.openRow,
  });

  final AppNotification notification;
  final NotificationSwipePlan plan;

  /// Primary and secondary text colours of the ground the row sits on.
  final Color ink;
  final Color inkSecondary;
  final bool dark;
  final DateTime now;
  final VoidCallback onTap;
  final void Function(NotificationSwipeAction action) onAction;
  final ValueNotifier<String?>? openRow;

  AzSwipeAction _swipe(NotificationSwipeAction a) => AzSwipeAction(
    key: ValueKey('notification-swipe-${a.name}-${notification.id}'),
    label: a.label,
    icon: a.icon,
    color: swipeColorFor(a),
    onTap: () => onAction(a),
  );

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final kind = NotificationSwipePlanner.kindOf(n);
    final opener = plan.start != null && plan.start!.opens ? plan.start : null;
    final unread = !n.isRead;
    final spoken =
        '${unread ? 'Unread. ' : ''}${kind.label}. ${n.title}. ${n.body}. '
        '${notificationTimeAgo(n.createdAt, now)}'
        '${opener == null ? '' : '. ${opener.label}'}';

    final content = Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        scaleDown: 0.985,
        child: ColoredBox(
          color: unread
              ? ink.withValues(alpha: dark ? 0.06 : 0.045)
              : Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NotificationBadge(kind: kind, read: !unread, dark: dark),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          n.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 16,
                            letterSpacing: -0.2,
                            fontWeight: unread
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          n.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: inkSecondary,
                            fontSize: 14,
                            height: 1.3,
                          ),
                        ),
                        if (opener != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            opener.label,
                            style: TextStyle(
                              color: ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        notificationTimeAgo(n.createdAt, now),
                        style: TextStyle(
                          color: unread ? ink : inkSecondary,
                          fontSize: 12.5,
                          fontWeight: unread
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      if (unread) ...[
                        const SizedBox(height: 8),
                        Container(
                          key: const ValueKey('notification-unread-dot'),
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: kind.color.withValues(alpha: 1),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (plan.start == null && plan.end.isEmpty) return content;
    return AzSwipeRow(
      key: ValueKey('notification-swipe-row-${n.id}'),
      rowId: n.id,
      openRow: openRow,
      closeKeyPrefix: 'notification_swipe_close_',
      start: plan.start == null ? null : _swipe(plan.start!),
      end: [for (final a in plan.end) _swipe(a)],
      child: content,
    );
  }
}
