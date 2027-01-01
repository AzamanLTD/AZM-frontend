/// One row of the Notification Center: a squircle picture with a badge for
/// what the notification is about, the title and body, the time, and the swipe
/// buttons that really exist for it. Several messages from one chat are one
/// row ([NotificationStackRow]) that opens to show them.
///
/// The row sits straight on the lower tone like a chat list row, and slides
/// with the same [AzSwipeRow] the chat list uses, so a swipe feels the same
/// in both places. Unread is shown three ways that do not rely on colour
/// alone: a bolder title, a dot, and the word "Unread" in the spoken label.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/screens/activity/activity_widgets.dart'
    show activitySquircle;
import 'package:azaman/screens/notifications/notification_groups.dart';
import 'package:azaman/screens/notifications/notification_picture.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/theme/az_motion.dart';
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
    NotificationKind.trip => HugeIconsStroke.bus01,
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
    NotificationKind.trip => const Color(0xFF0F766E),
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
    NotificationKind.trip => 'Trip',
    NotificationKind.system => 'Update',
  };
}

String notificationTimeAgo(DateTime dt, DateTime now) {
  final diff = now.difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];
const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The short time at the end of a row: the clock today, the weekday this
/// week, and the date before that.
String notificationTimeLabel(DateTime dt, DateTime now) {
  final at = dt.toLocal();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) {
    return '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }
  if (days < 7) return _weekdays[at.weekday - 1];
  final date = '${at.day} ${_months[at.month - 1]}';
  return at.year == now.year ? date : '$date ${at.year}';
}

/// The unread mark: Azaman's blue where it stands out on the ground, and the
/// text colour on the card colours it would sink into.
Color notificationUnreadColor(Color ground, Color ink) {
  final under = ground.computeLuminance();
  for (final blue in const [Color(0xFF1D37F0), Color(0xFF49C5FF)]) {
    final own = blue.computeLuminance();
    final ratio = own > under
        ? (own + 0.05) / (under + 0.05)
        : (under + 0.05) / (own + 0.05);
    if (ratio >= 3) return blue;
  }
  return ink;
}

/// The colour a swipe button wears. The last button on the left clears the
/// row and is red, like Decline.
Color swipeColorFor(NotificationSwipeAction a) => switch (a) {
  NotificationSwipeAction.pay ||
  NotificationSwipeAction.payBill => AzSwipeColors.go,
  NotificationSwipeAction.track ||
  NotificationSwipeAction.open ||
  NotificationSwipeAction.review ||
  NotificationSwipeAction.reply => AzSwipeColors.info,
  NotificationSwipeAction.markRead => AzSwipeColors.go,
  NotificationSwipeAction.mute ||
  NotificationSwipeAction.unmute => AzSwipeColors.quiet,
  NotificationSwipeAction.dismiss ||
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
    required this.ground,
    required this.dark,
    required this.now,
    required this.onTap,
    required this.onAction,
    this.expanded = false,
    this.face,
    this.openRow,
  });

  final AppNotification notification;
  final bool expanded;
  final NotificationSwipePlan plan;

  /// Primary and secondary text colours of the ground the row sits on.
  final Color ink;
  final Color inkSecondary;

  /// The ground itself; it covers the swipe buttons until the row moves.
  final Color ground;
  final bool dark;
  final DateTime now;
  final NotificationFace? face;
  final VoidCallback onTap;
  final void Function(NotificationSwipeAction action) onAction;
  final ValueNotifier<String?>? openRow;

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

    return _swiping(
      id: n.id,
      plan: plan,
      quickClear: NotificationSwipePlanner.offersUndo(n),
      openRow: openRow,
      onAction: onAction,
      child: Semantics(
        button: true,
        label: spoken,
        onTap: onTap,
        excludeSemantics: true,
        child: ScaleTap(
          onTap: onTap,
          scaleDown: 0.985,
          child: _RowBody(
            ground: ground,
            picture: NotificationPicture(
              icon: kind.icon,
              color: kind.color,
              ground: ground,
              dark: dark,
              quiet: !unread,
              photoUrl: face?.photoUrl,
              name: face?.name,
            ),
            expanded: expanded,
            title: n.title,
            body: n.body,
            unread: unread,
            ink: ink,
            inkSecondary: inkSecondary,
            time: notificationTimeLabel(n.createdAt, now),
            action: expanded ? 'Show less' : opener?.label,
            mark: unread
                ? _UnreadDot(color: notificationUnreadColor(ground, ink))
                : null,
          ),
        ),
      ),
    );
  }
}

