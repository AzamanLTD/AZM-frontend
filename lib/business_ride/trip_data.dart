// lib/business_ride/trip_data.dart
// =============================================================================
// THE TRIPS OF A TRANSPORT BUSINESS, for whoever plans, sells and drives.
//
//   GET    /business-os/transit/trips?date=             the trips of a day
//   POST   /marketplace/business/trips                  one trip
//   PATCH  /marketplace/business/trips/:id              its time, its price
//   POST   /business-os/transit/irops/reassign          another vehicle
//   POST   /business-os/transit/trips/:id/cancel        cancel
//   GET    /business-os/transit/trips/:id/report        seats and money
//   GET    /business-os/transit/manifests/:id           its passengers
//   GET | POST | PATCH  /business-os/transit/routes     the routes
//   POST   /business-os/transit/routes/generate-trips   a week from a route
//   GET    /business-os/transit/reservations?unpaid=true
//   POST   /business-os/transit/reservations/:id/confirm | release
//   GET    /business-os/transit/counter/setup           whether SMS works
//   POST   /business-os/transit/counter/sales/:id/ticket/sms
//   POST   /business-os/transit/drivers/assign, DELETE …/drivers/:id
//   PATCH  /business-os/transit/drivers/:id/status      a crew member's duty
//
// Ghana keeps UTC all year, so days and times are shown as they are sent.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_ride/vehicle_data.dart' show Vehicle;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/auth_provider.dart';

DateTime? readTime(Object? v) => DateTime.tryParse('${v ?? ''}')?.toUtc();

/// "2027-01-31".
String dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// The clock the pages read. Tests pin it.
final rideNowProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

DateTime dayOf(DateTime at) => DateTime.utc(at.year, at.month, at.day);

/// "Today", "Tomorrow", "Yesterday", else "Sat 2 Jan".
String dayWords(DateTime day, DateTime now) =>
    switch (dayOf(day).difference(dayOf(now)).inDays) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => DateFormat('EEE d MMM').format(day),
    };

/// "06:30", or a dash when it is not known.
String clock(DateTime? at) => at == null ? '—' : DateFormat('HH:mm').format(at);

/// "Sat 2 Jan, 06:30".
String dayAndClock(DateTime? at) =>
    at == null ? '—' : DateFormat('EEE d MMM, HH:mm').format(at);

/// "1 seat", "4 seats".
String many(int n, String one, [String? more]) =>
    '$n ${n == 1 ? one : more ?? '${one}s'}';

enum DutyStep {
  checkIn('CHECKED_IN', 'Check in', 'checked in'),
  start('ON_DUTY', 'Start duty', 'on duty'),
  finish('COMPLETED', 'Finish duty', 'off duty');

  const DutyStep(this.status, this.action, this.result);
  final String status;
  final String action;
  final String result;

  String forPerson(String name) =>
      this == checkIn ? 'Check in $name' : '$action for $name';
}

/// One person of a trip's crew.
@immutable
class Crew {
  const Crew({
    required this.id,
    required this.name,
    required this.role,
    required this.isOwner,
    required this.isHere,
    this.status,
  });

  /// What takes them off the trip again.
  final String id;
  final String name;
  final String? role;
  bool get drives => role == 'DRIVER';
  final bool isOwner;

  /// They said "I am here".
  final bool isHere;
  final String? status;

  String get job => switch (role) {
    'DRIVER' => 'Driver',
    'CONDUCTOR' => 'Conductor',
    'ASSISTANT' => 'Assistant',
    _ => 'Crew member',
  };

  String get description => switch (status) {
    'ON_DUTY' => '$job · on duty',
    'CHECKED_IN' => '$job · checked in',
    _ => isHere ? '$job · is here' : job,
  };

