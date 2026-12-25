/// Runs a swipe button's action for the Notification Center, the same way
/// whichever surface (the Home panel or the full screen) the row is on.
///
/// Every outcome is told from what the server said: a notification is only
/// reported removed when the server removed it, a request only declined when
/// the server declined it, a chat only muted when the server muted it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/notification_swipe_provider.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';

class NotificationActionRunner {
  NotificationActionRunner({
    required this.ref,
    required this.open,
    required this.say,
  });

  final WidgetRef ref;

  /// Opens what the notification is about (marks it read, closes the
  /// surface, goes to the screen).
  final void Function(AppNotification n) open;

  /// Shows a short message.
  final void Function(String text) say;

  Future<void> run(AppNotification n, NotificationSwipeAction a) async {
    switch (a) {
      case NotificationSwipeAction.pay:
      case NotificationSwipeAction.payBill:
      case NotificationSwipeAction.track:
      case NotificationSwipeAction.reply:
      case NotificationSwipeAction.open:
      case NotificationSwipeAction.review:
        open(n);
      case NotificationSwipeAction.markRead:
        AzamanHaptics.toggle();
        ref.read(notificationProvider.notifier).markAsRead(n.id);
      case NotificationSwipeAction.dismiss:
      case NotificationSwipeAction.delete:
        await _remove(n);
      case NotificationSwipeAction.decline:
        await _decline(n);
      case NotificationSwipeAction.mute:
      case NotificationSwipeAction.unmute:
        await _setMuted(n, a == NotificationSwipeAction.mute);
    }
  }

  /// Removes the notification on the server (a soft dismissal). The list
  /// drops the row at once and puts it back if the server refuses; the
  /// message is only ever about what the server said.
  Future<void> _remove(AppNotification n) async {
    AzamanHaptics.warn();
    final ok = await ref
        .read(notificationProvider.notifier)
        .deleteNotification(n.id);
    say(ok ? 'Cleared' : "Couldn't remove that. It is back in your list.");
  }

  /// Runs [a] for several messages from one chat, newest first.
  Future<void> runAll(
    List<AppNotification> items,
    NotificationSwipeAction a,
  ) async {
    switch (a) {
      case NotificationSwipeAction.dismiss:
      case NotificationSwipeAction.delete:
        AzamanHaptics.warn();
        final notifier = ref.read(notificationProvider.notifier);
        final answers = await Future.wait([
          for (final n in items) notifier.deleteNotification(n.id),
        ]);
        final kept = answers.where((ok) => !ok).length;
        say(
          kept == 0
              ? 'Cleared'
              : "Couldn't remove $kept of ${items.length}. "
                    '${kept == 1 ? 'It is' : 'They are'} back in your list.',
        );
      case NotificationSwipeAction.markRead:
        for (final n in items.where((n) => !n.isRead)) {
          await run(n, a);
        }
      default:
        if (a.opens) markOlderRead(items);
        await run(items.first, a);
    }
  }

  /// Opening a chat shows every message in it, so the ones under the newest
  /// are read too.
  void markOlderRead(List<AppNotification> items) {
    final notifier = ref.read(notificationProvider.notifier);
    for (final n in items.skip(1)) {
      if (!n.isRead) notifier.markAsRead(n.id);
    }
  }

  Future<void> _decline(AppNotification n) async {
    final id = NotificationSwipePlanner.transferId(n);
    if (id == null || !await askForMoney(ref.context)) return;
    AzamanHaptics.confirm();
    try {
      await ref.read(declineTransferProvider)(id);
    } catch (_) {
      say("Couldn't decline that request. Nothing changed.");
      return;
    }
    // The server said yes. The notification has done its job.
    await ref.read(notificationProvider.notifier).deleteNotification(n.id);
    say('Request declined');
  }

  Future<void> _setMuted(AppNotification n, bool muted) async {
    final id = NotificationSwipePlanner.chatId(n);
    if (id == null) return;
    AzamanHaptics.toggle();
    try {
      await ref.read(friendProvider).setChatPreference(id, muted: muted);
      say(muted ? 'Chat muted' : 'Chat unmuted');
    } catch (_) {
      say("Couldn't change that. Try again.");
    }
  }
}