/// Several messages from one chat, one on top of the other. A tap opens the
/// pile and shows each message, with a button that opens the chat.
class NotificationStackRow extends StatelessWidget {
  const NotificationStackRow({
    super.key,
    required this.entry,
    required this.plan,
    required this.expanded,
    required this.ink,
    required this.inkSecondary,
    required this.ground,
    required this.dark,
    required this.now,
    required this.onToggle,
    required this.onOpen,
    required this.onAction,
    this.face,
    this.openRow,
  });

  final NotificationEntry entry;
  final NotificationSwipePlan plan;
  final bool expanded;
  final Color ink;
  final Color inkSecondary;
  final Color ground;
  final bool dark;
  final DateTime now;
  final NotificationFace? face;
  final VoidCallback onToggle;

  /// Opens the chat; null when the notification does not say which one.
  final VoidCallback? onOpen;
  final void Function(NotificationSwipeAction action) onAction;
  final ValueNotifier<String?>? openRow;

  /// The most messages the open pile shows; the rest are in the chat.
  static const int shownMessages = 6;

  @override
  Widget build(BuildContext context) {
    final n = entry.newest;
    final kind = NotificationSwipePlanner.kindOf(n);
    final count = entry.items.length;
    final unread = entry.unread;
    final mark = notificationUnreadColor(ground, ink);
    final picture = NotificationPicture(
      icon: kind.icon,
      color: kind.color,
      ground: ground,
      dark: dark,
      quiet: unread == 0,
      photoUrl: face?.photoUrl,
      name: face?.name,
    );
    final head = _swiping(
      id: 'stack-${entry.conversation}',
      plan: plan,
      openRow: openRow,
      onAction: onAction,
      child: Semantics(
        button: true,
        expanded: expanded,
        label:
            '$count messages${unread > 0 ? ', $unread unread' : ''}. '
            '${n.title}. ${n.body}. ${notificationTimeAgo(n.createdAt, now)}',
        excludeSemantics: true,
        child: ScaleTap(
          onTap: onToggle,
          scaleDown: 0.985,
          child: _RowBody(
            ground: ground,
            picture: _Pile(
              ink: ink,
              ground: ground,
              open: expanded,
              child: picture,
            ),
            title: n.title,
            body: n.body,
            unread: unread > 0,
            ink: ink,
            inkSecondary: inkSecondary,
            time: notificationTimeLabel(n.createdAt, now),
            mark: unread > 0
                ? Container(
                    key: const ValueKey('notification-stack-count'),
                    constraints: const BoxConstraints(minWidth: 24),
                    height: 22,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: ShapeDecoration(
                      color: mark,
                      shape: activitySquircle(22),
                    ),
                    child: Text(
                      '$unread',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        color: mark.computeLuminance() > 0.3
                            ? const Color(0xFF07131F)
                            : Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );

    final hidden = count - shownMessages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        AnimatedSize(
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 240),
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !expanded
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(84, 0, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final m in entry.items.take(shownMessages))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: personLabel(
                                  m.title == n.title
                                      ? m.body
                                      : '${m.title}: ${m.body}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 13.8,
                                    height: 1.35,
                                    fontWeight: m.isRead
                                        ? FontWeight.w400
                                        : FontWeight.w600,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                notificationTimeLabel(m.createdAt, now),
                                style: _timeStyle(inkSecondary),
                              ),
                            ],
                          ),
                        ),
                      if (hidden > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Text(
                            '$hidden more in the chat',
                            style: TextStyle(
                              color: inkSecondary,
                              fontSize: 13,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      if (onOpen != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            button: true,
                            label: 'Open chat',
                            excludeSemantics: true,
                            child: ScaleTap(
                              onTap: onOpen,
                              child: Container(
                                key: ValueKey(
                                  'notification-open-chat-'
                                  '${entry.conversation}',
                                ),
                                margin: const EdgeInsets.only(top: 6),
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: ShapeDecoration(
                                  color: ink.withValues(alpha: 0.10),
                                  shape: ContinuousRectangleBorder(
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                ),
                                child: Text(
                                  'Open chat',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 14,
                                    height: 1.6,
                                    fontWeight: FontWeight.w700,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The row's swipe buttons, or just the row when it has none.
Widget _swiping({
  required String id,
  bool quickClear = false,
  required NotificationSwipePlan plan,
  required ValueNotifier<String?>? openRow,
  required void Function(NotificationSwipeAction action) onAction,
  required Widget child,
}) {
  if (plan.start == null && plan.end.isEmpty) return child;
  AzSwipeAction swipe(NotificationSwipeAction a) => AzSwipeAction(
    key: ValueKey('notification-swipe-${a.name}-$id'),
    label: a.label,
    icon: a.icon,
    color: swipeColorFor(a),
    onTap: () => onAction(a),
  );
  return AzSwipeRow(
    key: ValueKey('notification-swipe-row-$id'),
    rowId: id,
    claimOnDragStart: true,
    endCommitLimit: quickClear && plan.end.length == 1 ? 112 : null,
    openRow: openRow,
    closeKeyPrefix: 'notification_swipe_close_',
    start: plan.start == null ? null : swipe(plan.start!),
    end: [for (final a in plan.end) swipe(a)],
    child: child,
  );
}

TextStyle _timeStyle(Color color) => TextStyle(
  color: color,
  fontSize: 12.5,
  fontWeight: FontWeight.w500,
  fontFeatures: const [FontFeature.tabularFigures()],
  decoration: TextDecoration.none,
);

class _UnreadDot extends StatelessWidget {
  const _UnreadDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('notification-unread-dot'),
    width: 10,
    height: 10,
    decoration: ShapeDecoration(color: color, shape: activitySquircle(10)),
  );
}

/// The edges of the messages under the top one.
class _Pile extends StatelessWidget {
  const _Pile({
    required this.ink,
    required this.ground,
    required this.open,
    required this.child,
  });

  final Color ink;
  final Color ground;
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget under(
      Offset by,
      double turns,
      double alpha,
    ) => TweenAnimationBuilder(
      tween: Tween<double>(end: open ? 0 : 1),
      duration: AzMotion.duration(context, const Duration(milliseconds: 240)),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Transform.translate(
        offset: by * t,
        child: Transform.rotate(angle: turns * 2 * math.pi * t, child: child),
      ),
      child: Container(
        width: 50,
        height: 50,
        decoration: ShapeDecoration(
          color: Color.alphaBlend(ink.withValues(alpha: alpha), ground),
          shape: activitySquircle(50),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        under(const Offset(7, 6), 0.033, 0.12),
        under(const Offset(4, 3), 0.017, 0.24),
        child,
      ],
    );
  }
}

class _RowBody extends StatelessWidget {
  const _RowBody({
    required this.ground,
    required this.picture,
    required this.title,
    required this.body,
    required this.unread,
    required this.ink,
    required this.inkSecondary,
    required this.time,
    this.expanded = false,
    this.action,
    this.mark,
  });

  final bool expanded;
  final Color ground;
  final Widget picture;
  final String title;
  final String body;
  final bool unread;
  final Color ink;
  final Color inkSecondary;
  final String time;

  /// What a tap opens ("Track"), on a row that opens something.
  final String? action;
  final Widget? mark;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: ground,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 74),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 11, 20, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 54, child: picture),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    personLabel(
                      title,
                      maxLines: expanded ? null : 1,
                      overflow: expanded
                          ? TextOverflow.clip
                          : TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 15.5,
                        letterSpacing: -0.2,
                        fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 2),
                    personLabel(
                      body,
                      maxLines: expanded ? null : 2,
                      overflow: expanded
                          ? TextOverflow.clip
                          : TextOverflow.ellipsis,
                      style: TextStyle(
                        color: inkSecondary,
                        fontSize: 13.8,
                        height: 1.35,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (action != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        action!,
                        style: TextStyle(
                          color: ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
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
                  Text(time, style: _timeStyle(unread ? ink : inkSecondary)),
                  if (mark != null) ...[const SizedBox(height: 8), mark!],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
