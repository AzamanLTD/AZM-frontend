// =============================================================================
// NOTIFICATION CENTER — the full page.
//
// Upper tone: what needs the member, as tickets whose buttons really work,
// and the filters. Lower tone: what is happening now, then the list by day.
// Everything on it is the shared [NotificationCenter], the same one the bell
// panel shows; this file is only the page's frame and how it opens things.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show handleNotificationTap;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/notifications/notification_center.dart';
import 'package:azaman/screens/notifications/notification_chips.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class NotificationHubScreen extends ConsumerStatefulWidget {
  const NotificationHubScreen({super.key});

  @override
  ConsumerState<NotificationHubScreen> createState() =>
      _NotificationHubScreenState();
}

class _NotificationHubScreenState extends ConsumerState<NotificationHubScreen>
    with NotificationCenter {
  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final upper = centerUpper(context, tone);
    final lower = centerLower(context, tone);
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
      onRefresh: refreshCenter,
      actions: [
        if (ref.watch(unreadCountProvider) > 0)
          NotificationHeaderButton(
            key: const ValueKey('notifications-mark-all'),
            icon: HugeIconsStroke.tickDouble02,
            label: 'Mark all read',
            onTap: markingAllRead ? null : markAllRead,
          ),
        NotificationHeaderButton(
          key: const ValueKey('notifications-settings'),
          icon: HugeIconsStroke.settings02,
          label: 'Notification settings',
          onTap: () => openRoute(AzRoutes.notificationPreferences),
        ),
      ],
      upper: (_, _) => upper,
      lower: (_, _) => lower,
    );
  }

  // ── How this surface opens and says things ───────────────────────────────

  @override
  void say(String text) {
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

  @override
  void openNotification(AppNotification n) {
    AzamanHaptics.nav();
    ref.read(notificationProvider.notifier).markAsRead(n.id);
    _navigateFromNotification(context, n);
  }

  /// A ticket, a card or the settings open over the page, so going back
  /// returns to what is left to do.
  @override
  void openRoute(String route) => GoRouter.of(context).push(route);

  @override
  void openStoreOrder(String orderId) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ShopOrderScreen(orderId: orderId)),
  );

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
        say("This notification's action isn't available yet.");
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
