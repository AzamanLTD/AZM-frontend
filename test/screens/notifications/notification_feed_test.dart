// What stands above the notification list is built only from what the server
// answered: tickets for what waits on the member, cards for what is under way.
// These tests hold the line between the two, and that nothing is invented when
// a figure, a step or a time is missing.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_groups.dart';
import 'package:azaman/screens/orders/order_tracking_screen.dart'
    show OrderTracking, orderTrackingProvider;
import 'package:azaman/storefront/providers/storefront_provider.dart';

final _now = DateTime(2026, 12, 24, 10);

Map<String, dynamic> _order(
  String id, {
  String status = 'PAID',
  String? stage,
  String fulfilment = 'DELIVERY',
  Map<String, dynamic> extra = const {},
}) => {
  'id': id,
  'status': status,
  'fulfilment': fulfilment,
  'shopStage': stage,
  'businessProfile': {
    'id': 'b1',
    'businessName': 'Corner Kitchen',
    'logoUrl': 'https://example.com/logo.png',
  },
  ...extra,
};

TransitBookingSummary _trip(
  String id, {
  String status = 'CONFIRMED',
  DateTime? at,
  String? payment,
  RideJourney? journey,
}) => TransitBookingSummary(
  id: id,
  bookingRef: 'R-$id',
  status: status,
  origin: 'Accra',
  destination: 'Kumasi',
  amountUsdc: 0,
  departureAt: at,
  operatorName: 'Coastline',
  payment: payment,
  journey: journey,
);

DineInTab _table(String id, {String status = 'OPEN', DateTime? opened}) =>
    DineInTab(
      id: id,
      status: status,
      openedAt: opened ?? _now.subtract(const Duration(hours: 1)),
      subtotal: 0,
      taxTotal: 0,
      tip: 0,
      grandTotal: 0,
      businessName: 'Corner Kitchen',
      tableLabel: '4',
      items: const [],
      currency: 'GHS',
    );

AppNotification _n(
  String id, {
  NotificationCategory category = NotificationCategory.general,
  Map<String, dynamic>? payload,
  String title = 'Title',
  bool read = false,
}) => AppNotification(
  id: id,
  title: title,
  body: 'Body',
  category: category,
  actionPayload: payload,
  createdAt: _now,
  isRead: read,
);

class _Auth extends AuthProvider {
  @override
  User? get user => User.fromJson({
    'id': 'me',
    'username': 'me',
    'email': 'me@example.com',
    'token': 'tok',
    'role': 'USER',
  });
}

class _Friends extends FriendProvider {
  _Friends(super.ref, {bool failed = false}) {
    pendingRequestsRead = !failed;
    pendingRequestsFailed = failed;
    pendingRequests = [
      {
        'id': 'fr1',
        'requester': {'id': 'u2', 'username': 'esi_m', 'displayName': 'Esi'},
      },
    ];
  }

  @override
  Future<void> fetchPendingRequests() async {}
  @override
  Future<void> fetchFriends() async {}
}