  /// Finishing removes an assignment from the live roster. Keep the crew
  /// attached until arrival, including on trips crossing midnight.
  DutyStep? nextDuty(Trip trip, DateTime now) {
    if (id.isEmpty || trip.id.isEmpty || trip.cancelled) return null;
    final leaves = trip.leaves;
    if (leaves == null) return null;
    if (trip.over) return status == 'ON_DUTY' ? DutyStep.finish : null;
    if (!const {
          'SCHEDULED',
          'ACTIVE',
          'BOARDING',
          'DELAYED',
          'DEPARTED',
        }.contains(trip.status) ||
        now.isBefore(leaves.subtract(const Duration(hours: 12))) ||
        (!trip.onRoad && now.isAfter(leaves.add(const Duration(hours: 6))))) {
      return null;
    }
    return switch (status) {
      'ASSIGNED' when !isHere => DutyStep.checkIn,
      'CHECKED_IN' => DutyStep.start,
      _ => null,
    };
  }

  factory Crew.fromJson(Json j) => Crew(
    id: readText(j['assignmentId']) ?? '',
    name: readText(j['name']) ?? 'No name yet',
    role: readText(j['role']),
    isOwner: j['owner'] == true,
    isHere: readTime(j['checkedInAt']) != null,
    status: readText(j['status']),
  );
}

/// A trip as the list of a day shows it.
@immutable
class Trip {
  const Trip({
    required this.id,
    required this.from,
    required this.to,
    required this.leaves,
    required this.status,
    this.name,
    this.arrives,
    this.late,
    this.fare,
    this.seats,
    this.sold,
    this.reserved,
    this.left,
    this.toTell,
    this.vehicle,
    this.crew = const [],
  });

  final String id;
  final String? name;
  final String from;
  final String to;
  final DateTime? leaves;
  final DateTime? arrives;
  final String status;

  /// Why it is late, in the crew's words.
  final String? late;
  final String? fare;
  final int? seats;
  final int? sold;
  final int? reserved;
  final int? left;

  /// Bookings that hear of a change.
  final int? toTell;
  final Vehicle? vehicle;
  final List<Crew> crew;

  String get route => '$from to $to';
  int get passengers => (sold ?? 0) + (reserved ?? 0);

  bool get cancelled => status == 'CANCELLED';
  bool get onRoad => status == 'DEPARTED';
  bool get over => cancelled || status == 'ARRIVED' || status == 'COMPLETED';

  /// Can still be sold, moved or cancelled.
  bool get waits => !onRoad && !over;

  String get state => switch (status) {
    'SCHEDULED' || 'ACTIVE' => 'Planned',
    'BOARDING' => 'Boarding',
    'DELAYED' => 'Late',
    'DEPARTED' => 'On the road',
    'ARRIVED' || 'COMPLETED' => 'Arrived',
    'CANCELLED' => 'Cancelled',
    _ => '—',
  };

  /// "12 of 18 sold · 2 not paid".
  String get seatWords => [
    '${sold ?? '—'} of ${seats ?? '—'} sold',
    if ((reserved ?? 0) > 0) '$reserved not paid',
  ].join(' · ');

  factory Trip.fromJson(Json j) => Trip(
    id: readText(j['id']) ?? '',
    name: readText(j['routeName']),
    from: readText(j['origin']) ?? '—',
    to: readText(j['destination']) ?? '—',
    leaves: readTime(j['departureAt']),
    arrives: readTime(j['arrivalAt']),
    status: (readText(j['status']) ?? '').toUpperCase(),
    late: readText(j['delayReason']),
    fare: readCedis(j['fareGhs']),
    seats: readInt(j['seatsTotal']),
    sold: readInt(j['seatsSold']),
    reserved: readInt(j['seatsReserved']),
    left: readInt(j['seatsLeft']),
    toTell: readInt(j['peopleToTell']),
    vehicle: j['vehicle'] is Map
        ? Vehicle.fromJson(readMap(j['vehicle']))
        : null,
    crew: readList(j['crew'], Crew.fromJson),
  );
}

/// A route the business runs again and again.
@immutable
class RideRoute {
  const RideRoute({
    required this.id,
    required this.from,
    required this.to,
    required this.used,
    this.name,
    this.fare,
    this.minutes,
    this.times = const [],
    this.vehicle,
  });

