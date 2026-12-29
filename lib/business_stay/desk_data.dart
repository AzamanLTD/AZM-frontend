// lib/business_stay/desk_data.dart
// =============================================================================
// WHAT THE FRONT DESK ASKS THE SERVER, for its owner and whoever has the right.
//
//   GET   /business-os/reservations/waiting         requests that wait
//   PATCH /reservations/:id/confirm                 accept
//   PATCH /reservations/:id/decline                 decline, with a reason
//   POST  /business-os/reservations/:id/propose-reschedule   other dates
//   POST  /business-os/reservations/:id/respond-reschedule   take them back
//   GET   /business-os/hotel/rooms                  free rooms and what the
//                                                   dates cost
//   GET   /marketplace/checkin/search               a guest by their AZM-ID
//   POST  /business-os/hotel/front-desk/walk-in     a guest takes a room now
//
// The day itself (arriving, in, leaving) is read by
// services/hotel_staff_service.dart, as it was.
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/services/api_client.dart';

/// A request nobody has answered yet.
@immutable
class StayRequest {
  const StayRequest({
    required this.id,
    required this.when,
    required this.isRoom,
    this.reference,
    this.guest = 'Guest',
    this.phone,
    this.hasAzaman = true,
    this.picture,
    this.people,
    this.roomId,
    this.room,
    this.price,
    this.note,
    this.forGuest = false,
    this.answerBy,
    this.other,
  });

  final String id;
  final StayWhen? when;

  /// False for a business that is no hotel: a table, an appointment.
  final bool isRoom;
  final String? reference;
  final String guest;
  final String? phone;

  /// A guest without an account cannot answer in the app: they are called.
  final bool hasAzaman;
  final String? picture;
  final int? people;
  final String? roomId;

  /// "Room 101, Deluxe".
  final String? room;
  final String? price;
  final String? note;

  /// It waits for the guest, not for the business.
  final bool forGuest;
  final DateTime? answerBy;

  /// The other dates offered, while the guest thinks.
  final OtherDates? other;

  /// "12 Jan to 14 Jan · 2 nights · 2 guests".
  String get asks => [
    ?when?.words,
    if (people case final n?) n == 1 ? '1 guest' : '$n guests',
  ].join(' · ');

  factory StayRequest.fromJson(Json j) {
    final guest = readMap(j['guest']);
    final room = readMap(j['room']);
    final number = readText(room['roomNumber']);
    final isRoom = readText(j['kind']) != null;
    return StayRequest(
      id: readText(j['id']) ?? '',
      when: StayWhen.read(j, room: isRoom),
      isRoom: isRoom,
      reference: readText(j['reservationRef']),
      guest: readText(guest['name']) ?? 'Guest',
      phone: readText(guest['phone']),
      hasAzaman: guest['hasAzaman'] != false,
      picture: readText(guest['profilePictureUrl']),
      people: readInt(j['partySize']),
      roomId: readText(room['id']),
      room: number == null
          ? null
          : [
              int.tryParse(number) == null ? number : 'Room $number',
              if (readText(room['roomType']) case final type?) typeName(type),
            ].join(', '),
      price: readCedis(j['amountGhs']),
      note: readText(j['note']),
      forGuest: readText(j['waitingFor']) == 'GUEST',
      answerBy: DateTime.tryParse(readText(j['answerBy']) ?? ''),
      other: OtherDates.read(j['otherDates'], room: isRoom),
    );
  }
}

/// A room and what the server says about it for some dates.
@immutable
class RoomForStay {
  const RoomForStay({
    required this.room,
    this.ready = false,
    this.bookable = false,
    this.why,
    this.price,
  });

  final Room room;

  /// Clean and empty now.
  final bool ready;

  /// Free for the dates that were asked.
  final bool bookable;
  final String? why;

  /// What those dates cost in it.
  final String? price;

  factory RoomForStay.fromJson(Json j) => RoomForStay(
    room: Room.fromJson(j),
    ready: j['ready'] == true,
    bookable: j['bookable'] == true,
    why: readText(j['notBookableText']),
    price: readCedis(j['stayPriceGhs']),
  );
}

/// An Azaman account, found by its AZM-ID.
typedef GuestAccount = ({String id, String name, String? picture});

/// Who takes the room: an account, or a name and maybe a phone number.
@immutable
class WalkInGuest {
  const WalkInGuest.account(GuestAccount this.account)
    : name = null,
      phone = null;
  const WalkInGuest.named(String this.name, {this.phone}) : account = null;

  final GuestAccount? account;
  final String? name;
  final String? phone;

  String get called => account?.name ?? name!;

  Json get sent => account != null
      ? {'customerId': int.tryParse(account!.id) ?? account!.id}
      : {'guestName': name, 'guestPhone': ?phone};
}

class DeskApi extends BusinessApi {
  DeskApi(super.client, super.businessId);

  Future<List<StayRequest>> waiting() async {
    final body = await read('/business-os/reservations/waiting');
    if (body['waiting'] is! List) {
      throw const FormatException('The requests did not come.');
    }
    return [
      for (final r in readList(body['waiting'], StayRequest.fromJson))
        if (r.id.isNotEmpty) r,
    ];
  }

