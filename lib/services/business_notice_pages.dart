// lib/services/business_notice_pages.dart
// =============================================================================
// WHICH PAGE A BUSINESS NOTICE OPENS. The server says in `opens` what a notice
// is about, with its id beside it. This is the one table that turns that word
// into a page, for the owner's notices, the bell and a push alike.
//
// Where one thing cannot be named, the nearest page opens: the dashboard for
// an owner (the front desk is there), Work for staff.
// =============================================================================

import 'package:azaman/router/route_registry.dart';

/// Whose notice it is.
enum NoticeFor {
  /// The owner of the business.
  owner,

  /// Somebody who works there and may answer it.
  staff,

  /// Somebody about their own work: their shift, their days off.
  self,
}

/// The page, or null when the notice names none this app knows.
String? businessNoticePage(
  Map<String, dynamic>? about, {
  required String? business,
  required NoticeFor who,
}) {
  final opens = _text(about?['opens']);
  String? id(String field) {
    final v = _text(about?[field]);
    return v != null && _id.hasMatch(v) ? v : null;
  }

  final at = business != null && _id.hasMatch(business) ? business : null;
  final mine = who == NoticeFor.self;
  final nearest = who == NoticeFor.owner
      ? AzRoutes.businessMarketDashboard
      : AzRoutes.workerHub;
  // Pages of one business need its name in the address.
  String of(String Function(String business) page) =>
      at == null ? nearest : page(at);

  return switch (opens) {
    'ORDER' => of((b) => AzRoutes.businessOrders(b, order: id('orderId'))),
    'REVIEW' => of((b) => AzRoutes.businessReviews(b, review: id('reviewId'))),
    'FUEL_REQUESTS' when !mine => of(AzRoutes.businessFuel),
    'VEHICLE' => of(AzRoutes.businessVehicles),
    'INVOICE' => of(
      (b) => AzRoutes.businessInvoices(b, invoice: id('invoiceId')),
    ),
    // The crew's own journeys are in Work; who runs them sees all of one.
    'TRIP' when mine => AzRoutes.workerHub,
    'TRIP' when about?.containsKey('parcelQueue') == true => switch ((
      about?['parcelQueue'],
      id('tripId'),
    )) {
      ('1', final trip?) => of((b) => AzRoutes.businessParcelQueue(b, trip)),
      _ => nearest,
    },
    'TRIP' => of((b) => AzRoutes.businessTrips(b, trip: id('tripId'))),
    'PERSON' when mine =>
      id('shiftId') == null ? AzRoutes.workerHub : AzRoutes.workerShifts,
    'TIME_OFF' when mine => AzRoutes.workerTimeOff,
    'SWAP' when mine => AzRoutes.workerSwaps,
    // The person and their days off are answered among the people, a change
    // between two of them among the shifts.
    'PERSON' || 'TIME_OFF' => of(AzRoutes.businessPeople),
    'SWAP' => of(AzRoutes.businessShifts),
    // Somebody asks for a room or a time: the page where it is answered.
    'RESERVATION' => switch (id('reservationId')) {
      final request? => of((b) => AzRoutes.businessRequest(b, request)),
      null => nearest,
    },
    // A table: the book of the floor. Staff have the floor in Work.
    'TABLE_BOOKING' when who == NoticeFor.owner => of(AzRoutes.businessService),
    // What a guest asks for in a room: the rooms. Staff have theirs in Work.
    'ROOM_TASK' when who == NoticeFor.owner => of(AzRoutes.businessRooms),
    'TABLE_BOOKING' || 'ROOM_TASK' => nearest,
    'CUSTOMER_CHAT' => of(
      (b) => AzRoutes.businessChats(b, customer: id('customerId')),
    ),
    _ => null,
  };
}

/// The page of one row in the owner's notices. Rows written before `opens`
/// existed are read by their kind.
String? ownerNoticePage(
  String type,
  Map<String, dynamic>? about, {
  required String? business,
}) =>
    // The papers were looked at; the dashboard says what came of it.
    type == 'KYB_STATUS_CHANGED'
    ? AzRoutes.businessMarketDashboard
    : businessNoticePage(
        {
          'opens': switch (type) {
            _ when _text(about?['opens']) != null => about!['opens'],
            _ when type.startsWith('ORDER_') || type == 'NEW_ORDER' => 'ORDER',
            'TRANSIT_BOOKING_NEW' => 'TRIP',
            _ when type.startsWith('DINE_IN_') => 'TABLE_BOOKING',
            _ => null,
          },
          for (final MapEntry(:key, :value) in (about ?? const {}).entries)
            if (key != 'opens') key: value,
        },
        business: business,
        who: NoticeFor.owner,
      );

final _id = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  // Push data is all strings, so a missing field arrives as a word.
  return text.isEmpty || text == 'null' || text == 'undefined' ? null : text;
}
