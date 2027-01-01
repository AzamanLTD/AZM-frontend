/// What the Notification Center shows above the list: the things that need
/// the member ([NeedsYouItem], the tickets) and the things in progress
/// ([LiveItem], the "Happening now" cards).
///
/// Nothing here is made up or guessed from a notification's words. Every item
/// comes from a list the server answers for this member:
///
///   * friend requests: GET /friends/requests;
///   * money asked of the member: GET /payment-requests and
///     GET /friends/transfer/pending, and only while sending is open in this
///     edition;
///   * bookings, orders and bills: the same rules as Orders & bookings
///     ([hubTasks]), so the two screens never disagree;
///   * store orders under way: GET /storefront/me/orders with the stage the
///     store set, and the arrival time from GET /orders/:id/tracking once the
///     store gave one;
///   * trips today: GET /transit/bookings with the crew's own taps;
///   * an open table: GET /dine-in/my-tabs.
///
/// The builders are pure; the provider at the bottom only feeds them.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils, IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/currency_provider.dart' show fxRateProvider;
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/screens/notifications/notification_picture.dart'
    show NotificationFace;
import 'package:azaman/screens/orders/order_tracking_screen.dart'
    show orderTrackingProvider;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';

// ── Needs you ───────────────────────────────────────────────────────────────

/// What a ticket's button does. [open] goes to a screen; every other one asks
/// the server and is finished only when the server said yes.
enum NeedsYouVerb {
  open,
  acceptFriend,
  declineFriend,
  declineRequest,
  declineTransfer,
  confirmBoarding,
  reportBoarding,
  confirmCheckIn,
  reportCheckIn,
  acceptDates,
  declineDates;

  /// Refuses to pay somebody, or lets money that is held go or stay.
  bool get aboutMoney => switch (this) {
    open ||
    acceptFriend ||
    declineFriend ||
    acceptDates ||
    declineDates => false,
    _ => true,
  };
}

@immutable
class NeedsYouButton {
  const NeedsYouButton(this.label, this.verb, {this.route, this.askAgain});

  final String label;
  final NeedsYouVerb verb;

  /// Where [NeedsYouVerb.open] goes.
  final String? route;

  /// Set on a button that is serious enough to be pressed twice: the words
  /// the ticket asks with before anything is sent.
  final String? askAgain;
}

/// One ticket.
@immutable
class NeedsYouItem {
  const NeedsYouItem({
    required this.key,
    required this.id,
    required this.title,
    required this.detail,
    required this.icon,
    required this.color,
    required this.primary,
    this.secondary,
    this.photoUrl,
    this.name,
  });

  /// Unique among the tickets, and the same across refreshes.
  final String key;

  /// The id the server knows it by.
  final String id;
  final String title;
  final String detail;
  final IconData icon;
  final int color;
  final NeedsYouButton primary;
  final NeedsYouButton? secondary;
  final String? photoUrl;
  final String? name;
}

String? _text(Object? v) {
  final t = v?.toString().trim();
  return t == null || t.isEmpty || t == 'null' ? null : t;
}

/// Friend requests as tickets, newest first as the server sent them.
List<NeedsYouItem> friendRequestTickets(List<Map<String, dynamic>> requests) {
  final seen = <String>{};
  final out = <NeedsYouItem>[];
  for (final r in requests) {
    final id = FriendProvider.requestIdOf(r);
    if (id.isEmpty || !seen.add(id)) continue;
    final who = r['requester'] is Map
        ? r['requester'] as Map
        : r['sender'] is Map
        ? r['sender'] as Map
        : const <String, dynamic>{};
    final name = _text(who['displayName']) ?? _text(who['username']);
    final message = _text(r['message']);
    out.add(
      NeedsYouItem(
        key: 'friend:$id',
        id: id,
        title: '${name ?? 'Someone'} wants to connect',
        detail: message == null
            ? 'Accept to chat with each other'
            : '\u201C$message\u201D',
        icon: HugeIconsStroke.userAdd01,
        color: 0xFF0F766E,
        photoUrl: _text(who['profilePictureUrl']),
        name: name,
        primary: const NeedsYouButton('Accept', NeedsYouVerb.acceptFriend),
        secondary: const NeedsYouButton('Decline', NeedsYouVerb.declineFriend),
      ),
    );
  }
  return out;
}

/// Money someone asked this member for, still waiting on the server.
@immutable
class MoneyAsk {
  const MoneyAsk({
    required this.id,
    required this.name,
    required this.amount,
    required this.currency,
    required this.transfer,
    this.note,
    this.photoUrl,
  });

