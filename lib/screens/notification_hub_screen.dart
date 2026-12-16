// =============================================================================
// NOTIFICATION HUB — the two-tone inbox.
//
// Upper tone: how many are waiting for you (a dash while there is nothing
// to count from), and category chips with their counts. Lower tone: the list
// grouped by day, one rounded card per day, squircle category icons, an
// unread dot (no glow), and an action word on every row that really opens
// something. A row opens only what its payload names; informational rows say
// nothing more. Swiping a row left marks it read (it springs back).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/router/app_router.dart' show handleNotificationTap;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The category groups the chips filter on.
enum _Group { all, money, security, social, chat, system }

extension on _Group {
  String get label => switch (this) {
    _Group.all => 'All',
    _Group.money => 'Money',
    _Group.security => 'Security',
    _Group.social => 'Social',
    _Group.chat => 'Chat',
    _Group.system => 'System',
  };

  bool has(AppNotification n) => switch (this) {
    _Group.all => true,
    _Group.money => n.category == NotificationCategory.money,
    _Group.security => n.category == NotificationCategory.securityAccount,
    _Group.social => n.category == NotificationCategory.social,
    _Group.chat => n.category == NotificationCategory.chat,
    _Group.system =>
      n.category == NotificationCategory.system ||
          n.category == NotificationCategory.adminSystem ||
          n.category == NotificationCategory.vendorPriority ||
          n.category == NotificationCategory.general,
  };
}

IconData _categoryIcon(NotificationCategory category) {
  switch (category) {
    case NotificationCategory.securityAccount:
      return HugeIconsStroke.lockKey;
    case NotificationCategory.vendorPriority:
      return HugeIconsStroke.store01;
    case NotificationCategory.adminSystem:
    case NotificationCategory.system:
      return HugeIconsStroke.shield01;
    case NotificationCategory.money:
      return HugeIconsStroke.moneyReceiveFlow01;
    case NotificationCategory.social:
      return HugeIconsStroke.userGroup;
    case NotificationCategory.chat:
      return HugeIconsStroke.message01;
    case NotificationCategory.general:
      return HugeIconsStroke.notification01;
  }
}

/// The word on a row that opens something, or null when it only informs.
String? _actionWord(AppNotification n) {
  final action = NotificationActionDispatcher.resolve(n.actionPayload);
  if (action.resolution == NotificationActionResolution.informational ||
      action.resolution == NotificationActionResolution.unsupportedAction) {
    return null;
  }
  return switch (n.actionPayload?['action']?.toString()) {
    'OPEN_ORDER' => 'Track',
    'OPEN_SUSU' || 'OPEN_SUSU_INVITE' => 'Open',
    'OPEN_FRIEND_REQUEST' => 'Review',
    'OPEN_CHAT' || 'OPEN_FRIEND_CHAT' => 'Reply',
    _ => 'Open',
  };
}

