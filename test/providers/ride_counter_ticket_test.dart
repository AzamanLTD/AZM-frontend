// A ticket sold at the counter, scanned by the conductor: online only, checked
// against this trip's own list for the workplace in use, and its code never
// kept on the phone.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart';

import '../support/ride_crew_fakes.dart';

const _ref = 'TRN-1A2B3C4D';
const _code = 'K7PQ2M';
const _qr = 'AZT1.$_ref.$_code';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a counter ticket is read as the server reads it', () {
    expect(readCounterTicket(_qr), (bookingRef: _ref, code: _code));
    expect(readCounterTicket(' ${_qr.toLowerCase()} '), (
      bookingRef: _ref,
      code: _code,
    ));
    for (final bad in [
      _ref,
      'AZT1.$_ref',
      '$_qr.x',
      'AZT2.$_ref.$_code',
      'AZT1.TRN-XYZ.$_code',
      '{"token":"$_qr"}',
      '',
    ]) {
      expect(readCounterTicket(bad), isNull, reason: bad);
    }
  });

  test('today\'s long ticket number is read, scanned or typed', () {
    const long = 'AZM-20261225-123456789';
    expect(readCounterTicket('AZT1.$long.$_code'), (
      bookingRef: long,
      code: _code,
    ));
    expect(readCounterTicket('AZT1.AZM-2026-1.$_code'), isNull);
    for (final typed in [
      long,
      ' azm 20261225 123456789 ',
      '20261225-123456789',
      '20261225123456789',
    ]) {
      expect(readTicketReference(typed), long, reason: typed);
    }
    for (final typed in [_ref, 'trn1a2b3c4d', '1a2b 3c4d']) {
      expect(readTicketReference(typed), _ref, reason: typed);
    }
    for (final typed in ['', 'AZM-', '2026122512345678', 'TRN-XYZ']) {
      expect(readTicketReference(typed), isNull, reason: typed);
    }
  });

  group('scanning', () {
    late MemoryStore store;
    late FakeCrewService svc;
    late RideCrewController c;

    setUp(() async {
      store = MemoryStore();
      svc = FakeCrewService([crewTripWithCounterSale()])..tickets[_ref] = _code;
      c = RideCrewController(svc, store: store, now: () => crewNow);
      await c.load();
    });

    CrewPassenger passenger() => c.state
        .trip('trip-1')!
        .passengers
        .firstWhere((p) => p.bookingId == 'b-counter');

    void nothingKept() {
      expect(c.state.queue, isEmpty);
      expect(c.state.notes.join(), isNot(contains(_code)));
      expect(store.data.values.join(), isNot(contains(_code)));
    }

    test('boards when the server confirms, and keeps no code', () async {
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.boarded, isTrue);
      expect(out.pending, isFalse);
      expect(out.message, 'Boarded: 9A');
      expect(svc.sent, ['ticket:$_ref']);
      expect(passenger().status, 'IN_PROGRESS');
      nothingKept();
    });

    test('a ticket sold since the list was downloaded is found', () async {
      svc.trips = [crewTrip()];
      await c.load();
      svc.trips = [crewTripWithCounterSale()];
      expect((await c.scan(_qr, onTripId: 'trip-1')).boarded, isTrue);
    });

    test('without a signal nobody boards and nothing is queued', () async {
      svc.online = false;
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.boarded, isFalse);
      expect(out.message, contains('needs a signal'));
      expect(passenger().boarded, isFalse);
      expect(c.state.offline, isTrue);
      nothingKept();
      svc.online = true;
      await c.flush();
      expect(svc.sent, isEmpty);
    });

    test('a ticket that is not on this trip is never sent', () async {
      // On the phone's saved list, but no longer on the server's.
      svc.trips = [crewTrip()];
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.boarded, isFalse);
      expect(out.message, contains('not on this trip'));
      expect(svc.sent, isEmpty);
      nothingKept();
    });

    test('a trip the workplace does not have is never sent', () async {
      svc.trips = [];
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.message, 'Trip not found. Nobody was boarded.');
      expect(svc.sent, isEmpty);
    });

    test('no trip open, or an unreadable ticket, asks nothing', () async {
      expect((await c.scan(_qr)).message, contains('Open the trip'));
      expect(
        (await c.scan('AZT1.$_ref', onTripId: 'trip-1')).message,
        contains('cannot be read'),
      );
      expect(svc.tripReads, 0);
    });

    test('changing workplace during the check sends nothing', () async {
      svc.onTripRead = c.dispose;
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.boarded, isFalse);
      expect(out.message, 'Workplace changed.');
      expect(svc.sent, isEmpty);
    });

    test('a wrong code is refused and boards nobody', () async {
      final out = await c.scan('AZT1.$_ref.AAAAAA', onTripId: 'trip-1');
      expect(out.boarded, isFalse);
      expect(out.message, contains('No ticket matches'));
      expect(passenger().boarded, isFalse);
    });

    test('a copied ticket does not board a second person', () async {
      svc.trips = [crewTripWithCounterSale(booking: 'IN_PROGRESS')];
      final listed = await c.scan(_qr, onTripId: 'trip-1');
      expect(listed.boarded, isFalse);
      expect(listed.message, 'Already boarded: 9A.');
      expect(svc.sent, isEmpty);

      // Another conductor boards them between the check and the request.
      svc.trips = [crewTripWithCounterSale()];
      svc.refuse[_ref] = const RideCrewRefused(
        'This passenger is already boarded.',
        code: 'ALREADY_BOARDED',
        statusCode: 409,
      );
      final raced = await c.scan(_qr, onTripId: 'trip-1');
      expect(raced.boarded, isFalse);
      expect(raced.message, 'Already boarded: 9A.');
      expect(passenger().status, 'IN_PROGRESS');
    });

    test('a lost answer is not shown as boarded or retried', () async {
      svc.loseTicketAnswer = true;
      final out = await c.scan(_qr, onTripId: 'trip-1');
      expect(out.boarded, isFalse);
      expect(out.message, contains('No clear answer'));
      expect(passenger().boarded, isFalse);
      nothingKept();
      await c.flush();
      expect(svc.sent, ['ticket:$_ref']);
    });

    test('a signed pass still boards offline and waits to be sent', () async {
      svc.online = false;
      final out = await c.scan(crewPass('b-2'), onTripId: 'trip-1');
      expect(out.pending, isTrue);
      expect(c.state.queue, hasLength(1));
      expect(svc.tripReads, 0);
    });
  });

  group('the requests', () {
    late List<http.Request> seen;
    late Map<String, dynamic> answer;
    late RideCrewService svc;

    setUp(() {
      seen = [];
      svc = RideCrewService(
        ApiClient(
          client: MockClient((r) async {
            seen.add(r);
            return http.Response.bytes(
              utf8.encode(jsonEncode(answer)),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
        workplaceId: 'biz-2',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async => null,
          );
    });

    Future<void> board() => svc.boardCounterTicket(
      bookingRef: _ref,
      code: _code,
      bookingId: 'b-counter',
      tripId: 'trip-1',
    );

    test('both name the workplace; the ticket is only in the body', () async {
      answer = {'success': true, 'manifest': crewTrip().toJson()};
      expect((await svc.trip('trip-1')).passengers, hasLength(2));
      answer = {
        'success': true,
        'booking': {
          'id': 'b-counter',
          'tripId': 'trip-1',
          'status': 'IN_PROGRESS',
        },
      };
      await board();
      expect(seen.first.url.path, endsWith('/transit/manifests/trip-1'));
      expect(seen.last.url.path, endsWith('/transit/manifests/board-ticket'));
      expect(jsonDecode(seen.last.body), {'bookingRef': _ref, 'code': _code});
      for (final r in seen) {
        expect(r.headers['x-azaman-business'], 'biz-2');
        expect('${r.url}', isNot(contains(_code)));
      }
    });

    test('a list for another trip is not this trip\'s list', () async {
      answer = {'success': true, 'manifest': crewTrip().toJson()};
      await expectLater(
        svc.trip('trip-9'),
        throwsA(isA<RideCrewUnreachable>()),
      );
    });

    test('a success that does not name this boarding is no answer', () async {
      for (final booking in [
        null,
        {'id': 'other', 'tripId': 'trip-1', 'status': 'IN_PROGRESS'},
        {'id': 'b-counter', 'tripId': 'trip-9', 'status': 'IN_PROGRESS'},
        {'id': 'b-counter', 'tripId': 'trip-1', 'status': 'CONFIRMED'},
      ]) {
        answer = {'success': true, 'booking': booking};
        await expectLater(board(), throwsA(isA<RideCrewUnreachable>()));
      }
    });
  });
}