  final String id;
  final String? name;
  final String from;
  final String to;

  /// False once it was put away.
  final bool used;
  final String? fare;
  final int? minutes;

  /// Its usual times, "07:00".
  final List<String> times;
  final Vehicle? vehicle;

  String get route => '$from to $to';

  factory RideRoute.fromJson(Json j) => RideRoute(
    id: readText(j['id']) ?? '',
    name: readText(j['name']),
    from: readText(j['origin']) ?? '—',
    to: readText(j['destination']) ?? '—',
    used: j['isActive'] != false,
    fare: readCedis(j['typicalFareGhs']),
    minutes: readInt(j['typicalDurationMins']),
    times: readTexts(j['defaultDepartureTimes']),
    vehicle: j['vehicle'] is Map
        ? Vehicle.fromJson(readMap(j['vehicle']))
        : null,
  );
}

/// "2 h 30 min".
String lengthWords(int? minutes) {
  if (minutes == null) return '—';
  final h = minutes ~/ 60, m = minutes % 60;
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}

/// Seats somebody reserved in the app and has not paid.
@immutable
class UnpaidSeats {
  const UnpaidSeats({
    required this.id,
    required this.tripId,
    required this.route,
    required this.seats,
    required this.kept,
    required this.overdue,
    required this.proofWaits,
    required this.status,
    required this.explicitlyUnpaid,
    required this.mine,
    this.ref,
    this.leaves,
    this.who,
    this.note,
    this.owed,
    this.fare,
    this.until,
    this.minutesLeft,
  });

  final String id;
  final String tripId;
  final String route;
  final DateTime? leaves;
  final List<String> seats;
  final String? ref;
  final String? who;
  final String? note;

  /// What is still to pay, less what was received.
  final String? owed;

  /// The legacy desk action records the whole fare. It cannot confirm a
  /// remainder or safely release a seat with a payment already recorded.
  final String? fare;
  bool get wholeFareOutstanding =>
      fare != null && owed == fare && (pesewasOf(fare) ?? 0) > 0;

  /// When the seats go back on sale. Null for seats kept until they are paid.
  final DateTime? until;
  final int? minutesLeft;
  final bool kept;
  final bool overdue;

  /// The passenger sent a payment to check; it is answered there.
  final bool proofWaits;
  final String? status;

  /// Reserved by the person looking: somebody else has to answer.
  final bool mine;

  String get name => who ?? 'A passenger';
  String get seatWords =>
      'Seat${seats.length == 1 ? '' : 's'} ${seats.isEmpty ? '—' : seats.join(', ')}';

  /// When the seats go back on sale, in words.
  String get backWords => kept
      ? 'Kept until they pay'
      : overdue
      ? 'Going back on sale now'
      : until == null
      ? 'Back on sale: —'
      : 'Back on sale at ${clock(until)}'
            '${minutesLeft == null ? '' : ', in ${lengthWords(minutesLeft)}'}';

  /// An omitted payment or ownership flag cannot authorize a desk action.
  final bool explicitlyUnpaid;
  bool get canReviewPayment =>
      explicitlyUnpaid &&
      id.isNotEmpty &&
      tripId.isNotEmpty &&
      seats.isNotEmpty &&
      !mine &&
      !proofWaits &&
      !overdue &&
      wholeFareOutstanding &&
      const {'PENDING', 'CONFIRMED', 'IN_PROGRESS'}.contains(status);

  bool get canKeep => canReviewPayment && !kept && status == 'PENDING';
  bool get canRelease => canReviewPayment && status != 'IN_PROGRESS';

  bool samePaymentReview(UnpaidSeats other) =>
      canReviewPayment &&
      other.canReviewPayment &&
      id == other.id &&
      tripId == other.tripId &&
      status == other.status &&
      ref == other.ref &&
      who == other.who &&
      route == other.route &&
      leaves == other.leaves &&
      until == other.until &&
      kept == other.kept &&
      listEquals(seats, other.seats) &&
      fare == other.fare;

