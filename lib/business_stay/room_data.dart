// lib/business_stay/room_data.dart
// =============================================================================
// THE ROOMS AND PRICES OF A HOTEL, for its owner and managers.
//
//   GET    /business-os/hotel/rooms?retired=all       the rooms
//   POST   /business-os/hotel/rooms                   add one
//   POST   /business-os/hotel/rooms/bulk              add several alike
//   PATCH  /business-os/hotel/rooms/:id               correct
//   PATCH  /business-os/hotel/rooms/:id/status        start or end maintenance
//   POST   /business-os/hotel/rooms/:id/retire        put away
//   POST   /business-os/hotel/rooms/:id/bring-back
//   POST   /business-os/hotel/rooms/:id/block         close for some days
//   DELETE /business-os/hotel/rooms/block/:id         open again
//   GET | PUT /business-os/hotel/settings             how the hotel prices
//   PUT    /business-os/hotel/room-price              one price, for a type,
//                                                     one room or every room
//   GET    /business-os/hotel/rate-calendar           the price of each night
//   PUT    /business-os/hotel/rates                   change some nights
//
// Every hotel chooses for itself: a weekend price or none, rooms for the day
// or not. Prices are cedis, kept as the digits the server sent.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';

/// A day as the server writes it.
final sentDay = DateFormat('yyyy-MM-dd');
final shortDay = DateFormat('d MMM');

DateTime? readDay(Object? v) => DateTime.tryParse(readText(v) ?? '');

/// "DELUXE_KING" and "deluxe king" as "Deluxe king".
String typeName(String type) {
  final t = type.replaceAll('_', ' ').trim();
  return t.isEmpty
      ? 'Room'
      : t[0].toUpperCase() +
            (t == t.toUpperCase()
                ? t.substring(1).toLowerCase()
                : t.substring(1));
}

/// Days a room is closed, the last one counted in.
@immutable
class Closed {
  const Closed({
    required this.id,
    required this.first,
    required this.last,
    this.reason,
  });

  final String id;
  final DateTime? first;
  final DateTime? last;
  final String? reason;

  String get days {
    final a = first;
    final b = last;
    if (a == null || b == null) return '—';
    return a == b
        ? shortDay.format(a)
        : '${shortDay.format(a)} to ${shortDay.format(b)}';
  }

  bool covers(DateTime day) =>
      first != null &&
      last != null &&
      !day.isBefore(first!) &&
      !day.isAfter(last!);

  factory Closed.fromJson(Json j) => Closed(
    id: readText(j['id']) ?? '',
    first: readDay(j['firstDay']),
    last: readDay(j['lastDay']),
    reason: readText(j['reason']),
  );
}

enum RoomState { ready, guestInside, cleaning, repair, closed, noPrice, away }

@immutable
class Room {
  const Room({
    required this.id,
    required this.number,
    required this.type,
    this.floor,
    this.sleeps,
    this.beds,
    this.note,
    this.has = const [],
    this.pictures = const [],
    this.nightPrice,
    this.weekendPrice,
    this.dayPrice,
    this.status = '',
    this.guestInside = false,
    this.away = false,
    this.closed = const [],
  });

  final String id;
  final String number;
  final String type;
  final int? floor;
  final int? sleeps;
  final String? beds;
  final String? note;
  final List<String> has;
  final List<String> pictures;
  final String? nightPrice;
  final String? weekendPrice;
  final String? dayPrice;
  final String status;
  final bool guestInside;
  final bool away;
  final List<Closed> closed;

  String get name => int.tryParse(number) == null ? number : 'Room $number';

  bool get underRepair => status == 'MAINTENANCE';

  bool get canChangeMaintenance =>
      id.isNotEmpty &&
      !away &&
      !guestInside &&
      (underRepair || status == 'AVAILABLE' || status == 'DIRTY');

  String get sleepsWords => switch (sleeps) {
    null => 'Guests —',
    1 => '1 guest',
    final n => '$n guests',
  };

  /// What a person at the hotel wants to know first. [today] is Ghana's day.
  RoomState stateOn(DateTime today) {
    if (away) return RoomState.away;
    if (guestInside || status == 'OCCUPIED') return RoomState.guestInside;
    if (closed.any((c) => c.covers(today))) return RoomState.closed;
    return switch (status) {
      'CLEANING' || 'DIRTY' => RoomState.cleaning,
      'MAINTENANCE' => RoomState.repair,
      _ when nightPrice == null && dayPrice == null => RoomState.noPrice,
      _ => RoomState.ready,
    };
  }