  final String id;
  final String? name;

  /// The amount exactly as the server sent it; null when it sent none.
  final String? amount;
  final String currency;

  /// Asked in a chat (a pending transfer) rather than as a payment request.
  final bool transfer;
  final String? note;
  final String? photoUrl;

  /// "GH₵ 45.00", or null when there is no figure to show.
  String? get label => currency == 'GHS'
      ? AzMoney.ghsExact(amount)
      : amount == null || double.tryParse(amount!) == null
      ? null
      : '${AzMoney.amount(double.parse(amount!))} $currency';

  static MoneyAsk? fromPaymentRequest(Map<String, dynamic> r) {
    final id = _text(r['id']);
    if (id == null ||
        _text(r['status'])?.toUpperCase() != 'PENDING' ||
        (_text(r['currency']) ?? 'GHS').toUpperCase() != 'GHS') {
      return null;
    }
    final who = r['requester'] is Map ? r['requester'] as Map : const {};
    return MoneyAsk(
      id: id,
      name:
          _text(r['requesterDisplayName']) ??
          _text(who['displayName']) ??
          _text(who['username']),
      amount: _text(r['currency']) == null ? null : _text(r['amount']),
      currency: 'GHS',
      transfer: false,
      note: _text(r['note']),
      photoUrl: _text(who['profilePictureUrl']),
    );
  }

  static MoneyAsk? fromTransfer(Map<String, dynamic> r) {
    final id = _text(r['id']);
    // Legacy transfers used a wallet currency. Never assume an omitted
    // currency means cedis, or show a terminal row as a new request.
    if (id == null ||
        _text(r['currency'])?.toUpperCase() != 'GHS' ||
        _text(r['status'])?.toUpperCase() != 'PENDING') {
      return null;
    }
    final who = r['receiver'] is Map ? r['receiver'] as Map : const {};
    return MoneyAsk(
      id: id,
      name: _text(who['displayName']) ?? _text(who['username']),
      amount: _text(r['amount']),
      currency: 'GHS',
      transfer: true,
      note: _text(r['reference']),
      photoUrl: _text(who['profilePictureUrl']),
    );
  }
}

List<NeedsYouItem> moneyAskTickets(List<MoneyAsk> asks) => [
  for (final a in asks)
    NeedsYouItem(
      key: '${a.transfer ? 'transfer' : 'request'}:${a.id}',
      id: a.id,
      title: '${a.name ?? 'Someone'} asked for ${a.label ?? 'money'}',
      detail: a.note == null
          ? 'Review this request before paying outside Azaman'
          : '\u201C${a.note}\u201D',
      icon: HugeIconsStroke.moneyReceive01,
      color: 0xFFB45309,
      photoUrl: a.photoUrl,
      name: a.name,
      primary: NeedsYouButton(
        'Review request',
        NeedsYouVerb.open,
        route: a.transfer ? AzRoutes.friends : AzRoutes.paymentRequests,
      ),
      secondary: NeedsYouButton(
        'Decline',
        a.transfer ? NeedsYouVerb.declineTransfer : NeedsYouVerb.declineRequest,
      ),
    ),
];

/// Orders & bookings' own "Needs you" list as tickets. A boarding pass is not
/// one of them: it is on the trip's card under "Happening now".
List<NeedsYouItem> bookingTickets(
  List<HubTask> tasks, {
  Map<String, String> storePhotos = const {},
}) {
  final out = <NeedsYouItem>[];
  for (final t in tasks) {
    final id = t.id;
    if (id == null || id.isEmpty) continue;
    final open = NeedsYouButton(
      switch (t.kind) {
        HubTaskKind.checkIn => 'Show the QR',
        HubTaskKind.confirmOrder => 'Check and confirm',
        HubTaskKind.payOrder => 'View order',
        _ => 'See the bill',
      },
      NeedsYouVerb.open,
      route: t.route ?? AzRoutes.ordersBookingsTab(t.tab.name),
    );
    final (IconData icon, int color) = switch (t.kind) {
      HubTaskKind.answerBoarding ||
      HubTaskKind.answerCheckIn => (HugeIconsStroke.lockKey, 0xFFB91C1C),
      HubTaskKind.checkIn => (HugeIconsStroke.hotel01, 0xFF0F766E),
      HubTaskKind.payBill ||
      HubTaskKind.payTab => (HugeIconsStroke.invoice01, 0xFF6D28D9),
      HubTaskKind.answerDates => (HugeIconsStroke.calendar03, 0xFF0F766E),
      _ => (HugeIconsStroke.shoppingBag01, 0xFF0369A1),
    };
    final (
      NeedsYouButton primary,
      NeedsYouButton? secondary,
    ) = switch (t.kind) {
      HubTaskKind.boardingPass => (open, null),
      HubTaskKind.answerBoarding => (
        const NeedsYouButton('That was me', NeedsYouVerb.confirmBoarding),
        const NeedsYouButton(
          'Not me',
          NeedsYouVerb.reportBoarding,
          askAgain: 'Report that someone else boarded with your booking?',
        ),
      ),
      HubTaskKind.answerCheckIn => (
        const NeedsYouButton('That was me', NeedsYouVerb.confirmCheckIn),
        const NeedsYouButton(
          'Not me',
          NeedsYouVerb.reportCheckIn,
          askAgain: 'Report that someone else checked in with your booking?',
        ),
      ),
      HubTaskKind.answerDates => (
        const NeedsYouButton('Accept', NeedsYouVerb.acceptDates),
        const NeedsYouButton('Decline', NeedsYouVerb.declineDates),
      ),
      _ => (open, null),
    };
    if (t.kind == HubTaskKind.boardingPass) continue;
    out.add(
      NeedsYouItem(
        key: '${t.kind.name}:$id',
        id: id,
        title: t.title,
        detail: t.detail,
        icon: icon,
        color: color,
        photoUrl: storePhotos[id],
        primary: primary,
        secondary: secondary,
      ),
    );
  }
  return out;
}