  factory UnpaidSeats.fromJson(Json j) {
    final trip = readMap(j['trip']);
    final fare = readCedis(j['amountGhs']);
    final balance = readCedis(j['owedGhs']);
    final total = pesewasOf(fare);
    final remaining = pesewasOf(balance);
    return UnpaidSeats(
      id: readText(j['id']) ?? '',
      ref: readText(j['bookingRef']),
      tripId: readText(trip['id']) ?? '',
      route:
          '${readText(trip['origin']) ?? '—'} to '
          '${readText(trip['destination']) ?? '—'}',
      leaves: readTime(trip['departureAt']),
      seats: [
        for (final s in readList(j['seats'], (s) => s)) ?readText(s['seatId']),
      ],
      who: readText(readMap(j['passenger'])['name']),
      note: readText(j['customerNote']),
      fare: fare,
      owed: total != null && remaining != null && remaining <= total
          ? balance
          : null,
      until: readTime(j['heldUntil']),
      minutesLeft: readInt(j['minutesLeft']),
      kept: j['state'] == 'KEPT',
      overdue: j['overdue'] == true,
      proofWaits: j['paymentToCheck'] == true,
      status: readText(j['status']),
      mine: j['yours'] == true,
      explicitlyUnpaid:
          j['payment'] == 'UNPAID' &&
          j['paymentToCheck'] == false &&
          j['yours'] == false &&
          j['overdue'] == false,
    );
  }
}

/// How somebody paid, with the word the server keeps.
const paidWays = <(String, String)>[
  ('CASH', 'Cash'),
  ('MOMO', 'Mobile money'),
  ('BANK', 'Bank transfer'),
  ('CARD', 'Card'),
];

/// Seats and money of one trip, read before it is cancelled.
@immutable
class TripMoney {
  const TripMoney({
    required this.status,
    required this.leaves,
    required this.sold,
    required this.counterSeats,
    required this.cash,
    required this.direct,
    required this.toCollect,
    required this.unknown,
    required this.totals,
    this.cancellationReview,
  });

  final String? cancellationReview;
  final String status;
  final DateTime leaves;
  final int sold;

  /// Seats sold at the counter.
  final int counterSeats;

  /// Changes to the whole trip also invalidate a cancellation review.
  final ({String? sold, String? held, String? released}) totals;

  /// Cash taken at the counter; null when a ticket has no amount.
  final String? cash;

  /// Paid straight to the business by phone or bank.
  final String? direct;

  /// Not paid yet: nothing to give back.
  final String? toCollect;

  /// Bookings without an amount.
  final int unknown;

  static bool _some(String? amount) =>
      amount != null && !RegExp(r'^0+\.00$').hasMatch(amount);

  /// Whether a cancellation leaves money to give back, or may.
  bool get owes => hasCash || hasDirect || unknown > 0;

  bool get hasCash => _some(cash) || cash == null;
  bool get hasDirect => _some(direct) || direct == null;

  bool sameFigures(TripMoney other) =>
      cancellationReview == other.cancellationReview &&
      sold == other.sold &&
      counterSeats == other.counterSeats &&
      totals == other.totals &&
      cash == other.cash &&
      direct == other.direct &&
      toCollect == other.toCollect &&
      unknown == other.unknown;