  factory Room.fromJson(Json j) => Room(
    id: readText(j['id']) ?? '',
    number: readText(j['roomNumber']) ?? '—',
    type: readText(j['roomType']) ?? '',
    floor: readInt(j['floor']),
    sleeps: readInt(j['capacity']),
    beds: readText(j['bedConfig']),
    note: readText(j['notes']),
    has: readTexts(j['amenities']),
    pictures: readTexts(j['imageUrls']),
    nightPrice: readCedis(j['basePriceGhs']),
    weekendPrice: readCedis(j['weekendPriceGhs']),
    dayPrice: readCedis(j['dayPriceGhs']),
    status: (readText(j['status']) ?? '').toUpperCase(),
    guestInside: readText(j['currentReservationId']) != null,
    away: j['retired'] == true || readText(j['retiredAt']) != null,
    closed: readList(j['blocks'], Closed.fromJson),
  );
}

/// Today in Ghana, as a day without a time.
DateTime ghanaToday([DateTime? now]) {
  final t = (now ?? DateTime.now()).toUtc();
  return DateTime(t.year, t.month, t.day);
}

/// How this hotel chose to price. The server decides; these are its words.
@immutable
class HotelChoices {
  const HotelChoices({
    required this.weekendOn,
    required this.weekendNights,
    required this.dayOn,
    this.dayFrom,
    this.dayUntil,
    this.checkIn,
    this.checkOut,
  });

  final bool weekendOn;

  /// 0 is Sunday, 6 is Saturday.
  final List<int> weekendNights;
  final bool dayOn;
  final String? dayFrom;
  final String? dayUntil;
  final String? checkIn;
  final String? checkOut;

  /// Why one room cannot be let for the day and for a night on one date; null
  /// when it can, or when the hotel has not said all four times.
  static String? clash({
    required String? from,
    required String? until,
    required String? checkIn,
    required String? checkOut,
  }) {
    if (from == null || until == null || checkIn == null || checkOut == null) {
      return null;
    }
    final after = until.compareTo(checkIn) > 0;
    final before = from.compareTo(checkOut) < 0;
    if (after && before) {
      return 'A room let for the day cannot be let for a night on the same '
          'date: the day is $from to $until, and night guests leave by '
          '$checkOut and come from $checkIn.';
    }
    if (after) {
      return 'A room let for the day cannot be let for that night too: the '
          'day ends at $until and night guests come from $checkIn.';
    }
    if (before) {
      return 'A room somebody slept in cannot be let for the day that '
          'morning: they leave by $checkOut and the day begins at $from.';
    }
    return null;
  }

  String get nightsWords {
    // From Monday, as a week is read.
    final nights = [...weekendNights]
      ..sort((a, b) => ((a + 6) % 7).compareTo((b + 6) % 7));
    final names = [for (final n in nights) nightNames[n]];
    if (names.isEmpty) return 'No nights chosen';
    if (names.length == 1) return '${names.first} nights';
    return '${names.take(names.length - 1).join(', ')} and ${names.last} nights';
  }

  factory HotelChoices.fromJson(Json j) => HotelChoices(
    weekendOn: j['weekendPriceOn'] == true,
    weekendNights: [
      for (final n in j['weekendNights'] as List? ?? const [])
        if (readInt(n) case final int day when day >= 0 && day < 7) day,
    ],
    dayOn: j['dayStayOn'] == true,
    dayFrom: readText(j['dayStayFrom']),
    dayUntil: readText(j['dayStayUntil']),
    checkIn: readText(j['checkInTime']),
    checkOut: readText(j['checkOutTime']),
  );
}

const nightNames = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

/// The three prices a room can have.
enum PriceKind {
  night('NIGHT'),
  weekend('WEEKEND'),
  day('DAY');

  const PriceKind(this.sent);

  final String sent;

  String? of(Room r) => switch (this) {
    night => r.nightPrice,
    weekend => r.weekendPrice,
    day => r.dayPrice,
  };
}

/// Which rooms a price is for.
@immutable
class RoomsMeant {
  const RoomsMeant.one(String this.roomId) : type = null;
  const RoomsMeant.type(String this.type) : roomId = null;
  const RoomsMeant.all() : roomId = null, type = null;