// ── Happening now ───────────────────────────────────────────────────────────

enum LiveKind { order, trip, table }

/// One thing in progress.
@immutable
class LiveItem {
  const LiveItem({
    required this.kind,
    required this.id,
    required this.title,
    required this.status,
    this.photoUrl,
    this.steps = const [],
    this.step,
    this.delivery = false,
    this.arrivesAt,
    this.route,
    this.vehicleType,
    this.vehicleMake,
    this.vehicleModel,
  });

  final LiveKind kind;
  final String id;
  final String title;
  final String status;
  final String? photoUrl;

  /// The names of the steps, and which one the server says it is on. Null:
  /// the server did not say one this app knows, and no road is drawn.
  final List<String> steps;
  final int? step;
  final bool delivery;

  /// When the store said it will arrive. Null when it gave no time.
  final DateTime? arrivesAt;

  /// Where a tap goes; null for a store order, whose page is opened by id.
  final String? route;
  final String? vehicleType;
  final String? vehicleMake;
  final String? vehicleModel;

  String get key => '${kind.name}:$id';
}

int? _shopStep(String? stage) => switch (stage) {
  null || 'PLACED' => 0,
  'ACCEPTED' => 1,
  'PACKED' => 2,
  'READY' || 'OUT_FOR_DELIVERY' => 3,
  _ => null,
};

/// Whether the store still has something to do for [order].
bool isLiveStoreOrder(Map<String, dynamic> order) =>
    _text(order['id']) != null &&
    const {'PICKUP', 'DELIVERY'}.contains(order['fulfilment']) &&
    const {'AWAITING_PAYMENT', 'PAID'}.contains(order['status']) &&
    order['shopStage'] != 'HANDED_OVER';

/// The orders whose arrival time is worth asking for: out with the rider.
bool isOutForDelivery(Map<String, dynamic> order) =>
    isLiveStoreOrder(order) && order['shopStage'] == 'OUT_FOR_DELIVERY';

List<LiveItem> liveOrders(
  List<Map<String, dynamic>> orders, {
  Map<String, DateTime> arrivals = const {},
}) {
  final out = <LiveItem>[];
  for (final o in orders.where(isLiveStoreOrder)) {
    // An order that still has to be paid for is a ticket, not a thing under
    // way: the store has not been asked for anything yet.
    if (storeOrderIsUnpaid(o)) continue;
    final id = _text(o['id'])!;
    final store = o['businessProfile'] is Map
        ? o['businessProfile'] as Map
        : const {};
    final delivery = o['fulfilment'] == 'DELIVERY';
    final stage = _text(o['shopStage']);
    out.add(
      LiveItem(
        kind: LiveKind.order,
        id: id,
        title: _text(store['businessName']) ?? 'Your order',
        photoUrl: _text(store['logoUrl']),
        delivery: delivery,
        steps: [
          'Placed',
          'Accepted',
          'Packed',
          delivery ? 'On the way' : 'Ready',
        ],
        step: _shopStep(stage),
        status: switch (stage) {
          null || 'PLACED' => 'Waiting for the store to accept it',
          'ACCEPTED' => 'The store is getting it ready',
          'PACKED' =>
            delivery ? 'Packed, waiting to be sent out' : 'Packed for you',
          'READY' => 'Ready. Show your code at the store',
          'OUT_FOR_DELIVERY' => 'Your order is on the way',
          _ => 'Order status \u2014',
        },
        arrivesAt: stage == 'OUT_FOR_DELIVERY' ? arrivals[id] : null,
      ),
    );
  }
  return out;
}