  factory TripMoney.fromJson(Json j, {required String tripId}) {
    final trip = readMap(j['trip']);
    if (tripId.trim().isEmpty || trip['id'] != tripId) {
      throw const FormatException('The report does not match this trip.');
    }
    const incomplete = FormatException(
      'The trip report is incomplete. Try again.',
    );
    final leaves = readTime(trip['departureAt']);
    final status = trip['status'];
    final money = readMap(j['money']);
    final direct = readMap(j['direct']);
    final seats = readMap(j['seats']);
    final sold = seats['sold'];
    final counter = seats['counter'];
    final unknown = money['amountUnknown'];
    final review = j['cancellationReview'];
    if (j.containsKey('cancellationReview') &&
        (review is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(review))) {
      throw incomplete;
    }
    if (leaves == null ||
        status is! String ||
        status.trim().isEmpty ||
        sold is! int ||
        sold < 0 ||
        counter is! int ||
        counter < 0 ||
        counter > sold ||
        unknown is! int ||
        unknown < 0 ||
        unknown > sold ||
        money['currency'] != 'GHS' ||
        direct['currency'] != 'GHS') {
      throw incomplete;
    }
    String? amount(Json source, String key) {
      // Only an explicit null with unpriced tickets is an unknown total.
      if (unknown > 0 && source.containsKey(key) && source[key] == null) {
        return null;
      }
      return readCedis(source[key]) ?? (throw incomplete);
    }

    return TripMoney(
      cancellationReview: review as String?,
      status: status,
      leaves: leaves,
      sold: sold,
      counterSeats: counter,
      cash: amount(money, 'counterCash'),
      direct: amount(direct, 'paid'),
      toCollect: amount(direct, 'toCollect'),
      unknown: unknown,
      totals: (
        sold: amount(money, 'sold'),
        held: amount(money, 'held'),
        released: amount(money, 'released'),
      ),
    );
  }
}

/// Somebody whose counter ticket has to be paid back in cash.
typedef CashBack = ({String who, String? phone, String? amount});

/// What the server did when a trip was cancelled.
@immutable
class Cancelled {
  const Cancelled({
    required this.words,
    required this.cash,
    required this.cashTotal,
    required this.parcels,
    required this.notReached,
  });

  final String words;
  final List<CashBack> cash;
  final String? cashTotal;

  /// Parcels that still have to go with another trip.
  final List<String> parcels;

  /// Counter buyers nobody could tell.
  final int notReached;

  factory Cancelled.fromJson(Json j) {
    final cash = readMap(j['counterCash']);
    return Cancelled(
      words: readText(j['message']) ?? 'The trip is cancelled.',
      cashTotal: readCedis(cash['amountGhs']),
      cash: readList(
        cash['list'],
        (r) => (
          who: readText(r['name']) ?? 'No name',
          phone: readText(r['phone']),
          amount: readCedis(r['amountGhs']),
        ),
      ),
      parcels: readList(j['parcels'], (p) => readText(p['id']) ?? ''),
      notReached: readInt(readMap(j['counterBuyersTold'])['notReached']) ?? 0,
    );
  }
}

/// Who heard of a change, as the server counted.
@immutable
class Told {
  const Told({this.app, this.sms, this.missed, this.crew});

  final int? app;
  final int? sms;
  final int? missed;
  final int? crew;

  /// "8 passengers were told. 2 could not be reached."
  String get words {
    final heard = (app ?? 0) + (sms ?? 0);
    return [
      if (app == null && sms == null)
        'We do not know who was told.'
      else if (heard > 0)
        '${many(heard, 'passenger was', 'passengers were')} told.',
      if ((missed ?? 0) > 0) '$missed could not be reached: call them.',
      if ((crew ?? 0) > 0) 'The crew was told.',
    ].join(' ');
  }

  factory Told.fromJson(Json j) => Told(
    app: readInt(j['passengersTold']),
    sms: readInt(j['passengersToldBySms']),
    missed: readInt(j['passengersNotReached']),
    crew: readInt(j['crewTold']),
  );
}

/// One passenger, or a family on one ticket.
@immutable
class Rider {
  const Rider({
    required this.id,
    required this.seats,
    required this.boarded,
    required this.missed,
    required this.fromCounter,
    this.name,
    this.azamanId,
    this.paid,
  });

  final String id;
  final String? name;
  final String? azamanId;
  final List<String> seats;
  final bool boarded;
  final bool missed;
  final bool fromCounter;
  final bool? paid;

  factory Rider.fromJson(Json j) {
    final p = readMap(j['passenger']);
    return Rider(
      id: readText(j['id']) ?? '',
      name:
          readText(p['displayName']) ??
          readText(p['username']) ??
          readText(j['buyerName']),
      azamanId: readText(p['azamanId']),
      seats: [
        for (final s in readList(j['seats'], (s) => s)) ?readText(s['seatId']),
      ],
      boarded: j['status'] == 'IN_PROGRESS' || j['status'] == 'COMPLETED',
      missed: j['status'] == 'NO_SHOW',
      fromCounter: j['channel'] == 'COUNTER',
      paid: j['paid'] is bool ? j['paid'] as bool : null,
    );
  }
}

