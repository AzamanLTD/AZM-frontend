/// The filters of the Notification Center, and how several messages from one
/// chat are put together. One set of rules for the bell panel and the full
/// page, so a notification is never filed differently in the two.
///
/// Pure: no widgets, no providers.
library;

import 'package:flutter/foundation.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';

/// The chips, in the order they are shown. [business] is not a list of
/// notifications: it is the way into the business's own ones, and only a
/// member with a business sees it.
enum NotificationGroup {
  all('All'),
  orders('Orders'),
  money('Money'),
  people('People'),
  security('Security'),
  updates('Updates'),
  business('Business');

  const NotificationGroup(this.label);
  final String label;

  bool has(AppNotification n) =>
      this == NotificationGroup.all || notificationGroupOf(n) == this;
}

/// Which chip [n] is filed under.
///
/// What the notification opens comes first (an order is an order, whoever
/// filed it), then the category the server gave it. Title words are read only
/// for old `general` notifications, which were sent before categories existed;
/// they can never re-file one that has a category.
NotificationGroup notificationGroupOf(AppNotification n) {
  switch (NotificationSwipePlanner.kindOf(n)) {
    case NotificationKind.order:
    case NotificationKind.orderCancelled:
    case NotificationKind.trip:
      return NotificationGroup.orders;
    case NotificationKind.paymentRequest:
    case NotificationKind.bill:
    case NotificationKind.susu:
      return NotificationGroup.money;
    case NotificationKind.chat:
    case NotificationKind.friendRequest:
      return NotificationGroup.people;
    case NotificationKind.security:
      return NotificationGroup.security;
    case NotificationKind.money:
    case NotificationKind.social:
    case NotificationKind.system:
      break;
  }
  switch (n.category) {
    case NotificationCategory.money:
      return NotificationGroup.money;
    case NotificationCategory.social:
    case NotificationCategory.chat:
      return NotificationGroup.people;
    case NotificationCategory.securityAccount:
      return NotificationGroup.security;
    case NotificationCategory.system:
    case NotificationCategory.adminSystem:
    case NotificationCategory.vendorPriority:
      return NotificationGroup.updates;
    case NotificationCategory.general:
      final title = n.title.toLowerCase();
      return _moneyWords.any(title.contains)
          ? NotificationGroup.money
          : NotificationGroup.updates;
  }
}

const List<String> _moneyWords = [
  'deposit',
  'withdraw',
  'transfer',
  'payment',
  'vault',
  'susu',
  'route',
  'auction',
  'escrow',
  'invoice',
];

/// One line of the list: a notification, or several messages from one chat.
@immutable
class NotificationEntry {
  const NotificationEntry(this.items, {this.conversation});

  /// Newest first, never empty.
  final List<AppNotification> items;

  /// The chat the messages are from; null for a single notification.
  final String? conversation;

  AppNotification get newest => items.first;
  bool get stacked => items.length > 1;
  int get unread => items.where((n) => !n.isRead).length;
}

/// Puts messages from the same chat together, in the place of the newest one.
/// Everything else stays a line of its own, in the order given (newest first).
List<NotificationEntry> stackNotifications(List<AppNotification> sorted) {
  final order = <Object>[];
  final byKey = <Object, List<AppNotification>>{};
  for (final n in sorted) {
    final Object key = NotificationSwipePlanner.conversationKey(n) ?? n;
    final list = byKey.putIfAbsent(key, () {
      order.add(key);
      return [];
    });
    list.add(n);
  }
  return [
    for (final key in order)
      NotificationEntry(byKey[key]!, conversation: key is String ? key : null),
  ];
}
