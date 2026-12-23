// Fakes for the conductor's phone: the phone's storage, the server and
// signed boarding passes.

import 'dart:convert';

import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/services/ride_crew_service.dart';

class MemoryStore implements RideCrewStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

/// The server, as far as the phone can tell.
class FakeCrewService implements RideCrewService {
  bool online = true;
  List<CrewTrip> trips;
  final sent = <String>[];

  /// eventId or token -> the refusal the server gives.
  final refuse = <String, RideCrewRefused>{};

  FakeCrewService(this.trips);

  @override
  Future<List<CrewTrip>> today(DateTime day) async {
    if (!online) throw const RideCrewUnreachable('no signal');
    return trips;
  }

  /// Counter tickets the server knows: booking ref -> code.
  final tickets = <String, String>{};

  /// The answer to a counter ticket is lost after it reached the server.
  bool loseTicketAnswer = false;
  int tripReads = 0;

  /// Runs while a trip's list is being read.
  void Function()? onTripRead;

  @override
  Future<CrewTrip> trip(String tripId) async {
    tripReads++;
    onTripRead?.call();
    if (!online) throw const RideCrewUnreachable('no signal');
    final t = trips.where((t) => t.id == tripId).firstOrNull;
    if (t == null) {
      throw const RideCrewRefused('Trip not found.', statusCode: 404);
    }
    return t;
  }

  @override
  Future<void> boardCounterTicket({
    required String bookingRef,
    required String code,
    required String bookingId,
    required String tripId,
  }) async {
    if (!online) throw const RideCrewUnreachable('no signal');
    final r = refuse[bookingRef];
    if (r != null) throw r;
    if (tickets[bookingRef] != code) {
      throw const RideCrewRefused(
        'No ticket matches that code.',
        code: 'TICKET_NOT_FOUND',
        statusCode: 404,
      );
    }
    sent.add('ticket:$bookingRef');
    if (loseTicketAnswer) throw const RideCrewUnreachable('no answer');
  }

  @override
  Future<int> status(CrewTap tap) async {
    if (!online) throw const RideCrewUnreachable('no signal');
    final r = refuse[tap.status];
    if (r != null) throw r;
    sent.add(
      '${tap.status}${tap.minutes == null ? '' : ':${tap.minutes}:${tap.reason}'}',
    );
    return 3;
  }

  @override
  Future<void> board(String token, DateTime scannedAt) async {
    if (!online) throw const RideCrewUnreachable('no signal');
    final r = refuse[token];
    if (r != null) throw r;
    sent.add(
      'board:${readBoardingPass(token)!.bookingId}@${scannedAt.toUtc().toIso8601String()}',
    );
  }
}

final crewNow = DateTime(2026, 12, 24, 5, 40);

String crewPass(String bid, {String tid = 'trip-1', DateTime? exp}) {
  final body = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'typ': 'TRANSIT_CHECKIN',
            'bid': bid,
            'tid': tid,
            'exp': (exp ?? crewNow.add(const Duration(minutes: 30)))
                .millisecondsSinceEpoch,
          }),
        ),
      )
      .replaceAll('=', '');
  return '$body.abcdef0123';
}

/// The trip with a walk-up passenger who bought at the counter.
CrewTrip crewTripWithCounterSale({String booking = 'CONFIRMED'}) {
  final t = crewTrip();
  return t.copyWith(
    passengers: [
      ...t.passengers,
      CrewPassenger.fromJson({
        'id': 'b-counter',
        'bookingRef': 'TRN-1A2B3C4D',
        'status': booking,
        'channel': 'COUNTER',
        'buyerName': 'Esi Owusu',
        'seats': [
          {'seatId': '9A'},
        ],
      }),
    ],
  );
}

CrewTrip crewTrip({String status = 'SCHEDULED'}) => CrewTrip.fromManifest({
  'trip': {
    'id': 'trip-1',
    'routeName': 'Accra–Kumasi express',
    'origin': 'Accra',
    'destination': 'Kumasi',
    'departureAt': DateTime(2026, 12, 24, 6).toUtc().toIso8601String(),
    'status': status,
  },
  'passengers': [
    {
      'id': 'b-mother',
      'bookingRef': 'TRN-AAA',
      'status': 'CONFIRMED',
      'paid': true,
      'passenger': {'displayName': 'Ama Mensah', 'azamanId': 'AZM-1'},
      'seats': [
        {'seatId': '3A', 'passengerName': 'Ama Mensah'},
        {'seatId': '3B', 'passengerName': 'Kofi Mensah'},
        {'seatId': '3C', 'passengerName': 'Esi Mensah'},
      ],
    },
    {
      'id': 'b-2',
      'bookingRef': 'TRN-BBB',
      'status': 'CONFIRMED',
      'passenger': {'displayName': 'Yaw Boateng'},
      'seats': [
        {'seatId': '7D'},
      ],
    },
  ],
});