/// What a week of trips became.
typedef MadeTrips = ({int count, int busy, int passed});

class TripApi {
  TripApi(ApiClient client, String businessId)
    : _api = BusinessApi(client, businessId);

  final BusinessApi _api;

  static const _root = '/business-os/transit';
  static const _trips = '/marketplace/business/trips';

  Future<List<Trip>> day(DateTime day) async {
    final body = await _api.read('$_root/trips?date=${dayKey(day)}');
    if (body['trips'] is! List) {
      throw const FormatException('The trips did not come.');
    }
    return readList(body['trips'], Trip.fromJson);
  }

  Future<Trip> add({
    required String vehicleId,
    required RideRoute route,
    required DateTime leaves,
    required String fare,
  }) async => Trip.fromJson(
    readMap(
      (await _api.post(_trips, {
        'vehicleId': vehicleId,
        'routeName': route.name ?? route.route,
        'origin': route.from,
        'destination': route.to,
        'departureAt': leaves.toIso8601String(),
        if (route.minutes case final m?)
          'arrivalAt': leaves.add(Duration(minutes: m)).toIso8601String(),
        'fareGhs': fare,
      }))['trip'],
    ),
  );

  Future<Told?> move(String id, DateTime leaves) async {
    final body = await _api.patch('$_trips/${inPath(id)}', {
      'departureAt': leaves.toIso8601String(),
    });
    return body['moved'] is Map ? Told.fromJson(readMap(body['moved'])) : null;
  }

  Future<void> price(String id, String fare) =>
      _api.patch('$_trips/${inPath(id)}', {'fareGhs': fare});

  /// Everybody and everything goes with [vehicleId]. The trip is a new one
  /// after that; its id is answered.
  Future<({Told told, String id, int seatsMoved})> changeVehicle(
    String id,
    String vehicleId, {
    String? reason,
  }) async {
    final body = await _api.post('$_root/irops/reassign', {
      'sourceTripId': id,
      'targetVehicleId': vehicleId,
      'reason': ?reason,
    });
    final next = body['newTripId'];
    final changes = body['seatChanges'];
    if (next is! String ||
        next.trim().isEmpty ||
        next.trim() == id ||
        changes is! List) {
      throw const FormatException(
        'Check the trip list before trying again. The replacement trip was not confirmed.',
      );
    }
    return (
      told: Told.fromJson(body),
      id: next.trim(),
      seatsMoved: changes.length,
    );
  }

  Future<Cancelled> cancel(
    String id, {
    required String reason,
    required String? cancellationReview,
  }) async => Cancelled.fromJson(
    await _api.post('$_root/trips/${inPath(id)}/cancel', {
      'reason': reason,
      if (cancellationReview != null) 'cancellationReview': cancellationReview,
    }),
  );

  Future<Json> _report(String id) async {
    final body = await _api.read('$_root/trips/${inPath(id)}/report');
    if (body['report'] is! Json) {
      throw const FormatException('The trip report did not come. Try again.');
    }
    final report = body['report'] as Json;
    if (id.trim().isEmpty || readMap(report['trip'])['id'] != id) {
      throw const FormatException('The report does not match this trip.');
    }
    return report;
  }

  /// Opening a trip from a notice only needs a verified trip and date.
  /// Missing accounting figures must block cancellation, not the trip page.
  Future<DateTime> departure(String id) async {
    final trip = readMap((await _report(id))['trip']);
    return readTime(trip['departureAt']) ??
        (throw const FormatException('This trip has no departure.'));
  }

  Future<TripMoney> money(String id) async =>
      TripMoney.fromJson(await _report(id), tripId: id);

