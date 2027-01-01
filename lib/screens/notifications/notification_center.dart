/// The Notification Center itself: what the bell panel and the full page have
/// in common, which is everything but their frame.
///
/// A surface mixes [NotificationCenter] into its state, puts [centerUpper] on
/// the upper tone and [centerLower] on the lower one, and says how it opens
/// things and how it shows a short message. What is shown, how it is filed,
/// what each button does and when the lists are read again are the same in
/// both, because they are written once, here.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/notifications/notification_actions.dart';
import 'package:azaman/screens/notifications/notification_chips.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_groups.dart';
import 'package:azaman/screens/notifications/notification_live_card.dart';
import 'package:azaman/screens/notifications/notification_picture.dart';
import 'package:azaman/screens/notifications/notification_row.dart';
import 'package:azaman/screens/notifications/notification_states.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/screens/notifications/notification_ticket.dart';
import 'package:azaman/screens/orders/order_tracking_screen.dart'
    show orderTrackingProvider;
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

mixin NotificationCenter<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  // ── What the surface provides ───────────────────────────────────────────

  /// Shows a short message.
  void say(String text);

  /// Marks a notification read and opens what it is about.
  void openNotification(AppNotification n);

  /// Opens a page of the app over the surface, or in place of it.
  void openRoute(String route);

  /// Opens a store order, whose page is found by its id.
  void openStoreOrder(String orderId);

  /// Extra parts at the top of the lower tone.
  List<Widget> centerExtras(BuildContext context, AzTwoTone tone) => const [];

  // ── State ───────────────────────────────────────────────────────────────

  NotificationGroup _group = NotificationGroup.all;

  /// The one row left open by a swipe; opening another closes it.
  final ValueNotifier<String?> _openRow = ValueNotifier<String?>(null);
  final Set<String> _expanded = {};
  String? _readingNotice;
  bool _markingAllRead = false;
  bool get markingAllRead => _markingAllRead;

  late final NotificationActionRunner _runner = NotificationActionRunner(
    ref: ref,
    open: openNotification,
    say: say,
  );

  late final SocketService _socket;
  Timer? _tick;
  Timer? _soon;

  /// How often things in progress are asked about again. Orders also move on
  /// the server's own signal; a coach's crew sends none.
  static const Duration _every = Duration(seconds: 30);

  bool get _signedIn => ref.read(authProvider).user?.token.isNotEmpty ?? false;

  @override
  void initState() {
    super.initState();
    _socket = ref.read(socketServiceProvider);
    _socket.onShopOrderEvent(_onShopOrder);
    _socket.onNewNotification(_onNews);
    Future.microtask(() {
      if (mounted) readFeed();
    });
    _tick = Timer.periodic(_every, (_) => _onTick());
  }

  @override
  void dispose() {
    _socket.removeShopOrderEventListener(_onShopOrder);
    _socket.removeNewNotificationListener(_onNews);
    _tick?.cancel();
    _soon?.cancel();
    _openRow.dispose();
    super.dispose();
  }

  /// Asks the server again for everything above the list.
  void readFeed() {
    if (!_signedIn) return;
    final friends = ref.read(friendProvider);
    friends.fetchPendingRequests();
    if (friends.friends.isEmpty) friends.fetchFriends();
    _readLive();
    ref.invalidate(myReservationsProvider);
    ref.invalidate(notificationBillsProvider);
    ref.invalidate(moneyAsksProvider);
  }

  void _readLive() {
    ref.invalidate(myStoreOrdersProvider);
    ref.invalidate(orderTrackingProvider);
    ref.invalidate(myTransitBookingsProvider);
    ref.invalidate(myDineInTabsProvider);
  }

  void _onShopOrder(Map<String, dynamic> payload, String event) {
    if (!mounted || !_signedIn) return;
    ref.invalidate(myStoreOrdersProvider);
    ref.invalidate(orderTrackingProvider);
  }

  /// Something happened. Several can land together, so the lists are read
  /// once, a moment later.
  void _onNews(Map<String, dynamic> _) {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 600), () {
      if (mounted) readFeed();
    });
  }

  void _onTick() {
    if (!mounted || !_signedIn) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    if (ref.read(notificationFeedProvider).live.isEmpty) return;
    _readLive();
  }

  /// Reads the list and everything above it again.
  Future<void> refreshCenter() async {
    readFeed();
    await ref.read(notificationProvider.notifier).refresh();
  }

  // ── Actions ─────────────────────────────────────────────────────────────

  /// Marks everything read and says what the server answered.
  Future<void> markAllRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    AzamanHaptics.confirm();
    final updated = await ref
        .read(notificationProvider.notifier)
        .markAllAsRead();
    if (!mounted) return;
    setState(() => _markingAllRead = false);
    if (updated == null) {
      say("Couldn't reach the server. We'll retry next time you open this.");
    } else if (updated > 0) {
      AzamanHaptics.commit();
      say('Marked $updated notification${updated == 1 ? '' : 's'} as read.');
    }
  }

  /// A ticket is settled: say so, and the notification that brought it here
  /// has been dealt with too.
  void _onSettled(NeedsYouItem item, String sentence) {
    if (!mounted) return;
    AzamanHaptics.commit();
    say(sentence);
    final notifier = ref.read(notificationProvider.notifier);
    for (final n in ref.read(notificationProvider)) {
      if (!n.isRead &&
          (n.actionPayload?.values.any((v) => v?.toString() == item.id) ??
              false)) {
        notifier.markAsRead(n.id);
      }
    }
  }

  void _openLive(LiveItem item) {
    AzamanHaptics.nav();
    final route = item.route;
    if (route != null) {
      openRoute(route);
    } else {
      openStoreOrder(item.id);
    }
  }

  // ── The upper tone ──────────────────────────────────────────────────────

  /// One line under the title: what is waiting and what is moving, or how
  /// many are unread when there is neither. A dash while there is nothing to
  /// count from.
  String _summary(NotificationFeed feed, int rows, int unread) {
    final needs = feed.needs.length;
    final live = feed.live.length;
    final parts = [
      if (needs > 0) '$needs need${needs == 1 ? 's' : ''} you',
      if (live > 0) '$live happening now',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    if (rows == 0) return '\u2014';
    return unread > 0 ? '$unread unread' : 'All caught up';
  }

  Widget centerUpper(BuildContext context, AzTwoTone tone) {
    final all = ref.watch(notificationProvider);
    final feed = ref.watch(notificationFeedProvider);
    final hasBusiness = ref.watch(myBusinessProvider).profile != null;
    final businessUnread = ref.watch(bizUnreadCountProvider);
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    final unread = all.where((n) => !n.isRead).length;
    final asked =
        feed.status == FeedStatus.ready || feed.status == FeedStatus.failed;

    int countOf(NotificationGroup g) => switch (g) {
      NotificationGroup.all => 0,
      NotificationGroup.business => businessUnread,
      _ => all.where(g.has).length,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(
            _summary(feed, all.length, unread),
            key: const ValueKey('notification-summary'),
            style: TextStyle(
              color: soft,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.none,
            ),
          ),
        ),
        if (asked || feed.needs.isNotEmpty) ...[
          NotificationDayHeading(label: 'Needs you', color: ink),
          NotificationTicketDeck(
            items: feed.needs,
            onOpen: (item, route) {
              AzamanHaptics.nav();
              openRoute(route);
            },
            onSettled: _onSettled,
            empty: feed.status == FeedStatus.ready
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      'Nothing is waiting for you.',
                      style: TextStyle(
                        color: soft,
                        fontSize: 14,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (feed.status == FeedStatus.failed)
            _Unchecked(
              ink: ink,
              soft: soft,
              some: feed.needs.isNotEmpty || feed.live.isNotEmpty,
              onRetry: readFeed,
            ),
        ],
        const SizedBox(height: 12),
        NotificationChips(
          selected: _group,
          onSelect: (g) => setState(() => _group = g),
          groups: [
            for (final g in NotificationGroup.values)
              if (switch (g) {
                NotificationGroup.updates => g == _group || countOf(g) > 0,
                NotificationGroup.business => hasBusiness,
                _ => true,
              })
                (g, countOf(g)),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  // ── The lower tone ──────────────────────────────────────────────────────

  Widget centerLower(BuildContext context, AzTwoTone tone) {
    final feed = ref.watch(notificationFeedProvider);
    final now = ref.watch(notificationNowProvider)();
    final ink = tone.lower.textPrimary;
    final group =
        _group == NotificationGroup.business &&
            ref.watch(myBusinessProvider).profile == null
        ? NotificationGroup.all
        : _group;
    final live =
        group == NotificationGroup.all || group == NotificationGroup.orders
        ? feed.live
        : const <LiveItem>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...centerExtras(context, tone),
        AnimatedSize(
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 280),
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: live.isEmpty
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NotificationDayHeading(label: 'Happening now', color: ink),
                    for (final item in live)
                      NotificationLiveCard(
                        key: ValueKey('notification-live-${item.key}'),
                        item: item,
                        tone: tone,
                        now: now,
                        onTap: () => _openLive(item),
                      ),
                  ],
                ),
        ),
        if (group == NotificationGroup.business)
          _BusinessCard(
            tone: tone,
            unread: ref.watch(bizUnreadCountProvider),
            onTap: () {
              AzamanHaptics.nav();
              openRoute(AzRoutes.businessNotifications);
            },
          )
        else
          ..._list(tone, feed, group, now),
        const SizedBox(height: 8),
      ],
    );
  }

  List<Widget> _list(
    AzTwoTone tone,
    NotificationFeed feed,
    NotificationGroup group,
    DateTime now,
  ) {
    final all = ref.watch(notificationProvider);
    final load = ref.watch(notificationLoadProvider);

    // Idle means nothing has been asked yet (no session): that is not an
    // answer, so it is not "No notifications yet" either.
    if (all.isEmpty &&
        (load == NotificationLoadState.loading ||
            load == NotificationLoadState.idle)) {
      return [NotificationSkeleton(color: tone.lowerTrack)];
    }
    if (all.isEmpty && load == NotificationLoadState.failed) {
      return [
        ActivityMessage(
          scene: AzStateScene.offline,
          title: "Couldn't load notifications",
          body: 'Check your connection, then try again.',
          tone: tone,
          actionLabel: 'Try again',
          onAction: refreshCenter,
        ),
      ];
    }
    final shown = [
      for (final n in all)
        if (group.has(n)) n,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (shown.isEmpty) {
      return [
        ActivityMessage(
          scene: AzStateScene.emptyBox,
          title: all.isEmpty
              ? 'No notifications yet'
              : 'Nothing in ${group.label}',
          body: all.isEmpty
              ? 'New activity on your money, orders and chats shows up here.'
              : 'Try another category.',
          tone: tone,
        ),
      ];
    }

    final days = <String, List<NotificationEntry>>{};
    for (final e in stackNotifications(shown)) {
      days
          .putIfAbsent(notificationDayLabel(e.newest.createdAt, now), () => [])
          .add(e);
    }
    return [
      if (load == NotificationLoadState.failed)
        NotificationStaleBanner(
          ink: tone.lower.textPrimary,
          inkSecondary: tone.lowerSecondaryInk,
          onRetry: refreshCenter,
        ),
      for (final day in days.entries) ...[
        NotificationDayHeading(
          label: day.key,
          color: tone.lower.textPrimary,
          note: _newIn(day.key, day.value),
          noteColor: tone.lowerSecondaryInk,
        ),
        for (final e in day.value) _row(e, tone, feed, now),
      ],
    ];
  }

  static String? _newIn(String day, List<NotificationEntry> entries) {
    if (day != notificationDayOrder.first) return null;
    final count = entries.fold(0, (sum, e) => sum + e.unread);
    return count == 0 ? null : '$count new';
  }

  Widget _row(
    NotificationEntry entry,
    AzTwoTone tone,
    NotificationFeed feed,
    DateTime now,
  ) {
    final n = entry.newest;
    final friends = ref.watch(friendProvider);
    final friend = _friendOf(n, friends.friends);
    final face = _faceOf(n, friend, friends.pendingRequests, feed);
    final plan = NotificationSwipePlanner.planFor(
      n,
      canMuteChat: friend != null,
      chatMuted: friend?['muted'] == true,
    );
    final dark = tone.lower.isDark;
    final conversation = entry.conversation;
    if (entry.stacked && conversation != null) {
      return NotificationStackRow(
        key: ValueKey('notification-stack-$conversation'),
        entry: entry,
        plan: plan,
        expanded: _expanded.contains(conversation),
        face: face,
        ink: tone.lower.textPrimary,
        inkSecondary: tone.lowerSecondaryInk,
        ground: tone.lowerFill,
        dark: dark,
        now: now,
        openRow: _openRow,
        onToggle: () {
          AzamanHaptics.toggle();
          setState(() {
            if (!_expanded.remove(conversation)) _expanded.add(conversation);
          });
        },
        onOpen: NotificationSwipePlanner.opensSomething(n)
            ? () {
                _runner.markOlderRead(entry.items);
                openNotification(n);
              }
            : null,
        onAction: (a) => _runner.runAll(entry.items, a),
      );
    }
    final system =
        NotificationSwipePlanner.kindOf(n) == NotificationKind.system;
    final details = !NotificationSwipePlanner.opensSomething(n);
    final withUndo = NotificationSwipePlanner.offersUndo(n);
    final expanded = details && _readingNotice == n.id;
    void clear() {
      AzamanHaptics.warn();
      ref.read(_pendingClears.notifier).queue(n.id, () {
        if (mounted) say("Couldn't remove that. It is back in your list.");
      });
    }

    Widget action(String text, String button, VoidCallback run) => Material(
      color: tone.lowerFill,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: tone.lowerSecondaryInk),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: tone.lower.textPrimary,
                minimumSize: const Size(64, 48),
              ),
              onPressed: run,
              child: Text(button),
            ),
          ],
        ),
      ),
    );

    if (withUndo && ref.watch(_pendingClears).contains(n.id)) {
      return action(
        'Clearing notification...',
        'Undo',
        () => ref.read(_pendingClears.notifier).undo(n.id),
      );
    }
    final row = NotificationRow(
      expanded: expanded,
      key: ValueKey('notification-${n.id}'),
      notification: n,
      plan: plan,
      face: face,
      ink: tone.lower.textPrimary,
      inkSecondary: tone.lowerSecondaryInk,
      ground: tone.lowerFill,
      dark: dark,
      now: now,
      openRow: _openRow,
      onTap: () {
        if (!details) {
          openNotification(n);
          return;
        }
        AzamanHaptics.nav();
        if (!n.isRead) ref.read(notificationProvider.notifier).markAsRead(n.id);
        setState(() => _readingNotice = expanded ? null : n.id);
      },
      onAction: (a) {
        if (withUndo &&
            (a == NotificationSwipeAction.delete ||
                a == NotificationSwipeAction.dismiss)) {
          clear();
        } else {
          _runner.run(n, a);
        }
      },
    );
    if (!expanded) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (plan.end.contains(NotificationSwipeAction.delete) ||
            plan.end.contains(NotificationSwipeAction.dismiss))
          action(
            NotificationSwipePlanner.resolveOpen(n).resolution ==
                    NotificationActionResolution.unsupportedAction
                ? 'The linked action is unavailable.'
                : system
                ? 'System notice'
                : 'Notification',
            'Clear',
            clear,
          ),
      ],
    );
  }

  /// The friend whose chat [n] names, if the member has that chat (so a Mute
  /// really has something to mute).
  static Map<String, dynamic>? _friendOf(
    AppNotification n,
    List<Map<String, dynamic>> friends,
  ) {
    final id = NotificationSwipePlanner.chatId(n);
    if (id == null) return null;
    for (final f in friends) {
      if ((f['friendshipId'] ?? f['id'])?.toString() == id) return f;
    }
    return null;
  }

  static NotificationFace? _faceOf(
    AppNotification n,
    Map<String, dynamic>? friend,
    List<Map<String, dynamic>> requests,
    NotificationFeed feed,
  ) {
    NotificationFace? person(Object? who) {
      if (who is! Map) return null;
      final name = (who['displayName'] ?? who['username'])?.toString();
      final photo = who['profilePictureUrl']?.toString();
      return name == null && photo == null
          ? null
          : (photoUrl: photo, name: name);
    }

    if (friend != null) return person(friend['friend'] ?? friend);
    switch (NotificationSwipePlanner.kindOf(n)) {
      case NotificationKind.order:
      case NotificationKind.orderCancelled:
        return feed.stores[n.actionPayload?['orderId']?.toString()];
      case NotificationKind.friendRequest:
        final id = NotificationSwipePlanner.chatId(n);
        for (final r in requests) {
          if (id != null && FriendProvider.requestIdOf(r) == id) {
            return person(r['requester'] ?? r['sender']);
          }
        }
        return null;
      default:
        return null;
    }
  }
}

