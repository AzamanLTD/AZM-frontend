// lib/work/eat/bookings_data.dart
// =============================================================================
// WHO IS COMING AND WHO IS WAITING. The bookings of one day, and the people at
// the door who wait for a table (AZM-backend services/tableBookingService.js).
//
// Restaurant days are Accra days: Ghana keeps GMT, so every time is read in UTC
// and is right on a phone set to another country too.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/table_booking_service.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/work/eat/service_place.dart';

extension BookingRights on StaffAccess {
  bool get canSeeBookings => canAny(const [
    'reservations.view',
    'reservations.manage',
    'restaurant.tables.manage',
    'restaurant.floor.serve',
  ]);
  bool get canKeepBookings =>
      canAny(const ['reservations.manage', 'restaurant.tables.manage']);

  /// The people waiting at the door.
  bool get canKeepQueue => can('restaurant.tables.manage');
}

/// Somebody at the door who waits for a table.
class WaitingParty {
  const WaitingParty({
    required this.id,
    required this.name,
    required this.party,
    this.phone,
    this.since,
    this.called = false,
    this.inApp = false,
  });

  final String id;
  final String name;
  final int party;
  final String? phone;
  final DateTime? since;

  /// Told that their table is ready.
  final bool called;

  /// They joined from their own phone, so a call reaches it.
  final bool inApp;

  factory WaitingParty.fromJson(Json j) => WaitingParty(
    id: readText(j['id']) ?? '',
    name: readText(j['partyName']) ?? 'Guest',
    party: readInt(j['partySize']) ?? 1,
    phone: readText(j['phone']),
    since: DateTime.tryParse('${j['createdAt']}'),
    called: j['status'] == 'NOTIFIED',
    inApp: j['customerId'] != null,
  );

  int? minutes(DateTime now) =>
      since == null ? null : now.difference(since!).inMinutes.clamp(0, 9999);
}

class BookingDesk {
  BookingDesk(ApiClient client, {String? business, this.branch})
    : _api = BusinessApi(client, business);

  final BusinessApi _api;

  /// Only this branch, or all.
  final String? branch;

  static const _bookings = '/dine-in/bookings/business';
  static const _queue = '/business-os/restaurant/waitlist';

  String _at(Map<String, String> asked) {
    final q = {...asked, 'locationId': ?branch};
    return q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
  }

  /// Everything of that day, by time.
  Future<List<TableBooking>> day(String day) async {
    final body = await _api.read('$_bookings${_at({'date': day})}');
    return readList(body['bookings'], TableBooking.fromJson)
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// The free times of a day, as guests see them.
  Future<BookingDay> times({
    required String business,
    required DateTime day,
    required int party,
  }) async => BookingDay.fromJson(
    await _api.read(
      '/dine-in/bookings/slots${_at({'bizId': business, 'date': TableBookingService.dayKey(day), 'partySize': '$party'})}',
    ),
  );

  Future<TableBooking> book({
    required DateTime startsAt,
    required int party,
    required String name,
    String phone = '',
    String note = '',
  }) async => _booking(
    await _api.post(_bookings, {
      'startsAt': startsAt.toUtc().toIso8601String(),
      'partySize': party,
      'guestName': name,
      if (phone.isNotEmpty) 'phone': phone,
      if (note.isNotEmpty) 'note': note,
      'locationId': ?branch,
    }),
  );

  /// Whether the guest's phone told them.
  Future<bool> confirm(String id) => _told(id, 'confirm');
  Future<bool> cancel(String id) => _told(id, 'cancel');

  /// They are here: their table is opened.
  Future<TableBooking> arrive(String id, {String? table}) async => _booking(
    await _api.post('$_bookings/${inPath(id)}/arrive', {'tableId': ?table}),
  );

  Future<TableBooking> missed(String id) async =>
      _booking(await _api.post('$_bookings/${inPath(id)}/no-show'));

  Future<List<WaitingParty>> waiting() async => readList(
    (await _api.read('$_queue${_at(const {})}'))['data'],
    WaitingParty.fromJson,
  );

  Future<void> addWaiting({
    required String name,
    required int party,
    String phone = '',
  }) => _api.post(_queue, {
    'partyName': name,
    'partySize': party,
    if (phone.isNotEmpty) 'phone': phone,
    'locationId': ?branch,
  });

  /// "Your table is ready." False when they have to be called by voice.
  Future<bool> call(String id) async =>
      (await _api.patch('$_queue/${inPath(id)}', {
        'status': 'NOTIFIED',
      }))['guestTold'] !=
      false;

  /// Their table is opened and they leave the list.
  Future<void> seat(String id, String table) =>
      _api.post('$_queue/${inPath(id)}/seat', {'tableId': table});

  Future<void> gone(String id) =>
      _api.patch('$_queue/${inPath(id)}', {'status': 'LEFT'});

  Future<bool> _told(String id, String what) async =>
      (await _api.post('$_bookings/${inPath(id)}/$what'))['guestTold'] == true;

  static TableBooking _booking(Json body) =>
      TableBooking.fromJson(readMap(body['booking']));
}

final bookingDeskProvider = Provider<BookingDesk>(
  (ref) => BookingDesk(
    ref.watch(apiClientProvider),
    business: ref.watch(serviceBusinessProvider),
    branch: ref.watch(serviceBranchProvider),
  ),
);

/// One day's bookings, asked for as "2026-12-25".
final dayBookingsProvider = FutureProvider.autoDispose
    .family<List<TableBooking>, String>(
      (ref, day) => ref.watch(bookingDeskProvider).day(day),
    );

final waitingPartiesProvider = FutureProvider.autoDispose<List<WaitingParty>>(
  (ref) => ref.watch(bookingDeskProvider).waiting(),
);

/// Today in Accra.
DateTime accraToday([DateTime? now]) {
  final u = (now ?? DateTime.now()).toUtc();
  return DateTime.utc(u.year, u.month, u.day);
}

String clockOf(DateTime d) {
  final u = d.toUtc();
  return '${'${u.hour}'.padLeft(2, '0')}:${'${u.minute}'.padLeft(2, '0')}';
}

/// "Today", "Tomorrow", or "Friday 1 January".
String bookingDayText(DateTime day, DateTime today) =>
    switch (day.difference(today).inDays) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => DateFormat('EEEE d MMMM').format(day),
    };

String peopleText(int n) => n == 1 ? '1 person' : '$n people';

/// Why it was refused, for the person at the door.
String deskErrorText(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 403) return 'You may not change bookings here.';
    switch (error.code) {
      case 'TABLE_NOT_CLEARED':
        return 'That table still has an open bill. Choose another.';
      case 'BOOKING_NOT_FOUND':
      case 'WAITLIST_NOT_FOUND':
        return 'It is not on the list any more.';
    }
  }
  return plainError(error, fallback: 'The bookings could not be reached.');
}