/// An order meant to be paid in the app that was not. The order list names
/// the held payment by id only, so while an order still waits for its payment
/// and has one, it counts as unpaid. An order paid at the store has none.
bool storeOrderIsUnpaid(Map<String, dynamic> order) {
  if (order['status'] != 'AWAITING_PAYMENT') return false;
  final escrow = order['escrow'];
  return escrow is Map
      ? '${escrow['status'] ?? ''}'.toUpperCase() == 'DRAFT'
      : _text(order['escrowId']) != null;
}

String _clock(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

/// Trips the member is on, or that leave within a day.
List<LiveItem> liveTrips(List<TransitBookingSummary> trips, DateTime now) {
  final out = <LiveItem>[];
  for (final t in trips) {
    if (!t.isLive) continue;
    final j = t.journey;
    if (j != null && (j.isCancelled || j.step == 3)) continue;
    final moving = j?.step == 1 || j?.step == 2;
    final at = j?.departureAt ?? t.departureAt;
    final soon =
        at != null &&
        at.isBefore(now.add(const Duration(hours: 24))) &&
        at.isAfter(now.subtract(const Duration(hours: 2)));
    if (!moving && !soon) continue;
    final String? leaves;
    if (at == null) {
      leaves = null;
    } else if (at.isBefore(now)) {
      leaves = 'Was due to leave at ${_clock(at)}';
    } else {
      final today = DateUtils.isSameDay(at.toLocal(), now);
      leaves = 'Leaves ${today ? 'at' : 'tomorrow at'} ${_clock(at)}';
    }
    out.add(
      LiveItem(
        kind: LiveKind.trip,
        id: t.id,
        title: '${t.origin} to ${t.destination}',
        status: [
          j?.line ?? leaves ?? 'Trip status \u2014',
          // Seats kept until the operator is paid: say so, never "booked".
          if (t.owesOperator)
            'seats kept, not paid yet'
          else if (t.operatorName != null)
            t.operatorName!,
        ].join(' · '),
        route: t.canShowBoardingQr
            ? '/marketplace/transit/boarding/${t.id}'
            : AzRoutes.ordersBookingsTab('trips'),
        vehicleType: t.vehicleType,
        vehicleMake: t.vehicleMake,
        vehicleModel: t.vehicleModel,
      ),
    );
  }
  return out;
}

/// Tables the member is sitting at: a bill still open since today.
List<LiveItem> liveTables(List<DineInTab> tabs, DateTime now) => [
  for (final t in tabs)
    if (t.status == 'OPEN' &&
        now.difference(t.openedAt) < const Duration(hours: 24))
      LiveItem(
        kind: LiveKind.table,
        id: t.id,
        title: t.businessName.isEmpty ? 'Your table' : t.businessName,
        photoUrl: t.businessLogoUrl,
        status: [
          if (t.tableLabel != null) 'Table ${t.tableLabel}',
          t.billRequestedAt != null ? 'you asked for the bill' : 'bill open',
        ].join(' · '),
        route: AzRoutes.dineInTab(t.id),
      ),
];

// ── The feed ────────────────────────────────────────────────────────────────

/// Whether the answers behind the feed are in.
enum FeedStatus {
  /// Nothing was asked: nobody is signed in.
  idle,

  /// At least one answer is still on its way, for the first time.
  loading,

  /// Every list answered.
  ready,

  /// At least one list could not be read, so "nothing" may not be the truth.
  failed,
}

@immutable
class NotificationFeed {
  const NotificationFeed({
    this.needs = const [],
    this.live = const [],
    this.stores = const {},
    this.status = FeedStatus.idle,
  });

  final List<NeedsYouItem> needs;
  final List<LiveItem> live;

  /// The store behind each order id, for the picture on an order's row.
  final Map<String, NotificationFace> stores;
  final FeedStatus status;
}

/// The time the feed is built for; a test sets its own.
final notificationNowProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Bills stores sent this member. Read here on its own: the bills screen's
/// list empties itself while it reloads, and a ticket must not blink away.
final notificationBillsProvider =
    FutureProvider.autoDispose<List<BusinessInvoice>>(
      (ref) async => (await BusinessService(
        apiClient: ref.watch(apiClientProvider),
      ).getMyInvoices()).invoices,
    );

/// Money asked of this member, from both places a request can live.
final moneyAsksProvider = FutureProvider.autoDispose<List<MoneyAsk>>((
  ref,
) async {
  final api = ref.watch(apiClientProvider);
  List<Map<String, dynamic>> rows(Object? v) => v is List
      ? [
          for (final r in v)
            if (r is Map) Map<String, dynamic>.from(r),
        ]
      : throw const FormatException('Expected a list of requests');

  final answers = await Future.wait([
    api.get('/payment-requests?direction=INCOMING'),
    api.get('/friends/transfer/pending'),
  ]);
  final requests = jsonDecode(answers[0].body);
  final transfers = jsonDecode(answers[1].body);
  final data = requests is Map && requests['data'] is Map
      ? requests['data'] as Map
      : requests as Map;
  return [
    for (final r in rows(data['requests'])) ?MoneyAsk.fromPaymentRequest(r),
    for (final r in rows((transfers as Map)['requests']))
      ?MoneyAsk.fromTransfer(r),
  ];
});

final notificationFeedProvider = Provider.autoDispose<NotificationFeed>((ref) {
  final token = ref.watch(authProvider.select((a) => a.user?.token));
  if (token == null || token.isEmpty) return const NotificationFeed();

  final now = ref.watch(notificationNowProvider)();
  final orders = ref.watch(myStoreOrdersProvider);
  final trips = ref.watch(myTransitBookingsProvider);
  final stays = ref.watch(myReservationsProvider);
  final tabs = ref.watch(myDineInTabsProvider);
  final bills = ref.watch(notificationBillsProvider);
  final friends = ref.watch(friendProvider);
  final sendOpen = !ref.watch(featureLockedProvider(LaunchFeature.send));
  final asks = sendOpen
      ? ref.watch(moneyAsksProvider)
      : const AsyncData(<MoneyAsk>[]);

  final orderRows = orders.valueOrNull ?? const <Map<String, dynamic>>[];
  final arrivals = <String, DateTime>{};
  for (final o in orderRows.where(isOutForDelivery).take(3)) {
    final id = o['id'].toString();
    final at = ref
        .watch(orderTrackingProvider(id))
        .valueOrNull
        ?.estimatedArrival;
    if (at != null) arrivals[id] = at;
  }

  final tasks = hubTasks(
    orders: orderRows,
    trips: trips.valueOrNull ?? const [],
    reservations: stays.valueOrNull ?? const [],
    invoices: bills.valueOrNull ?? const [],
    tabs: tabs.valueOrNull ?? const [],
    now: now,
    billAmount: (usdc) => resolveNativeAmount(
      amountUsdc: usdc,
      preference: ref.watch(currencyProvider),
      snapshot: ref.watch(fxRateProvider).valueOrNull,
    ),
    payDirect: ref.watch(payDirectOnlyProvider)
        ? ref.watch(editionMoneyProvider)
        : null,
  );

  final answers = <AsyncValue<Object?>>[
    orders,
    trips,
    stays,
    tabs,
    bills,
    asks,
  ];
  final waiting =
      answers.any((a) => a.isLoading && !a.hasValue) ||
      (!friends.pendingRequestsRead && !friends.pendingRequestsFailed);
  final failed =
      answers.any((a) => a.hasError) || friends.pendingRequestsFailed;

  // A ticket whose page waits for a later edition is not offered.
  bool opens(NeedsYouItem i) {
    final route = i.primary.route;
    return route == null || !ref.watch(pathWaitsProvider(route));
  }

  final stores = <String, NotificationFace>{
    for (final o in orderRows)
      if (o['businessProfile'] case final Map store)
        '${o['id']}': (
          photoUrl: _text(store['logoUrl']),
          name: _text(store['businessName']),
        ),
  };

  final needs = [
    ...moneyAskTickets(asks.valueOrNull ?? const []),
    ...friendRequestTickets(friends.pendingRequests),
    ...bookingTickets(
      tasks,
      storePhotos: {for (final e in stores.entries) e.key: ?e.value.photoUrl},
    ),
  ].where(opens).toList();

  return NotificationFeed(
    needs: needs,
    live: [
      ...liveOrders(orderRows, arrivals: arrivals),
      ...liveTrips(trips.valueOrNull ?? const [], now),
      ...liveTables(tabs.valueOrNull ?? const [], now),
    ],
    stores: stores,
    status: waiting
        ? FeedStatus.loading
        : failed
        ? FeedStatus.failed
        : FeedStatus.ready,
  );
});