  Future<List<Rider>> riders(String id) async {
    final list = readMap(
      (await _api.read('$_root/manifests/${inPath(id)}'))['manifest'],
    );
    if (list.containsKey('trip') && readMap(list['trip'])['id'] != id) {
      throw const FormatException('The passenger list is for another trip.');
    }
    if (list['passengers'] is! List) {
      throw const FormatException('The passengers did not come.');
    }
    return readList(list['passengers'], Rider.fromJson);
  }

  // ── Routes ────────────────────────────────────────────────────────────────

  Future<List<RideRoute>> routes() async {
    final body = await _api.read('$_root/routes');
    if (body['templates'] is! List) {
      throw const FormatException('The routes did not come.');
    }
    return readList(body['templates'], RideRoute.fromJson);
  }

  Future<RideRoute> addRoute(Json fields) async => RideRoute.fromJson(
    readMap((await _api.post('$_root/routes', fields))['template']),
  );

  Future<RideRoute> correctRoute(String id, Json fields) async =>
      RideRoute.fromJson(
        readMap(
          (await _api.patch('$_root/routes/${inPath(id)}', fields))['template'],
        ),
      );

  /// The route's usual times, every day from [first] for [days] days.
  Future<MadeTrips> addMany(
    String routeId, {
    required DateTime first,
    required int days,
  }) async {
    final body = await _api.post('$_root/routes/generate-trips', {
      'templateId': routeId,
      'startDate': dayKey(first),
      'daysAhead': days,
    });
    final left = readList(body['left'], (r) => readText(r['because']));
    return (
      count: readInt(body['count']) ?? 0,
      busy: left.where((why) => why == 'VEHICLE_BUSY').length,
      passed: left.where((why) => why == 'PASSED').length,
    );
  }

  // ── Seats not paid yet ────────────────────────────────────────────────────

  Future<List<UnpaidSeats>> unpaid({String? tripId}) async {
    if (tripId != null && tripId.trim().isEmpty) {
      throw const FormatException('Choose a departure first.');
    }
    final scope = tripId == null
        ? ''
        : '&tripId=${Uri.encodeQueryComponent(tripId)}';
    final body = await _api.read('$_root/reservations?unpaid=true$scope');
    final rows = body['reservations'];
    if (rows is! List ||
        (body.containsKey('currency') && body['currency'] != 'GHS')) {
      throw const FormatException('The seats did not come.');
    }
    final seats = readList(rows, UnpaidSeats.fromJson);
    if (tripId != null &&
        (seats.length != rows.length ||
            seats.any((row) => row.tripId != tripId || row.id.isEmpty))) {
      throw const FormatException(
        'Check the departure and refresh the reservations.',
      );
    }
    return seats;
  }

  bool _matchesSeat(Json result, UnpaidSeats reviewed, String? status) {
    final booking = readMap(result['booking']);
    return booking['id'] == reviewed.id &&
        booking['tripId'] == reviewed.tripId &&
        readText(booking['bookingRef']) == reviewed.ref &&
        booking['status'] == status;
  }

  Future<void> paidHere(UnpaidSeats reviewed, String way) async {
    final result = await _api.post(
      '$_root/reservations/${inPath(reviewed.id)}/confirm',
      {'paid': true, 'method': way},
    );
    final after = reviewed.status == 'PENDING' ? 'CONFIRMED' : reviewed.status;
    if (!_matchesSeat(result, reviewed, after) ||
        result['payment'] != 'PAID_DIRECT' ||
        result['paymentRecorded'] != true) {
      throw const FormatException(
        'Check the reservation before recording payment again.',
      );
    }
  }

  Future<void> keepSeats(UnpaidSeats reviewed) async {
    final result = await _api.post(
      '$_root/reservations/${inPath(reviewed.id)}/confirm',
      {'paid': false},
    );
    if (!_matchesSeat(result, reviewed, 'CONFIRMED') ||
        result['payment'] != 'UNPAID' ||
        result['paymentRecorded'] != false ||
        result['confirmed'] != true) {
      throw const FormatException(
        'Check whether the seats were kept before trying again.',
      );
    }
  }