  final String? roomId;
  final String? type;

  Json get sent => roomId != null
      ? {'roomId': roomId}
      : type != null
      ? {'roomType': type}
      : {'allRooms': true};
}

/// Rooms that are priced together: one type, every room, or a single one.
@immutable
class RoomType {
  const RoomType(this.type, this.rooms) : isOne = false, isEvery = false;
  const RoomType.every(this.rooms) : type = '', isOne = false, isEvery = true;
  RoomType.one(Room room)
    : type = room.type,
      rooms = [room],
      isOne = true,
      isEvery = false;

  /// Empty for every room.
  final String type;
  final List<Room> rooms;
  final bool isOne;
  final bool isEvery;

  RoomsMeant get meant => isOne
      ? RoomsMeant.one(rooms.single.id)
      : isEvery
      ? const RoomsMeant.all()
      : RoomsMeant.type(type);

  String get name => isOne
      ? rooms.single.name
      : isEvery
      ? 'Every room'
      : typeName(type);

  /// Every room's price, when it is the same for all; null when no room has
  /// one or when they differ.
  String? price(PriceKind kind) {
    final all = {for (final r in rooms) kind.of(r)};
    return all.length == 1 ? all.first : null;
  }

  bool differ(PriceKind kind) => {for (final r in rooms) kind.of(r)}.length > 1;

  /// In the order the hotel's rooms come, those put away left out.
  static List<RoomType> of(List<Room> rooms) {
    final by = <String, List<Room>>{};
    for (final r in rooms) {
      if (!r.away) (by[r.type] ??= []).add(r);
    }
    return [for (final e in by.entries) RoomType(e.key, e.value)];
  }
}

/// Nights in a row with their own price, for every room or for one type.
@immutable
class SpecialNights {
  const SpecialNights({
    required this.type,
    required this.first,
    required this.last,
    required this.price,
    this.note,
    this.someRooms = false,
  });

  /// Null for every room.
  final String? type;
  final DateTime first;
  final DateTime last;
  final String? price;
  final String? note;

  /// Only some rooms of the type have a price of their own.
  final bool someRooms;

  RoomsMeant get meant =>
      type == null ? const RoomsMeant.all() : RoomsMeant.type(type!);

  String get name => type == null
      ? 'Every room'
      : someRooms
      ? 'Some rooms of ${typeName(type!)}'
      : typeName(type!);

  bool touches(SpecialNights other) =>
      !first.isAfter(other.last) && !other.first.isAfter(last);

  String get nights => first == last
      ? 'Night of ${shortDay.format(first)}'
      : '${shortDay.format(first)} to ${shortDay.format(last)}';

  /// The calendar's nights, joined where price and note stay the same. A
  /// price for every room is one line, whatever types the hotel has.
  static List<SpecialNights> of(List<Json> calendar) {
    final found = <SpecialNights>[];
    final open = <String?, SpecialNights>{};
    for (final day in calendar) {
      final date = readDay(day['date']);
      if (date == null) continue;
      final night = DateTime(date.year, date.month, date.day);
      final lines =
          <String?, ({String? price, String? note, bool someRooms})>{};
      readMap(day['cells']).forEach((type, value) {
        final cell = readMap(value);
        final whose = readText(cell['overrideFor']);
        if (whose == null && cell['hasOverride'] != true) return;
        final line = whose == 'ALL' ? null : type;
        final price = cell['samePrice'] == false
            ? null
            : readCedis(cell['priceGhs']);
        // One room's own price hides in its type; another type still tells
        // what every room costs.
        if (lines[line]?.price != null) return;
        lines[line] = (
          price: price,
          note: readText(cell['overrideNote']),
          someRooms: whose == 'ROOM',
        );
      });
      lines.forEach((type, line) {
        final (:price, :note, :someRooms) = line;
        final last = open[type];
        final joins =
            last != null &&
            last.price == price &&
            last.note == note &&
            last.someRooms == someRooms &&
            DateTime(last.last.year, last.last.month, last.last.day + 1) ==
                night;
        final now = SpecialNights(
          type: type,
          first: joins ? last.first : night,
          last: night,
          price: price,
          note: note,
          someRooms: someRooms,
        );
        if (joins) found.remove(last);
        found.add(now);
        open[type] = now;
      });
    }
    return found..sort((a, b) => a.first.compareTo(b.first));
  }
}