  Future<void> accept(String id) =>
      patch('/reservations/${inPath(id)}/confirm', const {});

  Future<void> decline(String id, {String? reason}) =>
      patch('/reservations/${inPath(id)}/decline', {'reason': ?reason});

  /// For a day stay only the day is sent: the hotel's hours go with it.
  Future<void> offer(String id, StayWhen when, {String? message}) =>
      post('/business-os/reservations/${inPath(id)}/propose-reschedule', {
        'proposedStartDatetime': when.firstSent,
        'proposedEndDatetime': ?when.lastSent,
        'message': ?message,
      });

  Future<void> takeBack(String id) => post(
    '/business-os/reservations/${inPath(id)}/respond-reschedule',
    const {'accept': false},
  );

  /// Every room as it is for [when]: free or why not, and the price.
  Future<List<RoomForStay>> roomsFor(StayWhen when, {int? people}) async {
    final asked = [
      when.forDay
          ? 'day=${when.firstSent}'
          : 'from=${when.firstSent}&to=${when.lastSent}',
      if (people != null) 'guests=$people',
    ].join('&');
    final body = await read('/business-os/hotel/rooms?$asked');
    if (body['rooms'] is! List) {
      throw const FormatException('The rooms did not come.');
    }
    return readList(body['rooms'], RoomForStay.fromJson);
  }

  /// The rooms as they are now, with their usual prices.
  Future<List<RoomForStay>> roomsNow() async => readList(
    (await read('/business-os/hotel/rooms'))['rooms'],
    RoomForStay.fromJson,
  );

  /// Null when nobody has that AZM-ID.
  Future<GuestAccount?> guestById(String azamanId) async {
    try {
      final res = await client.get(
        '/marketplace/checkin/search?azamanId='
        '${Uri.encodeQueryComponent(azamanId.trim())}',
        headers: headers,
      );
      final who = readMap(readMap(jsonDecode(res.body))['customer']);
      final id = readText(who['id']);
      final name = readText(PersonName.of(who));
      if (id == null || name == null) {
        throw const FormatException('The guest did not come.');
      }
      return (id: id, name: name, picture: readText(who['profilePictureUrl']));
    } on ApiException catch (e) {
      // The server answers 400 for an AZM-ID nobody has.
      if (e.statusCode == 400 || e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// [nights] null is a room for the day. A transport success without
  /// the matching checked-in reservation is an uncertain write.
  Future<void> walkIn(
    WalkInGuest guest, {
    required String roomId,
    required int? nights,
    required int people,
    required String price,
    required DateTime arrivalDay,
    String? deposit,
  }) async {
    final answer = await post('/business-os/hotel/front-desk/walk-in', {
      ...guest.sent,
      'expectedTotalGhs': price,
      'expectedArrivalDay': DateTime.utc(
        arrivalDay.year,
        arrivalDay.month,
        arrivalDay.day,
      ).toIso8601String().substring(0, 10),
      'roomId': roomId,
      if (nights == null) 'stay': 'DAY' else 'nights': nights,
      'partySize': people,
      'depositGhs': ?deposit,
    });
    final row = readMap(answer['data']);
    final start = readTime(row['startDatetime'])?.toUtc();
    final end = readTime(row['endDatetime'])?.toUtc();
    final day = DateTime.utc(arrivalDay.year, arrivalDay.month, arrivalDay.day);
    final normalizedName = guest.name?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (readText(row['id']) == null ||
        row['businessProfileId'] != businessId ||
        row['serviceItemId'] != roomId ||
        row['status'] != 'CHECKED_IN' ||
        row['partySize'] != people ||
        row['kind'] != (nights == null ? 'DAY' : 'NIGHT') ||
        readText(row['customerId']) != guest.account?.id ||
        (guest.account == null && row['guestName'] != normalizedName) ||
        start == null ||
        end == null ||
        !end.isAfter(start) ||
        (nights == null
            ? start.isBefore(day) ||
                  end.isAfter(day.add(const Duration(days: 1)))
            : start != day || end != day.add(Duration(days: nights))) ||
        row['currency'] != 'GHS' ||
        readCedis(row['amountGhs']) != price ||
        (deposit == null
            ? row['depositGhs'] != null &&
                  readCedis(row['depositGhs']) != '0.00'
            : pesewasOf(readCedis(row['depositGhs'])) != pesewasOf(deposit))) {
      throw const FormatException('Walk-in confirmation does not match.');
    }
  }
}

final deskApiProvider = Provider.autoDispose.family<DeskApi, String>(
  (ref, businessId) => DeskApi(ref.watch(apiClientProvider), businessId),
);

final waitingProvider = FutureProvider.autoDispose
    .family<List<StayRequest>, String>(
      (ref, id) => ref.watch(deskApiProvider(id)).waiting(),
    );

/// Whoever may answer a request, as the server allows it.
const answerRights = {'reservations.manage', 'hotel.front_desk.manage'};