ProviderContainer _container({
  bool signedIn = true,
  bool sendLocked = false,
  bool ordersFail = false,
  bool friendsFail = false,
  List<Map<String, dynamic>> orders = const [],
  DateTime? arrival,
  void Function()? onAsks,
}) {
  final c = ProviderContainer(
    overrides: [
      if (signedIn) authProvider.overrideWith((ref) => _Auth()),
      friendProvider.overrideWith((ref) => _Friends(ref, failed: friendsFail)),
      notificationNowProvider.overrideWithValue(() => _now),
      launchEditionProvider.overrideWithValue(sendLocked),
      featureLockedProvider.overrideWith(
        (ref, f) => sendLocked && f == LaunchFeature.send,
      ),
      myStoreOrdersProvider.overrideWith((ref) async {
        if (ordersFail) throw Exception('no');
        return orders;
      }),
      orderTrackingProvider.overrideWith((ref, id) async {
        return arrival == null
            ? null
            : OrderTrackingFixture.arriving(id, arrival);
      }),
      myTransitBookingsProvider.overrideWith((ref) async => const []),
      myReservationsProvider.overrideWith((ref) async => const []),
      myDineInTabsProvider.overrideWith((ref) async => [_table('t1')]),
      notificationBillsProvider.overrideWith((ref) async => const []),
      moneyAsksProvider.overrideWith((ref) async {
        onAsks?.call();
        return const [
          MoneyAsk(
            id: 'pr1',
            name: 'Kofi',
            amount: '45.00',
            currency: 'GHS',
            transfer: false,
          ),
        ];
      }),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<NotificationFeed> _feed(ProviderContainer c) async {
  final sub = c.listen(notificationFeedProvider, (_, _) {});
  addTearDown(sub.close);
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return c.read(notificationFeedProvider);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('filing', () {
    test('what it opens decides, then the category, then old title words', () {
      expect(
        notificationGroupOf(
          _n(
            'a',
            category: NotificationCategory.money,
            payload: {'action': 'OPEN_ORDER', 'orderId': 'o1'},
          ),
        ),
        NotificationGroup.orders,
      );
      expect(
        notificationGroupOf(
          _n(
            'b',
            category: NotificationCategory.social,
            title: 'Deposit received',
          ),
        ),
        NotificationGroup.people,
      );
      expect(
        notificationGroupOf(_n('c', title: 'Deposit received')),
        NotificationGroup.money,
      );
      expect(notificationGroupOf(_n('d')), NotificationGroup.updates);
      expect(
        notificationGroupOf(
          _n('e', payload: {'action': 'TRANSIT_BOARDING', 'bookingId': 'x'}),
        ),
        NotificationGroup.orders,
      );
    });

    test('every notification is in exactly one group besides All', () {
      for (final category in NotificationCategory.values) {
        final n = _n('x', category: category);
        expect(NotificationGroup.all.has(n), isTrue);
        expect(
          NotificationGroup.values
              .where((g) => g != NotificationGroup.all && g.has(n))
              .length,
          1,
          reason: category.name,
        );
      }
    });

    test('messages from one chat stack; anything else stays on its own', () {
      Map<String, dynamic> chat(String id) => {
        'action': 'OPEN_CHAT',
        'friendshipId': id,
      };
      final entries = stackNotifications([
        _n('1', category: NotificationCategory.chat, payload: chat('f1')),
        _n('2', category: NotificationCategory.money),
        _n(
          '3',
          category: NotificationCategory.chat,
          payload: chat('f1'),
          read: true,
        ),
        _n('4', category: NotificationCategory.chat, payload: chat('f2')),
        // No chat is named, so there is nothing to stack it with.
        _n('5', category: NotificationCategory.chat),
        _n('6', category: NotificationCategory.chat),
      ]);
      expect(
        [for (final e in entries) e.items.map((n) => n.id).join('+')],
        ['1+3', '2', '4', '5', '6'],
      );
      expect(entries.first.stacked, isTrue);
      expect(entries.first.unread, 1);
    });
  });

  group('needs you', () {
    test('a friend request from the list or from the live event', () {
      final tickets = friendRequestTickets([
        {
          'id': 'fr1',
          'message': 'We met at the market',
          'requester': {'displayName': 'Esi Mensah'},
        },
        {
          'friendshipId': 'fr2',
          'sender': {'username': 'kwame'},
        },
        {'friendshipId': 'fr2'},
        {'requester': {}},
      ]);
      expect([for (final t in tickets) t.id], ['fr1', 'fr2']);
      expect(tickets[0].title, 'Esi Mensah wants to connect');
      expect(tickets[0].detail, '\u201CWe met at the market\u201D');
      expect(tickets[1].title, 'kwame wants to connect');
      expect(tickets[0].primary.verb, NeedsYouVerb.acceptFriend);
      expect(tickets[0].secondary!.verb, NeedsYouVerb.declineFriend);
    });

    test('a request for money keeps the amount exactly as it was sent', () {
      final ask = MoneyAsk.fromPaymentRequest({
        'id': 'pr1',
        'status': 'PENDING',
        'amount': '1250.50',
        'currency': 'GHS',
        'requesterDisplayName': 'Kofi',
      })!;
      final t = moneyAskTickets([ask]).single;
      expect(t.title, 'Kofi asked for ${ask.label}');
      expect(ask.label, contains('1,250.50'));
      expect(t.primary.verb, NeedsYouVerb.open);
      expect(t.secondary!.verb, NeedsYouVerb.declineRequest);
    });

    test('a request with no amount says money, never a zero', () {
      final ask = MoneyAsk.fromPaymentRequest({
        'id': 'pr2',
        'status': 'PENDING',
        'requesterDisplayName': 'Kofi',
      })!;
      final t = moneyAskTickets([ask]).single;
      expect(t.title, 'Kofi asked for money');
      expect(t.primary.label, 'Review request');
      expect(t.primary.verb, NeedsYouVerb.open);
    });

    test('only pending cedi transfers can prompt a review', () {
      const pending = {'id': 'x', 'status': 'PENDING'};
      const cedi = {...pending, 'currency': 'GHS'};
      const legacy = {...pending, 'currency': 'USDC'};
      expect(MoneyAsk.fromTransfer(pending), isNull);
      expect(
        MoneyAsk.fromPaymentRequest({...pending, 'amount': '10.00'})!.label,
        isNull,
      );
      expect(MoneyAsk.fromTransfer(legacy), isNull);
      expect(MoneyAsk.fromPaymentRequest(legacy), isNull);
      expect(MoneyAsk.fromTransfer({...cedi, 'status': 'DECLINED'}), isNull);
      final ask = MoneyAsk.fromTransfer({...cedi, 'amount': '23.50'})!;
      final ticket = moneyAskTickets([ask]).single;
      expect(ticket.title, contains('23.50'));
      expect(ticket.primary.label, 'Review request');
      expect(ticket.primary.verb, NeedsYouVerb.open);
    });

    test('a settled request is not a ticket', () {
      expect(
        MoneyAsk.fromPaymentRequest({'id': 'x', 'status': 'PAID'}),
        isNull,
      );
    });

    test('"Not me" is asked twice; a boarding pass is left to the trip', () {
      final tickets = bookingTickets(const [
        HubTask(
          kind: HubTaskKind.answerBoarding,
          title: 'Was this you?',
          detail: 'Boarded',
          tab: HubTab.trips,
          id: 't1',
        ),
        HubTask(
          kind: HubTaskKind.boardingPass,
          title: 'Boarding pass',
          detail: '',
          tab: HubTab.trips,
          id: 't2',
        ),
      ]);
      expect(tickets, hasLength(1));
      expect(tickets.single.primary.askAgain, isNull);
      expect(tickets.single.secondary!.askAgain, isNotNull);
    });
  });

  group('happening now', () {
    test('the step is the one the store set', () {
      int? step(String? stage) =>
          liveOrders([_order('o', stage: stage)]).single.step;
      expect(step(null), 0);
      expect(step('ACCEPTED'), 1);
      expect(step('PACKED'), 2);
      expect(step('OUT_FOR_DELIVERY'), 3);
    });

    test('an unknown step draws no road and claims nothing', () {
      final item = liveOrders([_order('o', stage: 'SOMETHING_NEW')]).single;
      expect(item.step, isNull);
      expect(item.status, 'Order status \u2014');
    });

    test('finished, cancelled and unpaid orders are not under way', () {
      expect(
        liveOrders([
          _order('done', stage: 'HANDED_OVER'),
          _order('gone', status: 'CANCELLED'),
          _order(
            'unpaid',
            status: 'AWAITING_PAYMENT',
            extra: {'escrowId': 'e1'},
          ),
          _order('at-store', status: 'AWAITING_PAYMENT'),
        ]).map((i) => i.id),
        ['at-store'],
      );
    });

    test('an arrival time shows only once the order is on its way', () {
      final at = _now.add(const Duration(minutes: 12));
      final items = liveOrders(
        [
          _order('packed', stage: 'PACKED'),
          _order('out', stage: 'OUT_FOR_DELIVERY'),
        ],
        arrivals: {'packed': at, 'out': at},
      );
      expect(items[0].arrivesAt, isNull);
      expect(items[1].arrivesAt, at);
    });

    test('a trip shows from the day before, and while it is moving', () {
      final items = liveTrips([
        _trip('soon', at: _now.add(const Duration(hours: 3))),
        _trip('far', at: _now.add(const Duration(days: 4))),
        _trip('old', at: _now.subtract(const Duration(days: 1))),
        _trip('off', status: 'CANCELLED', at: _now),
        _trip(
          'moving',
          status: 'IN_PROGRESS',
          at: _now.subtract(const Duration(hours: 6)),
          journey: RideJourney.fromJson(const {'status': 'DEPARTED'}),
        ),
        _trip(
          'there',
          at: _now,
          journey: RideJourney.fromJson(const {'status': 'ARRIVED'}),
        ),
      ], _now);
      expect([for (final i in items) i.id], ['soon', 'moving']);
      expect(items[0].status, contains('Leaves at 13:00'));
      expect(items[1].status, contains('On the road'));
    });

    test('seats that are not paid for are never called booked', () {
      final item = liveTrips([
        _trip(
          'kept',
          status: 'PENDING',
          at: _now.add(const Duration(hours: 3)),
          payment: 'UNPAID',
        ),
      ], _now).single;
      expect(item.status, contains('not paid yet'));
      expect(item.route, isNot(contains('boarding')));
    });

    test('a table is live while its bill is open today', () {
      final items = liveTables([
        _table('open'),
        _table('closed', status: 'FINALIZED'),
        _table('forgotten', opened: _now.subtract(const Duration(days: 3))),
      ], _now);
      expect([for (final i in items) i.id], ['open']);
      expect(items.single.status, 'Table 4 · bill open');
    });
  });

  group('the feed', () {
    test('asks nothing while nobody is signed in', () async {
      final feed = await _feed(_container(signedIn: false));
      expect(feed.status, FeedStatus.idle);
      expect(feed.needs, isEmpty);
      expect(feed.live, isEmpty);
    });

    test('puts the lists together and gives the rider\'s time', () async {
      final at = _now.add(const Duration(minutes: 12));
      final feed = await _feed(
        _container(
          orders: [_order('o1', stage: 'OUT_FOR_DELIVERY')],
          arrival: at,
        ),
      );
      expect(feed.status, FeedStatus.ready);
      expect(
        [for (final n in feed.needs) n.key],
        ['request:pr1', 'friend:fr1'],
      );
      expect([for (final l in feed.live) l.key], ['order:o1', 'table:t1']);
      expect(feed.live.first.arrivesAt, at);
      expect(feed.stores['o1']!.name, 'Corner Kitchen');
    });

    test(
      'one list that fails is a failure, and the rest still shows',
      () async {
        final feed = await _feed(_container(ordersFail: true));
        expect(feed.status, FeedStatus.failed);
        expect(feed.needs, isNotEmpty);
        expect(feed.live.single.key, 'table:t1');
      },
    );

    test('friend requests that could not be read are a failure too', () async {
      final feed = await _feed(_container(friendsFail: true));
      expect(feed.status, FeedStatus.failed);
    });

    test(
      'while sending waits, money asked of the member is not even read',
      () async {
        var asked = 0;
        final feed = await _feed(
          _container(sendLocked: true, onAsks: () => asked++),
        );
        expect(asked, 0);
        expect([for (final n in feed.needs) n.key], ['friend:fr1']);
        expect(feed.status, FeedStatus.ready);
      },
    );
  });
}

abstract final class OrderTrackingFixture {
  static OrderTracking arriving(String orderId, DateTime at) =>
      OrderTracking(id: 'trk-$orderId', orderId: orderId, estimatedArrival: at);
}
