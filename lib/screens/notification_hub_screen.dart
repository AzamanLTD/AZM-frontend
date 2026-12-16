// =============================================================================
// NOTIFICATION CENTER — the two-tone inbox.
//
// Upper tone: how many are waiting for you (a dash while there is nothing to
// count from), and category chips with their counts. Lower tone: the list
// grouped by day, rows straight on the tone like the chat list, each with a
// tonal squircle badge for what it is about and the same swipe buttons the
// chat list has (one shared [AzSwipeRow]). A row offers only the buttons that
// really exist for it (see [NotificationSwipePlanner]); a row opens only what
// its payload names; informational rows say nothing more.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show handleNotificationTap;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/notifications/notification_actions.dart';
import 'package:azaman/screens/notifications/notification_row.dart';
import 'package:azaman/screens/notifications/notification_states.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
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

class NotificationHubScreen extends ConsumerStatefulWidget {
  const NotificationHubScreen({super.key});

  @override
  ConsumerState<NotificationHubScreen> createState() =>
      _NotificationHubScreenState();
}

class _NotificationHubScreenState extends ConsumerState<NotificationHubScreen> {
  _Group _group = _Group.all;
  bool _markingAllRead = false;

  /// The one row left open by a swipe; opening another closes it.
  final ValueNotifier<String?> _openRow = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _openRow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(notificationProvider);
    final unreadCount = ref.watch(unreadCountProvider);
    final load = ref.watch(notificationLoadProvider);
    final friends = ref.watch(friendProvider).friends;
    final dark = ref.watch(themeProvider).colors.isDark;
    final shown = [
      for (final n in all)
        if (_group.has(n)) n,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final now = DateTime.now();

    Map<String, dynamic>? friendOf(AppNotification n) {
      final id = NotificationSwipePlanner.chatId(n);
      if (id == null) return null;
      for (final f in friends) {
        if ((f['friendshipId'] ?? f['id'])?.toString() == id) return f;
      }
      return null;
    }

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
                      : (unreadCount > 0
                            ? 'Waiting for you'
                            : 'Nothing waiting'),
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  all.isEmpty
                      ? '—'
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
        // Idle means nothing has been asked yet (no session token): not an
        // answer, so it is not "No notifications yet" either.
        if (all.isEmpty &&
            (load == NotificationLoadState.loading ||
                load == NotificationLoadState.idle)) {
          return NotificationSkeleton(color: tone.lowerTrack);
        }
        if (all.isEmpty && load == NotificationLoadState.failed) {
          return ActivityMessage(
            scene: AzStateScene.offline,
            title: "Couldn't load notifications",
            body: 'Check your connection, then try again.',
            tone: tone,
            actionLabel: 'Try again',
            onAction: () => ref.read(notificationProvider.notifier).refresh(),
          );
        }
        if (shown.isEmpty) {
          return ActivityMessage(
            scene: AzStateScene.emptyBox,
            title: all.isEmpty
                ? 'No notifications yet'
                : 'Nothing in ${_group.label}',
            body: all.isEmpty
                ? 'New activity on your money, orders and chats shows up here.'
                : 'Try another category.',
            tone: tone,
          );
        }
        final groups = <String, List<AppNotification>>{};
        for (final n in shown) {
          groups
              .putIfAbsent(notificationDayLabel(n.createdAt, now), () => [])
              .add(n);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (load == NotificationLoadState.failed)
              NotificationStaleBanner(
                ink: tone.lower.textPrimary,
                inkSecondary: tone.lowerSecondaryInk,
                onRetry: () =>
                    ref.read(notificationProvider.notifier).refresh(),
              ),
            for (final entry in groups.entries) ...[
              NotificationDayHeading(
                label: entry.key,
                color: tone.lowerSecondaryInk,
              ),
              for (final n in entry.value)
                NotificationRow(
                  key: ValueKey('notification-${n.id}'),
                  notification: n,
                  plan: NotificationSwipePlanner.planFor(
                    n,
                    canMuteChat: friendOf(n) != null,
                    chatMuted: friendOf(n)?['muted'] == true,
                  ),
                  ink: tone.lower.textPrimary,
                  inkSecondary: tone.lowerSecondaryInk,
                  dark: dark,
                  now: now,
                  openRow: _openRow,
                  onTap: () => _open(n),
                  onAction: (a) => _runner.run(n, a),
                ),
            ],
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  late final NotificationActionRunner _runner = NotificationActionRunner(
    ref: ref,
    open: _open,
    say: _say,
  );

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
      _say(
        "Couldn't reach the server. We'll retry next time you open this screen.",
      );
    } else if (updated > 0) {
      AzamanHaptics.commit();
      _say('Marked $updated notification${updated == 1 ? '' : 's'} as read.');
    }
  }

  void _navigateFromNotification(
    BuildContext context,
    AppNotification notification,
  ) {
    final action = NotificationSwipePlanner.resolveOpen(notification);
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
        _say("This notification's action isn't available yet.");
      }
      return;
    }
    _pushAfterClose(context, action.route!);
  }

  /// BUGFIX (2026-05-31): navigation uses `context.push` (not `context.go`)
  /// so the imperative MainWrapper stack survives the deep-link and back
  /// pops to a live screen. The hub closes first so the back-stack ends up as
  /// [MainWrapper → destination], not [MainWrapper → NotificationHub →
  /// destination]; the push is deferred to the next frame so the pop
  /// completes first.
  void _pushAfterClose(BuildContext context, String route) {
    final router = GoRouter.of(context);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      router.push(route);
    });
  }
}