class RoomApi extends BusinessApi {
  RoomApi(super.client, super.businessId, {super.upload});

  static const _root = '/business-os/hotel';

  Future<List<Room>> rooms() async {
    final body = await read('$_root/rooms?retired=all');
    if (body['rooms'] is! List) {
      throw const FormatException('The rooms did not come.');
    }
    return readList(body['rooms'], Room.fromJson);
  }

  Future<void> add(Json fields) => post('$_root/rooms', fields);

  /// Answers how many were made and which numbers the hotel had already.
  Future<({int? made, List<String> had})> addSeveral(Json fields) async {
    final data = readMap((await post('$_root/rooms/bulk', fields))['data']);
    return (made: readInt(data['count']), had: readTexts(data['skipped']));
  }

  Future<void> correct(String id, Json fields) =>
      patch('$_root/rooms/${inPath(id)}', fields);

  Future<void> setMaintenance(Room room, {required bool active}) async {
    if (!room.canChangeMaintenance || room.underRepair == active) {
      throw StateError('Check the room status again.');
    }
    final status = active ? 'MAINTENANCE' : 'AVAILABLE';
    final reply = await patch('$_root/rooms/${inPath(room.id)}/status', {
      'status': status,
    });
    final saved = readMap(reply['room']);
    if (reply['success'] != true ||
        saved['id'] != room.id ||
        saved['status'] != status ||
        saved['retiredAt'] != null ||
        saved['currentReservationId'] != null) {
      throw const FormatException('The room status was not confirmed.');
    }
  }

  Future<void> putAway(String id) => post('$_root/rooms/${inPath(id)}/retire');

  Future<void> bringBack(String id) =>
      post('$_root/rooms/${inPath(id)}/bring-back');

  Future<void> close(
    String id, {
    required DateTime first,
    required DateTime last,
    String? reason,
  }) => post('$_root/rooms/${inPath(id)}/block', {
    'firstDay': sentDay.format(first),
    'lastDay': sentDay.format(last),
    'reason': ?reason,
  });

  Future<void> open(String closedId) =>
      remove('$_root/rooms/block/${inPath(closedId)}');

  Future<HotelChoices> choices() async => HotelChoices.fromJson(
    readMap((await read('$_root/settings'))['settings']),
  );

  Future<HotelChoices> choose(Json said) async => HotelChoices.fromJson(
    readMap((await put('$_root/settings', said))['settings']),
  );

  /// Null takes the price away.
  Future<void> setPrice(PriceKind kind, RoomsMeant rooms, String? price) =>
      put('$_root/room-price', {
        'kind': kind.sent,
        ...rooms.sent,
        if (price == null) 'clear': true else 'priceGhs': price,
      });

  Future<List<SpecialNights>> specialNights() async {
    final data = readMap(
      (await read(
        '$_root/rate-calendar?from=${sentDay.format(ghanaToday())}&days=180',
      ))['data'],
    );
    return SpecialNights.of([
      for (final d in data['calendar'] as List? ?? const []) readMap(d),
    ]);
  }

  /// Null puts those nights back to the usual price.
  Future<void> setNights(
    RoomsMeant rooms, {
    required DateTime first,
    required DateTime last,
    String? price,
    String? note,
  }) => put('$_root/rates', {
    'from': sentDay.format(first),
    'to': sentDay.format(last),
    ...rooms.sent,
    if (price == null) 'clear': true else 'priceGhs': price,
    'note': ?note,
  });
}

final roomApiProvider = Provider.autoDispose.family<RoomApi, String>(
  (ref, businessId) => RoomApi(
    ref.watch(apiClientProvider),
    businessId,
    upload: ref.watch(businessServiceProvider),
  ),
);

final roomsProvider = FutureProvider.autoDispose.family<List<Room>, String>(
  (ref, id) => ref.watch(roomApiProvider(id)).rooms(),
);

final hotelChoicesProvider = FutureProvider.autoDispose
    .family<HotelChoices, String>(
      (ref, id) => ref.watch(roomApiProvider(id)).choices(),
    );

final specialNightsProvider = FutureProvider.autoDispose
    .family<List<SpecialNights>, String>(
      (ref, id) => ref.watch(roomApiProvider(id)).specialNights(),
    );
