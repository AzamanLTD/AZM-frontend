/// What a notification is about, and which swipe buttons it really has.
///
/// Pure: no widgets, no providers. The Notification Center asks this for a
/// row's kind (which picks the badge) and its swipe plan (which picks the
/// buttons), then wires each action to the code that does it. An action only
/// appears here when something real stands behind it:
///
///   * open actions exist only when [NotificationActionDispatcher] resolves
///     the payload to a screen, so a button never opens nothing;
///   * Decline needs the transfer id the server sent;
///   * Mute needs the chat's id and a chat that is in the member's list;
///   * Dismiss and Delete are the server's own soft dismissal;
///   * Mark read is the server's read flag.
///
/// There is no snooze or remind-later on the server yet, so no row offers
/// one.
library;

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';

/// What a notification is about. It picks the badge and the swipe buttons.
enum NotificationKind {
  paymentRequest,
  bill,
  order,
  orderCancelled,
  chat,
  susu,
  friendRequest,
  security,
  money,
  social,
  trip,
  system,
}

/// One thing a swipe button can do.
enum NotificationSwipeAction {
  pay,
  payBill,
  decline,
  track,
  reply,
  mute,
  unmute,
  open,
  review,
  markRead,
  dismiss,
  delete,
}

extension NotificationSwipeActionLook on NotificationSwipeAction {
  String get label => switch (this) {
    NotificationSwipeAction.pay => 'Review',
    NotificationSwipeAction.payBill => 'View bill',
    NotificationSwipeAction.decline => 'Decline',
    NotificationSwipeAction.track => 'Track',
    NotificationSwipeAction.reply => 'Reply',
    NotificationSwipeAction.mute => 'Mute',
    NotificationSwipeAction.unmute => 'Unmute',
    NotificationSwipeAction.open => 'Open',
    NotificationSwipeAction.review => 'Review',
    NotificationSwipeAction.markRead => 'Mark read',
    NotificationSwipeAction.dismiss => 'Clear',
    NotificationSwipeAction.delete => 'Clear',
  };

  /// The same Hugeicons the chat list's swipe row uses (solid, 22dp).
  IconData get icon => switch (this) {
    NotificationSwipeAction.pay => HugeIconsSolid.moneySend01,
    NotificationSwipeAction.payBill => HugeIconsSolid.invoice01,
    NotificationSwipeAction.decline => HugeIconsSolid.cancel01,
    NotificationSwipeAction.track => HugeIconsSolid.location01,
    NotificationSwipeAction.reply => HugeIconsSolid.message01,
    NotificationSwipeAction.mute => HugeIconsSolid.notificationOff01,
    NotificationSwipeAction.unmute => HugeIconsSolid.notification01,
    NotificationSwipeAction.open => HugeIconsSolid.arrowUpRight01,
    NotificationSwipeAction.review => HugeIconsSolid.shield01,
    NotificationSwipeAction.markRead => HugeIconsSolid.checkmarkCircle01,
    NotificationSwipeAction.dismiss => HugeIconsSolid.cancel01,
    NotificationSwipeAction.delete => HugeIconsSolid.delete02,
  };

  /// True for the actions that open another screen.
  bool get opens => switch (this) {
    NotificationSwipeAction.pay ||
    NotificationSwipeAction.payBill ||
    NotificationSwipeAction.track ||
    NotificationSwipeAction.reply ||
    NotificationSwipeAction.open ||
    NotificationSwipeAction.review => true,
    _ => false,
  };
}

/// The buttons behind one row: [start] on a right swipe, [end] on a left
/// swipe (the last one runs on a long swipe, so it is always the harmless
/// one: Clear or Mute, never Decline).
class NotificationSwipePlan {
  const NotificationSwipePlan({this.start, this.end = const []});

  final NotificationSwipeAction? start;
  final List<NotificationSwipeAction> end;

  List<NotificationSwipeAction> get all => [?start, ...end];
}

abstract final class NotificationSwipePlanner {
  /// The kind of [n], from its payload first and its category second.
  static NotificationKind kindOf(AppNotification n) {
    final p = n.actionPayload;
    final action = p?['action']?.toString();
    final route = p?['route']?.toString() ?? '';
    switch (action) {
      case 'OPEN_PAYMENT_REQUESTS':
      case 'OPEN_FRIEND_TRANSFER_REQUEST':
        return NotificationKind.paymentRequest;
      case 'ORDER_EXPIRED':
      case 'ORDER_CANCELLED':
      case 'BOOKING_RELEASED':
        return NotificationKind.orderCancelled;
      case 'OPEN_ORDER':
        return NotificationKind.order;
      case 'OPEN_SUSU':
      case 'OPEN_SUSU_INVITE':
      case 'OPEN_DEPOSIT_FOR_SUSU':
        return NotificationKind.susu;
      case 'OPEN_FRIEND_REQUEST':
        return NotificationKind.friendRequest;
      case 'OPEN_CHAT':
      case 'OPEN_FRIEND_CHAT':
      case 'FRIEND_CHAT':
      case 'GROUP_CHAT':
        return NotificationKind.chat;
      case 'OPEN_GROUP':
        // A message in a group is a chat; being added to one is people news.
        return n.category == NotificationCategory.chat
            ? NotificationKind.chat
            : NotificationKind.social;
      case 'OPEN_TRANSIT_TRIPS':
        return NotificationKind.trip;
    }
    if (action != null && action.startsWith('TRANSIT_')) {
      return NotificationKind.trip;
    }
    if (route == '/bills' || route.startsWith('/bills/')) {
      return NotificationKind.bill;
    }
    return switch (n.category) {
      NotificationCategory.securityAccount => NotificationKind.security,
      NotificationCategory.chat => NotificationKind.chat,
      NotificationCategory.social => NotificationKind.social,
      NotificationCategory.money => NotificationKind.money,
      _ => NotificationKind.system,
    };
  }

