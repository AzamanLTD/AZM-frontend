// =============================================================================
// AZAMAN — WHAT A PERSON BOUGHT OR BOOKED, ONE LINE EACH
//
// Store orders, trips, stays and tables, table bills and invoices come from
// five places on the server and look different in each. The cart sheet shows
// them as one list: what is still on its way first, then what is over.
//
// Pure, for tests. An amount nobody knows is "—"; a table booking has none.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show shopStageWord;
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart'
    show tripStatusWord;
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart'
    show HubTab, reservationStatusWord;
import 'package:azaman/screens/storefront_order_history_screen.dart'
    show storeOrderStatusWord;
import 'package:azaman/utils/edition_money.dart';

@immutable
class CartRecord {
  const CartRecord({
    required this.id,
    required this.name,
    required this.what,
    required this.state,
    required this.over,
    required this.at,
    this.amount,
    this.problem = false,
    this.testing = false,
    this.route,
    this.orderId,
  });

  final String id;

  /// The business, or the journey.
  final String name;

  /// What was bought or booked.
  final String what;

  /// Where it is now, in words.
  final String state;

  /// Null where the thing has no amount of its own.
  final String? amount;

  /// Finished one way or the other.
  final bool over;

  /// Cancelled or reported: the person should notice.
  final bool problem;
  final bool testing;

  /// What it is sorted by.
  final DateTime? at;

  /// The page it opens. Null for a store order that can be followed step by
  /// step: then [orderId] opens that.
  final String? route;
  final String? orderId;
}

List<CartRecord> cartRecords({
  List<Map<String, dynamic>> orders = const [],
  List<TransitBookingSummary> trips = const [],
  List<ReservationSummary> reservations = const [],
  List<BusinessInvoice> invoices = const [],
  List<DineInTab> tabs = const [],
  required EditionMoney money,
  required DateTime now,
}) {
  const hub = AzRoutes.ordersBookingsTab;
  final out = <CartRecord>[
    for (final o in orders) _order(o, money),
    for (final t in trips)
      () {
        final status = t.status.toUpperCase();
        final left = t.departureAt;
        return CartRecord(
          id: t.id,
          name: '${t.origin} → ${t.destination}',
          what: t.operatorName ?? 'Trip',
          state: tripStatusWord(t),
          amount: money.amount(
            usdc: t.amountUsdc,
            ghs: t.amountGhs,
            isGhs: t.currency?.toUpperCase() == 'GHS',
          ),
          over:
              const {'COMPLETED', 'CANCELLED', 'NO_SHOW'}.contains(status) ||
              (left != null &&
                  left.isBefore(now.subtract(const Duration(days: 2)))),
          problem: status == 'CANCELLED' || status == 'NO_SHOW',
          testing: t.isTesting,
          at: left,
          route: hub(HubTab.trips.name),
        );
      }(),
    for (final r in reservations)
      () {
        final price = r.isStay || r.isCedi ? r.price : null;
        return CartRecord(
          id: r.id,
          name: r.businessName,
          what: r.forDay
              ? r.when!.words
              : r.isStay
              ? '${r.nights} ${r.nights == 1 ? 'night' : 'nights'}'
              : 'Table for ${r.partySize}',
          state: reservationStatusWord(r.status),
          amount: price == null
              ? null
              : r.isCedi
              ? price.label
              : money.amount(usdc: r.amountUsdc, isGhs: false),
          over: !r.isActive,
          problem: const {
            'CANCELLED_CUSTOMER',
            'CANCELLED_BUSINESS',
            'NO_SHOW',
          }.contains(r.status.toUpperCase()),
          testing: r.isTesting,
          at: r.start,
          route: hub(r.category == 'HOSPITALITY' ? 'stays' : 'tables'),
        );
      }(),
    for (final t in tabs)
      CartRecord(
        id: t.id,
        name: t.businessName.isEmpty ? 'Your table' : t.businessName,
        what: t.tableLabel == null ? 'Table bill' : 'Table ${t.tableLabel}',
        state: switch (t.status) {
          'OPEN' => t.billRequestedAt == null ? 'Open' : 'Bill asked for',
          'FINALIZED' => 'Bill ready',
          'PAID' => 'Paid',
          _ => 'Closed',
        },
        amount: money.tab(t, t.grandTotal),
        over: t.status != 'OPEN' && t.status != 'FINALIZED',
        testing: t.isTesting,
        at: t.openedAt,
        route: AzRoutes.dineInTab(t.id),
      ),
    for (final i in invoices)
      if (i.status != InvoiceStatus.draft)
        CartRecord(
          id: i.id,
          name: i.businessName ?? 'A bill',
          what: i.invoiceRef,
          state: switch (i.status) {
            InvoiceStatus.paid => 'Paid',
            InvoiceStatus.voided => 'Taken back',
            _ => 'To pay',
          },
          amount: money.billTotal(i),
          over: i.status != InvoiceStatus.sent,
          testing: i.isTesting,
          at: i.sentAt ?? i.createdAt,
          route: '/business-market/invoices/${i.id}',
        ),
  ];
  final far = DateTime(9999);
  final past = DateTime(0);
  return out..sort((a, b) {
    if (a.over != b.over) return a.over ? 1 : -1;
    // What comes soonest first; of what is over, the latest first.
    return a.over
        ? (b.at ?? past).compareTo(a.at ?? past)
        : (a.at ?? far).compareTo(b.at ?? far);
  });
}

CartRecord _order(Map<String, dynamic> o, EditionMoney money) {
  final business = o['businessProfile'];
  final name = business is Map
      ? '${business['businessName'] ?? ''}'.trim()
      : '';
  // A placed order is a tracking reference, never another product line.
  final reference = o['orderRef']?.toString().trim() ?? '';
  final status = '${o['status'] ?? ''}'.toUpperCase();
  final stage = o['shopStage']?.toString();
  final moving =
      stage != null &&
      stage != 'PLACED' &&
      const {'PAID', 'FULFILLED', 'AWAITING_PAYMENT'}.contains(status);
  final (problem, word) = storeOrderStatusWord(status);
  final id = o['id']?.toString().trim() ?? '';
  final followed =
      id.isNotEmpty &&
      const {'PICKUP', 'DELIVERY'}.contains(o['fulfilment']) &&
      const {'AWAITING_PAYMENT', 'PAID'}.contains(status) &&
      stage != 'HANDED_OVER';
  return CartRecord(
    id: id,
    name: name.isEmpty ? 'A store' : name,
    what: reference.isEmpty ? 'Order' : reference,
    state: o['awaitingShop'] == true && status == 'AWAITING_PAYMENT'
        ? 'Waiting for shop'
        : moving
        ? shopStageWord(stage)
        : (word.isEmpty ? '—' : word),
    amount: StoreOrderAmount.labelFor(
      o,
      (usdc) => money.amount(usdc: usdc, isGhs: false),
    ),
    over:
        const {
          'COMPLETED',
          'CANCELLED',
          'REFUNDED',
          'FULFILLED',
        }.contains(status) ||
        (stage == 'HANDED_OVER' && status == 'PAID'),
    problem: problem,
    testing: business is Map && business['isTesting'] == true,
    at: DateTime.tryParse('${o['createdAt']}'),
    route: followed ? null : AzRoutes.ordersBookingsTab(HubTab.orders.name),
    orderId: followed ? id : null,
  );
}