/// Said under "Needs you" when one of the lists behind it could not be read.
class _Unchecked extends StatelessWidget {
  const _Unchecked({
    required this.ink,
    required this.soft,
    required this.some,
    required this.onRetry,
  });

  final Color ink;
  final Color soft;

  /// Something did come back, so only the rest is unknown.
  final bool some;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              some
                  ? "Couldn't check everything. There may be more."
                  : "Couldn't check what is waiting for you.",
              style: TextStyle(
                color: soft,
                fontSize: 14,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Check again',
            excludeSemantics: true,
            child: ScaleTap(
              key: const ValueKey('notification-feed-retry'),
              onTap: onRetry,
              child: Container(
                color: Colors.transparent,
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                child: Text(
                  'Check again',
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The way into the business's own notifications, which have their own list.
class _BusinessCard extends StatelessWidget {
  const _BusinessCard({
    required this.tone,
    required this.unread,
    required this.onTap,
  });

  final AzTwoTone tone;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final status = unread > 0
        ? '$unread unread notification${unread == 1 ? '' : 's'}'
        : 'New orders and business alerts are kept here';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Semantics(
        button: true,
        label: 'Business notifications. $status',
        excludeSemantics: true,
        child: ScaleTap(
          key: const ValueKey('notification-business'),
          onTap: onTap,
          scaleDown: 0.985,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(48),
              ),
            ),
            child: Row(
              children: [
                NotificationPicture(
                  icon: HugeIconsStroke.store01,
                  color: NotificationKind.order.color,
                  ground: tone.lowerCard,
                  dark: tone.lower.isDark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Business notifications',
                        style: TextStyle(
                          color: ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        status,
                        style: TextStyle(
                          color: tone.lowerSecondaryInk,
                          fontSize: 13.8,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 20,
                  color: tone.lowerSecondaryInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// The backend soft dismissal is permanent. Keep the undo interval in the
// session rather than the panel so closing the panel cannot lose the intent.
// A session change disposes all timers before another user's list is touched.
final _pendingClears = StateNotifierProvider<_PendingClears, Set<String>>((
  ref,
) {
  ref.watch(
    authProvider.select(
      (a) => (a.user?.id, a.sessionUnconfirmed, a.user?.token.isNotEmpty),
    ),
  );
  return _PendingClears(ref);
});

class _PendingClears extends StateNotifier<Set<String>> {
  _PendingClears(this.ref) : super(const {});
  final Ref ref;
  final Map<String, Timer> _timers = {};

  void queue(String id, VoidCallback onFailure) {
    if (_timers.containsKey(id)) return;
    final owner = ref.read(authProvider).user?.id;
    _timers[id] = Timer(const Duration(seconds: 5), () async {
      _timers.remove(id);
      state = {...state}..remove(id);
      final auth = ref.read(authProvider);
      if (auth.user?.id != owner || auth.sessionUnconfirmed) return;
      final ok = await ref
          .read(notificationProvider.notifier)
          .deleteNotification(id);
      if (mounted && !ok) onFailure();
    });
    state = {...state, id};
  }

  void undo(String id) {
    _timers.remove(id)?.cancel();
    state = {...state}..remove(id);
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    super.dispose();
  }
}
