// =============================================================================
// BUSINESS NOTIFICATIONS SCREEN — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Owner-facing notification feed with pull-to-refresh, infinite scroll and a
// mark-all-read action. The canonical business unread-count provider drives
// realtime refreshes so this screen does not replace the app-level socket
// listener when it is mounted.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/business_notice_pages.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/biz_notification_card.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class BusinessNotificationsScreen extends ConsumerStatefulWidget {
  const BusinessNotificationsScreen({super.key});

  @override
  ConsumerState<BusinessNotificationsScreen> createState() =>
      _BusinessNotificationsScreenState();
}

class _BusinessNotificationsScreenState
    extends ConsumerState<BusinessNotificationsScreen> {
  BusinessService get _service => ref.read(businessServiceProvider);
  final _scrollCtrl = ScrollController();

  final List<BizNotification> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _moreFailed = false;
  bool _markingAll = false;

  /// Why the list did not come, while there is nothing to show.
  String? _problem;
  bool _hasMore = false;
  bool _listenForUnreadChanges = false;
  String? _cursor;
  int _refreshGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _refreshGeneration++;
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 300 &&
        !_moreFailed) {
      _loadMore();
    }
  }

  void _replaceFeed(BizNotificationFeed feed) {
    final seen = <String>{};
    _items
      ..clear()
      ..addAll(
        feed.notifications.where((notification) => seen.add(notification.id)),
      );
    _hasMore = feed.hasMore;
    _cursor = feed.nextCursor;
    _moreFailed = false;
    _problem = null;
  }

  void _appendUnique(List<BizNotification> notifications) {
    final seen = _items.map((notification) => notification.id).toSet();
    _items.addAll(
      notifications.where((notification) => seen.add(notification.id)),
    );
  }

  Future<void> _load() async {
    final generation = ++_refreshGeneration;
    try {
      final feed = await _service.getNotifications();
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        _replaceFeed(feed);
        _loading = false;
      });
      _listenForUnreadChanges = true;
      ref.read(bizUnreadCountProvider.notifier).state = feed.unreadCount;
    } catch (e) {
      if (mounted && generation == _refreshGeneration) {
        setState(() {
          _loading = false;
          _problem = plainError(e);
        });
      }
    }
  }

  void _tryAgain() {
    setState(() {
      _loading = true;
      _problem = null;
    });
    _load();
  }

  /// [asked] when the person pulled the list down: they are told when it did
  /// not work. A quiet read that fails leaves the list as it was.
  Future<void> _refresh({bool asked = false}) async {
    final generation = ++_refreshGeneration;
    try {
      final feed = await _service.getNotifications();
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        _replaceFeed(feed);
        _loading = false;
      });
      ref.read(bizUnreadCountProvider.notifier).state = feed.unreadCount;
    } catch (e) {
      if (asked && mounted && generation == _refreshGeneration) {
        say(context, plainError(e), problem: true);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _cursor == null) return;
    final generation = _refreshGeneration;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final feed = await _service.getNotifications(cursor: _cursor);
      if (!mounted) return;
      if (generation != _refreshGeneration) {
        setState(() => _loadingMore = false);
        return;
      }
      setState(() {
        _appendUnique(feed.notifications);
        _hasMore = feed.hasMore;
        _cursor = feed.nextCursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _moreFailed = generation == _refreshGeneration;
        });
      }
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll || _items.every((n) => n.isRead)) return;
    _markingAll = true;
    try {
      await _service.markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _items.length; i++) {
          _items[i] = _items[i].asRead;
        }
      });
      ref.read(bizUnreadCountProvider.notifier).state = 0;
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    } finally {
      _markingAll = false;
    }
  }

  /// The page a notice is about, or null when it names none.
  String? _pageOf(BizNotification n) => n.type == 'PAYMENT_TO_CHECK'
      ? NotificationActionDispatcher.paymentToCheck(n.metadata)
      : ownerNoticePage(
          n.type,
          n.metadata,
          business: n.businessId ?? ref.read(myBusinessProvider).profile?.id,
        );

  Future<void> _onTap(BizNotification n) async {
    final page = _pageOf(n);
    if (page != null) {
      AzamanHaptics.nav();
      unawaited(context.push(page));
    }
    if (n.isRead) return;
    try {
      await _service.markNotificationRead(n.id);
    } catch (_) {
      // It stays unread here, as it does on the server.
      return;
    }
    final at = _items.indexWhere((x) => x.id == n.id);
    if (at == -1 || !mounted || _items[at].isRead) return;
    setState(() => _items[at] = _items[at].asRead);
    final count = ref.read(bizUnreadCountProvider);
    ref.read(bizUnreadCountProvider.notifier).state = count > 0 ? count - 1 : 0;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(bizUnreadCountProvider, (previous, next) {
      if (!_listenForUnreadChanges || !mounted) return;
      final previousCount = previous ?? 0;
      if (next > previousCount) {
        _refresh();
      }
    });

    return AzTwoTonePage(
      title: 'Business notices',
      doodles: DoodlePage.marketplace,
      actions: [
        AzFrameIconButton(
          icon: HugeIconsStroke.tickDouble02,
          label: 'Mark all read',
          onTap: _markAllRead,
        ),
      ],
      body: _loading
          ? const SkeletonList(itemHeight: 64, count: 6)
          : _problem != null && _items.isEmpty
          ? AzamanEmptyState(
              icon: HugeIconsStroke.wifiDisconnected01,
              title: 'Your notices did not come',
              subtitle: _problem,
              actionLabel: 'Try again',
              onAction: _tryAgain,
            )
          : _items.isEmpty
          ? const AzamanEmptyState(
              icon: HugeIconsStroke.notification01,
              title: 'No notices yet',
              subtitle:
                  'New orders, bookings, payments and what your people ask '
                  'for come here.',
            )
          : AzPullToRefresh(
              onRefresh: () => _refresh(asked: true),
              child: ListView.separated(
                controller: _scrollCtrl,
                padding: const EdgeInsets.all(16),
                itemCount: _items.length + (_hasMore ? 1 : 0),
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  if (i >= _items.length && _moreFailed) {
                    return AzamanEmptyState(
                      compact: true,
                      icon: HugeIconsStroke.wifiDisconnected01,
                      title: 'The rest did not come',
                      actionLabel: 'Try again',
                      onAction: _loadMore,
                    );
                  }
                  if (i >= _items.length) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: AzTurning(size: 22),
                      ),
                    );
                  }
                  return BizNotificationCard(
                    notification: _items[i],
                    onTap: () => _onTap(_items[i]),
                  );
                },
              ),
            ),
    );
  }
}
