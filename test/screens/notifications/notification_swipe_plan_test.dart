// Each notification offers only the swipe buttons that really exist for it:
// open actions only when the payload resolves to a screen, Decline only with
// a transfer id, Mute only for a chat that can be muted, and the long-swipe
// button on the left is always a harmless one.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';

AppNotification _n(
  NotificationCategory category, {
  Map<String, dynamic>? payload,
  bool isRead = false,
}) => AppNotification(
  id: 'x',
  title: 't',
  body: 'b',
  category: category,
  actionPayload: payload,
  createdAt: DateTime(2026, 12, 16),
  isRead: isRead,
);

void main() {
  const planner = NotificationSwipePlanner.planFor;

  test('a payment request opens for review and can be dismissed', () {
    final plan = planner(
      _n(
        NotificationCategory.money,
        payload: {
          'route': '/payment-requests',
          'action': 'OPEN_PAYMENT_REQUESTS',
          'requestId': 'r1',
        },
      ),
    );
    expect(plan.start, NotificationSwipeAction.pay);
    expect(plan.start!.label, 'Review');
    expect(plan.end, [NotificationSwipeAction.dismiss]);
  });

  test('Decline appears only when the server sent a transfer id', () {
    final withId = planner(
      _n(
        NotificationCategory.money,
        payload: {
          'action': 'OPEN_FRIEND_TRANSFER_REQUEST',
          'friendshipId': 'f1',
          'transferId': 't1',
        },
      ),
    );
    expect(withId.start, NotificationSwipeAction.pay);
    expect(withId.end, [
      NotificationSwipeAction.decline,
      NotificationSwipeAction.dismiss,
    ]);
    final without = planner(
      _n(
        NotificationCategory.money,
        payload: {'action': 'OPEN_FRIEND_TRANSFER_REQUEST'},
      ),
    );
    expect(without.end, [NotificationSwipeAction.dismiss]);
  });

  test('unrelated, malformed and settled transfers cannot be declined', () {
    for (final payload in [
      {'action': 'OPEN_PAYMENT_REQUESTS', 'transferId': 'x'},
      {'action': 'OPEN_FRIEND_TRANSFER_REQUEST', 'transferId': ' '},
      {'action': 'OPEN_FRIEND_TRANSFER_REQUEST', 'transferId': 'a/b'},
      {
        'action': 'OPEN_FRIEND_TRANSFER_REQUEST',
        'transferId': 'x',
        'status': 'DECLINED',
      },
    ]) {
      final n = _n(NotificationCategory.money, payload: payload);
      expect(NotificationSwipePlanner.transferId(n), isNull);
      expect(planner(n).end, [NotificationSwipeAction.dismiss]);
    }
  });

  test('the long swipe on the left is never Decline', () {
    final plan = planner(
      _n(
        NotificationCategory.money,
        payload: {'action': 'OPEN_FRIEND_TRANSFER_REQUEST', 'transferId': 't'},
      ),
    );
    expect(plan.end.last, isNot(NotificationSwipeAction.decline));
  });

  test('a bill opens the bills hub', () {
    final plan = planner(
      _n(NotificationCategory.money, payload: {'route': '/bills'}),
    );
    expect(
      NotificationSwipePlanner.kindOf(
        _n(NotificationCategory.money, payload: {'route': '/bills'}),
      ),
      NotificationKind.bill,
    );
    expect(plan.start, NotificationSwipeAction.payBill);
    expect(plan.start!.label, 'View bill');
  });

  test('an order tracks only when it names an order', () {
    final tracked = planner(
      _n(
        NotificationCategory.money,
        payload: {'action': 'OPEN_ORDER', 'orderId': 'o1'},
      ),
    );
    expect(tracked.start, NotificationSwipeAction.track);
    expect(tracked.end, [NotificationSwipeAction.dismiss]);
    final noId = planner(
      _n(NotificationCategory.money, payload: {'action': 'OPEN_ORDER'}),
    );
    expect(noId.start, isNull);
  });

  test('a chat replies and mutes only when the chat can be muted', () {
    final payload = {'action': 'OPEN_CHAT', 'conversationId': 'c1'};
    final n = _n(NotificationCategory.chat, payload: payload);
    expect(planner(n, canMuteChat: true).start, NotificationSwipeAction.reply);
    expect(planner(n, canMuteChat: true).end, [
      NotificationSwipeAction.mute,
      NotificationSwipeAction.dismiss,
    ]);
    expect(
      planner(n, canMuteChat: true, chatMuted: true).end.first,
      NotificationSwipeAction.unmute,
    );
    expect(planner(n).end, [NotificationSwipeAction.dismiss]);
    final noId = _n(
      NotificationCategory.chat,
      payload: {'action': 'OPEN_CHAT'},
    );
    expect(planner(noId, canMuteChat: true).end, [
      NotificationSwipeAction.dismiss,
    ]);
  });

  test('a susu turn opens the susu and can be dismissed', () {
    final plan = planner(
      _n(
        NotificationCategory.money,
        payload: {'action': 'OPEN_SUSU', 'susuId': 's1'},
      ),
    );
    expect(plan.start, NotificationSwipeAction.open);
    expect(plan.end, [NotificationSwipeAction.dismiss]);
  });

  test('a security alert is reviewed, never swiped away', () {
    final plan = planner(_n(NotificationCategory.securityAccount));
    expect(plan.start, NotificationSwipeAction.review);
    expect(plan.end, isEmpty);
  });

  test('a plain notice marks read on the right and deletes on the left', () {
    final plan = planner(_n(NotificationCategory.system));
    expect(plan.start, NotificationSwipeAction.markRead);
    expect(plan.end, [NotificationSwipeAction.delete]);
    final read = planner(_n(NotificationCategory.system, isRead: true));
    expect(read.start, isNull);
  });

  test('an action the app does not support offers nothing to open', () {
    final plan = planner(
      _n(NotificationCategory.money, payload: {'action': 'OPEN_NOTHING_REAL'}),
    );
    expect(plan.all.where((a) => a.opens), isEmpty);
  });

  test('an order or booking the server let go of is read, then deleted', () {
    for (final action in [
      'ORDER_EXPIRED',
      'ORDER_CANCELLED',
      'BOOKING_RELEASED',
    ]) {
      final n = _n(
        NotificationCategory.money,
        payload: {'action': action, 'orderId': 'o1'},
      );
      expect(
        NotificationSwipePlanner.kindOf(n),
        NotificationKind.orderCancelled,
      );
      final plan = planner(n);
      // Nothing is left to track or pay, so there is no Track or Pay button.
      expect(plan.start, NotificationSwipeAction.markRead);
      expect(plan.end, [NotificationSwipeAction.delete]);
      expect(plan.all, isNot(contains(NotificationSwipeAction.track)));
      expect(plan.all, isNot(contains(NotificationSwipeAction.pay)));
    }
    // Once read there is no Mark read either.
    final read = planner(
      _n(
        NotificationCategory.money,
        payload: {'action': 'ORDER_EXPIRED'},
        isRead: true,
      ),
    );
    expect(read.start, isNull);
  });
}