  /// Where a tap or an open button on [n] goes. It is the dispatcher's answer,
  /// plus one rule of its own: a security alert has no payload today, so
  /// Review opens the account activity list, where sign-ins and changes are
  /// listed.
  static NotificationAction resolveOpen(AppNotification n) {
    final action = NotificationActionDispatcher.resolve(n.actionPayload);
    if (action.resolution == NotificationActionResolution.informational &&
        kindOf(n) == NotificationKind.security) {
      return const NotificationAction.navigable(AzRoutes.accountActivity);
    }
    return action;
  }

  /// True when a tap or swipe on [n] can open something real.
  static bool opensSomething(AppNotification n) {
    final r = resolveOpen(n).resolution;
    return r == NotificationActionResolution.navigable ||
        r == NotificationActionResolution.delegated;
  }

  /// System announcements can arrive with a social or payment action.
  /// The payload may name a destination this app version cannot open.
  static bool offersUndo(AppNotification n) =>
      kindOf(n) == NotificationKind.system ||
      kindOf(n) == NotificationKind.security ||
      n.category == NotificationCategory.system ||
      n.category == NotificationCategory.adminSystem ||
      !opensSomething(n);

  /// The chat id in the payload a Mute would apply to, or null.
  static String? chatId(AppNotification n) {
    final p = n.actionPayload;
    final id = p?['conversationId'] ?? p?['friendshipId'] ?? p?['roomId'];
    final s = id?.toString();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// The conversation a message belongs to, so that several messages from one
  /// chat are shown together. Null for anything that is not a message, and
  /// for a message whose payload does not say which chat it is from.
  static String? conversationKey(AppNotification n) {
    if (kindOf(n) != NotificationKind.chat) return null;
    final group = n.actionPayload?['groupId']?.toString();
    if (group != null && group.isNotEmpty) return 'group:$group';
    final chat = chatId(n);
    return chat == null ? null : 'chat:$chat';
  }

  /// The transfer id a Decline would apply to, or null.
  static String? transferId(AppNotification n) {
    final payload = n.actionPayload;
    if (payload?['action'] != 'OPEN_FRIEND_TRANSFER_REQUEST') return null;
    final id = payload?['transferId'];
    final status = payload?['status'];
    if (status != null && status != 'PENDING') return null;
    return id is String && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ? id : null;
  }

  /// The plan for [n]. [canMuteChat] says whether the chat named in the
  /// payload is in the member's list (muting a chat that is not there would
  /// do nothing, so the button is not offered).
  static NotificationSwipePlan planFor(
    AppNotification n, {
    bool canMuteChat = false,
    bool chatMuted = false,
  }) {
    final kind = kindOf(n);
    final opens = opensSomething(n);
    switch (kind) {
      case NotificationKind.paymentRequest:
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.pay : null,
          end: [
            if (transferId(n) != null) NotificationSwipeAction.decline,
            NotificationSwipeAction.dismiss,
          ],
        );
      case NotificationKind.bill:
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.payBill : null,
          end: const [NotificationSwipeAction.dismiss],
        );
      case NotificationKind.order:
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.track : null,
          end: const [NotificationSwipeAction.dismiss],
        );
      case NotificationKind.chat:
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.reply : null,
          end: [
            if (canMuteChat && chatId(n) != null)
              chatMuted
                  ? NotificationSwipeAction.unmute
                  : NotificationSwipeAction.mute,
            NotificationSwipeAction.dismiss,
          ],
        );
      case NotificationKind.susu:
      case NotificationKind.friendRequest:
      case NotificationKind.trip:
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.open : null,
          end: const [NotificationSwipeAction.dismiss],
        );
      case NotificationKind.security:
        // New security alerts must be reviewed first. Clearing a read
        // alert never deletes the underlying account activity.
        return NotificationSwipePlan(
          start: opens ? NotificationSwipeAction.review : null,
          end: [if (n.isRead) NotificationSwipeAction.delete],
        );
      // An order or booking the server let go of because it was not paid in
      // time. There is nothing left to track or pay, so it is read, then
      // deleted; Open appears only when the payload really routes somewhere.
      case NotificationKind.orderCancelled:
      case NotificationKind.money:
      case NotificationKind.social:
      case NotificationKind.system:
        return NotificationSwipePlan(
          start: opens
              ? NotificationSwipeAction.open
              : (n.isRead ? null : NotificationSwipeAction.markRead),
          end: const [NotificationSwipeAction.delete],
        );
    }
  }
}