String _dayLabel(DateTime dt, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(dt.year, dt.month, dt.day);
  if (date == today) return 'Today';
  if (date == today.subtract(const Duration(days: 1))) return 'Yesterday';
  const months = [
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
  return '${dt.day} ${months[dt.month - 1]}';
}

String _timeAgo(DateTime dt, DateTime now) {
  final diff = now.difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

class NotificationHubScreen extends ConsumerStatefulWidget {
  const NotificationHubScreen({super.key});

  @override
  ConsumerState<NotificationHubScreen> createState() =>
      _NotificationHubScreenState();
}

class _NotificationHubScreenState extends ConsumerState<NotificationHubScreen> {
  _Group _group = _Group.all;
  bool _markingAllRead = false;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(notificationProvider);
    final unreadCount = ref.watch(unreadCountProvider);
    final shown = [
      for (final n in all)
        if (_group.has(n)) n,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final now = DateTime.now();

    return AzTwoToneFrame(
      title: 'Notifications',
      showBack: true,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AzRoutes.shell);
        }
      },
      doodles: DoodlePage.home,
      onRefresh: () => ref.read(notificationProvider.notifier).refresh(),
      actions: [
        if (unreadCount > 0)
          AzFrameIconButton(
            key: const ValueKey('notifications-mark-all'),
            icon: HugeIconsStroke.checkmarkCircle01,
            label: 'Mark all read',
            onTap: _markingAllRead ? () {} : _onMarkAllRead,
          ),
      ],
      upper: (context, tone) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  all.isEmpty
                      ? 'Unread'
                      : (unreadCount > 0 ? 'Waiting for you' : 'Nothing waiting'),
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  all.isEmpty
                      ? '\u2014'
                      : (unreadCount > 0
                            ? '$unreadCount unread'
                            : 'All caught up'),
                  style: AzText.money(
                    tone.upper.textPrimary,
                    size: 36,
                    weight: FontWeight.w600,
                    tracking: -0.6,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          ActivityChips(
            labels: [
              for (final g in _Group.values)
                () {
                  final c = all.where(g.has).length;
                  return c > 0 && g != _Group.all ? '${g.label} $c' : g.label;
                }(),
            ],
            selected: _group.index,
            tone: tone,
            onSelect: (i) {
              AzamanHaptics.toggle();
              setState(() => _group = _Group.values[i]);
            },
          ),
          const SizedBox(height: 4),
        ],
      ),
      lower: (context, tone) {
        if (shown.isEmpty) {
          return ActivityMessage(
            scene: AzStateScene.emptyBox,
            title: all.isEmpty ? 'No notifications yet' : 'Nothing in ${_group.label}',
            body: all.isEmpty
                ? 'New activity on your money, orders and chats shows up here.'
                : 'Try another category.',
            tone: tone,
          );
        }
        final groups = <String, List<AppNotification>>{};
        for (final n in shown) {
          groups.putIfAbsent(_dayLabel(n.createdAt, now), () => []).add(n);
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
                  child: Text(
                    entry.key,
                    style: TextStyle(
                      color: tone.lower.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: ShapeDecoration(
                    color: tone.lowerCard,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(44),
                    ),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < entry.value.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 76),
                            child: Divider(
                              height: 1,
                              thickness: 0.5,
                              color: tone.lowerTrack,
                            ),
                          ),
                        _NotificationRow(
                          notification: entry.value[i],
                          tone: tone,
                          now: now,
                          onTap: () => _open(entry.value[i]),
                          onSwipeRead: () => ref
                              .read(notificationProvider.notifier)
                              .markAsRead(entry.value[i].id),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _open(AppNotification n) {
    AzamanHaptics.nav();
    ref.read(notificationProvider.notifier).markAsRead(n.id);
    _navigateFromNotification(context, n);
  }

  Future<void> _onMarkAllRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    AzamanHaptics.confirm();

    final updated = await ref
        .read(notificationProvider.notifier)
        .markAllAsRead();

    if (!mounted) return;
    setState(() => _markingAllRead = false);

    if (updated == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't reach the server. We'll retry next time you open this screen.",
          ),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
    } else if (updated > 0) {
      AzamanHaptics.commit();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Marked $updated notification${updated == 1 ? '' : 's'} as read.',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _navigateFromNotification(
    BuildContext context,
    AppNotification notification,
  ) {
    final action = NotificationActionDispatcher.resolve(
      notification.actionPayload,
    );
    // REVIEW 4.2 — DELEGATED actions keep their ESTABLISHED imperative
    // behaviour (e.g. OPEN_CHAT's FriendChatScreen push with friendship
    // state): the dispatcher stays pure, and the hub forwards to the
    // pre-existing router handler instead of inventing a stand-in route.
    // Close the hub first so the imperative push stacks on MainWrapper,
    // exactly like the deep-link path below.
    if (action.resolution == NotificationActionResolution.delegated) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      handleNotificationTap(
        action: action.actionName!,
        actionPayload: action.payload,
      );
      return;
    }
    if (action.resolution != NotificationActionResolution.navigable) {
      // REVIEW 4.1 — informational payloads and unsupported actions tell
      // the truth here too: nothing opens, nothing pretends to succeed.
      if (action.resolution == NotificationActionResolution.unsupportedAction) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("This notification's action isn't available yet."),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    final route = action.route!;

    // BUGFIX (2026-05-31): navigation uses `context.push` (not `context.go`)
    // so the imperative MainWrapper stack survives the deep-link and back
    // pops to a live screen.
    final router = GoRouter.of(context);
    // Close the notification hub first so the back-stack ends up as
    // [MainWrapper → destination], not [MainWrapper → NotificationHub
    // → destination].
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    // Defer the push to the next frame so the pop above completes first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      router.push(route);
    });
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.notification,
    required this.tone,
    required this.now,
    required this.onTap,
    required this.onSwipeRead,
  });

  final AppNotification notification;
  final AzTwoTone tone;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onSwipeRead;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final lower = tone.lower;
    final action = _actionWord(n);
    final row = Semantics(
      button: true,
      label:
          '${n.isRead ? '' : 'Unread. '}${n.title}. ${n.body}'
          '${action == null ? '' : '. $action'}',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: lower.textPrimary.withValues(
                      alpha: n.isRead ? 0.07 : 0.14,
                    ),
                    shape: activitySquircle(44),
                  ),
                  child: Icon(
                    _categoryIcon(n.category),
                    size: 22,
                    color: n.isRead ? tone.lowerSecondaryInk : lower.textPrimary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              n.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: lower.textPrimary,
                                fontSize: 16,
                                fontWeight: n.isRead
                                    ? FontWeight.w500
                                    : FontWeight.w700,
                              ),
                            ),
                          ),
                          if (!n.isRead) ...[
                            const SizedBox(width: 8),
                            Container(
                              key: const ValueKey('notification-unread-dot'),
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: lower.textPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        n.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tone.lowerSecondaryInk,
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            _timeAgo(n.createdAt, now),
                            style: TextStyle(
                              color: tone.lowerSecondaryInk,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const Spacer(),
                          if (action != null)
                            Text(
                              action,
                              style: TextStyle(
                                color: lower.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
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
    if (n.isRead) return row;
    return Dismissible(
      key: ValueKey('notification-${n.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: tone.chipFill,
        child: Text(
          'Mark read',
          style: TextStyle(
            color: lower.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      confirmDismiss: (_) async {
        AzamanHaptics.toggle();
        onSwipeRead();
        return false;
      },
      child: row,
    );
  }
}