  Future<void> letGo(UnpaidSeats reviewed) async {
    final result = await _api.post(
      '$_root/reservations/${inPath(reviewed.id)}/release',
    );
    if (!_matchesSeat(result, reviewed, 'CANCELLED') ||
        result['released'] != true) {
      throw const FormatException(
        'Check whether the seats were released before trying again.',
      );
    }
  }

  // ── A ticket by SMS ───────────────────────────────────────────────────────

  Future<bool> smsWorks() async =>
      readMap((await _api.read('$_root/counter/setup'))['sms'])['available'] ==
      true;

  /// Whether it is on its way; else nothing was sent.
  Future<bool> textTicket(String bookingId) async =>
      readMap(
        (await _api.post(
          '$_root/counter/sales/${inPath(bookingId)}/ticket/sms',
        ))['sms'],
      )['status'] ==
      'QUEUED';

  // ── Crew ──────────────────────────────────────────────────────────────────

  /// [employeeId] null is the owner, who drives without a staff record.
  Future<void> addCrew(
    String tripId, {
    String? employeeId,
    required bool drives,
  }) => _api.post('$_root/drivers/assign', {
    'tripId': tripId,
    if (employeeId == null) 'asOwner': true else 'employeeId': employeeId,
    'role': drives ? 'DRIVER' : 'CONDUCTOR',
  });

  Future<void> removeCrew(String assignmentId) =>
      _api.remove('$_root/drivers/${inPath(assignmentId)}');

  Future<void> changeDuty(
    String tripId,
    String assignmentId,
    DutyStep step,
  ) async {
    final body = await _api.patch(
      '$_root/drivers/${inPath(assignmentId)}/status',
      {'status': step.status, 'expectedTripId': tripId},
    );
    final row = readMap(body['assignment']);
    if (row['id'] != assignmentId ||
        row['tripId'] != tripId ||
        row['businessProfileId'] != _api.businessId ||
        row['status'] != step.status) {
      throw const FormatException(
        'Duty was not confirmed. Check the crew before trying again.',
      );
    }
  }
}

final tripApiProvider = Provider.autoDispose.family<TripApi, String>(
  (ref, businessId) => TripApi(ref.watch(apiClientProvider), businessId),
);

/// The trips of one day; the day as "2027-01-31".
final dayTripsProvider = FutureProvider.autoDispose
    .family<List<Trip>, (String, String)>(
      (ref, key) => ref
          .watch(tripApiProvider(key.$1))
          .day(DateTime.parse('${key.$2}T00:00:00Z')),
    );

final tripDepartureProvider = FutureProvider.autoDispose
    .family<DateTime, (String, String)>(
      (ref, key) => ref.watch(tripApiProvider(key.$1)).departure(key.$2),
    );

final ridersProvider = FutureProvider.autoDispose
    .family<List<Rider>, (String, String)>(
      (ref, key) => ref.watch(tripApiProvider(key.$1)).riders(key.$2),
    );

final routesProvider = FutureProvider.autoDispose
    .family<List<RideRoute>, String>(
      (ref, id) => ref.watch(tripApiProvider(id)).routes(),
    );

final tripUnpaidSeatsProvider = FutureProvider.autoDispose
    .family<List<UnpaidSeats>, (String, String)>((ref, key) {
      ref.watch(authProvider.select((session) => session.user?.id));
      return ref.watch(tripApiProvider(key.$1)).unpaid(tripId: key.$2);
    });

final unpaidSeatsProvider = FutureProvider.autoDispose
    .family<List<UnpaidSeats>, String>(
      (ref, id) => ref.watch(tripApiProvider(id)).unpaid(),
    );

final smsWorksProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(tripApiProvider(id)).smsWorks(),
);

/// Everything read about trips, read again.
void readTripsAgain(WidgetRef ref) {
  ref.invalidate(dayTripsProvider);
  ref.invalidate(unpaidSeatsProvider);
  ref.invalidate(tripUnpaidSeatsProvider);
  ref.invalidate(ridersProvider);
  ref.invalidate(tripDepartureProvider);
}
