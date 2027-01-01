// The conductor's phone without a signal: the day's list kept on the phone,
// taps and scans queued in order, sent when the signal returns, and the
// server's refusals handled once (never retried).

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/services/ride_crew_service.dart';

import '../support/ride_crew_fakes.dart';

void main() {
  late MemoryStore store;
  late FakeCrewService svc;
  late RideCrewController c;

  setUp(() {
    store = MemoryStore();
    svc = FakeCrewService([crewTrip()]);
    c = RideCrewController(svc, store: store, now: () => crewNow);
  });

  test('the list is kept on the phone and shown without a signal', () async {
    await c.load();
    expect(c.state.trips.single.seatsBooked, 4);
    expect(c.state.offline, isFalse);

    final again = RideCrewController(
      svc..online = false,
      store: store,
      now: () => crewNow,
    );
    await again.load();
    expect(again.state.offline, isTrue);
    expect(again.state.trips.single.passengers, hasLength(2));
    expect(again.state.downloadedAt, isNotNull);
  });

  test('a family scanned in the yard boards at once and is sent later, '
      'judged at the time it was scanned', () async {
    await c.load();
    svc.online = false;
    final out = await c.scan(crewPass('b-mother'), onTripId: 'trip-1');
    expect(out.boarded, isTrue);
    expect(out.message, contains('3A · 3B · 3C'));
    expect(c.state.trip('trip-1')!.seatsBoarded, 3);
    expect(c.state.queue, hasLength(1));
    expect(c.state.offline, isTrue);
    expect(svc.sent, isEmpty);

    // The same pass again is refused on the phone.
    final twice = await c.scan(crewPass('b-mother'), onTripId: 'trip-1');
    expect(twice.boarded, isFalse);
    expect(twice.message, startsWith('Already boarded'));
    expect(c.state.queue, hasLength(1));

    svc.online = true;
    await c.flush();
    expect(svc.sent, ['board:b-mother@${crewNow.toUtc().toIso8601String()}']);
    expect(c.state.queue, isEmpty);
    final p = c.state.trip('trip-1')!.passengers.first;
    expect(p.boardedHere, isFalse);
    expect(p.status, 'IN_PROGRESS');
  });

  test('an interrupted manifest save cannot admit a second scan', () async {
    await c.load();
    svc.online = false;
    final beforeScan = Map.of(store.data);
    await c.tap('trip-1', 'BOARDING');
    await c.scan(crewPass('b-mother'));

    // Keep the saved queue but restore the last downloaded list, as if the
    // phone stopped after the queue write and before the manifest write.
    store.data.addAll(beforeScan);
    final reopened = RideCrewController(svc, store: store, now: () => crewNow);
    await reopened.load();
    expect(reopened.state.trips.single.status, 'BOARDING');
    expect(reopened.state.trips.single.seatsBoarded, 3);
    expect((await reopened.scan(crewPass('b-mother'))).boarded, isFalse);
    expect(reopened.state.queue, hasLength(2));

    svc.online = true;
    await reopened.flush();
    expect(svc.sent, [
      'BOARDING',
      'board:b-mother@${crewNow.toUtc().toIso8601String()}',
    ]);
  });

  test('the queue survives the phone being closed', () async {
    await c.load();
    svc.online = false;
    await c.tap('trip-1', 'BOARDING');
    await c.scan(crewPass('b-2'), onTripId: 'trip-1');
    expect(c.state.queue, hasLength(2));

    svc.online = true;
    svc.trips = [crewTrip()]; // the server has not heard of either yet
    final reopened = RideCrewController(svc, store: store, now: () => crewNow);
    await reopened.load();
    expect(svc.sent, [
      'BOARDING',
      'board:b-2@${crewNow.toUtc().toIso8601String()}',
    ]);
    expect(reopened.state.queue, isEmpty);
  });

  test('taps go in order; a delay needs minutes and a reason', () async {
    await c.load();
    expect(await c.tap('trip-1', 'ARRIVED'), contains('cannot be marked'));
    expect(await c.tap('trip-1', 'DELAYED', minutes: 20), contains('why'));
    expect(
      await c.tap('trip-1', 'DELAYED', minutes: 0, reason: 'Traffic'),
      contains('minutes'),
    );

    svc.online = false;
    expect(await c.tap('trip-1', 'BOARDING'), isNull);
    expect(
      await c.tap('trip-1', 'DELAYED', minutes: 20, reason: 'Traffic'),
      isNull,
    );
    // Late while boarding stays boarding.
    expect(c.state.trip('trip-1')!.status, 'BOARDING');
    expect(await c.tap('trip-1', 'DEPARTED'), isNull);
    expect(c.state.trip('trip-1')!.status, 'DEPARTED');
    expect(crewNextSteps('DEPARTED'), ['ARRIVED']);

    svc.online = true;
    await c.flush();
    expect(svc.sent, ['BOARDING', 'DELAYED:20:Traffic', 'DEPARTED']);
    expect(c.state.notes.first, 'Boarding sent · 3 passengers told');
  });

  test(
    'a pass the server refuses is taken off boarded and the conductor is '
    'told; a pass already used counts as boarded; nothing is retried',
    () async {
      await c.load();
      svc.online = false;
      final bad = crewPass('b-mother');
      final used = crewPass('b-2');
      await c.scan(bad, onTripId: 'trip-1');
      await c.scan(used, onTripId: 'trip-1');
      svc.refuse[bad] = const RideCrewRefused(
        'Invalid QR signature.',
        code: 'QR_TOKEN_INVALID_SIGNATURE',
      );
      svc.refuse[used] = const RideCrewRefused(
        'Already used.',
        code: 'QR_TOKEN_ALREADY_USED',
      );
      svc.online = true;
      await c.flush();
      expect(c.state.queue, isEmpty);
      final t = c.state.trip('trip-1')!;
      expect(
        t.passengers.firstWhere((p) => p.bookingId == 'b-mother').boarded,
        isFalse,
      );
      expect(
        t.passengers.firstWhere((p) => p.bookingId == 'b-2').boarded,
        isTrue,
      );
      expect(
        c.state.notes.single,
        contains('Ama Mensah (3A · 3B · 3C) was not boarded'),
      );
    },
  );

  test('a tap the server no longer allows is dropped with a note', () async {
    await c.load();
    svc.refuse['DEPARTED'] = const RideCrewRefused(
      'The trip has already arrived.',
      code: 'STATUS_NOT_ALLOWED',
      statusCode: 409,
    );
    await c.tap('trip-1', 'DEPARTED');
    expect(c.state.queue, isEmpty);
    expect(c.state.notes.single, contains('Departed was not sent'));
  });

  test('scans that are not for this trip are refused on the phone', () async {
    await c.load();
    expect((await c.scan('hello')).message, 'This is not a boarding pass.');
    expect(
      (await c.scan(crewPass('b-2', tid: 'trip-9'))).message,
      contains('another trip'),
    );
    expect(
      (await c.scan(crewPass('b-zz'))).message,
      contains('Send them to the counter'),
    );
    expect(
      (await c.scan(
        crewPass('b-2', exp: crewNow.subtract(const Duration(minutes: 1))),
      )).message,
      contains('expired'),
    );
    expect(c.state.queue, isEmpty);
  });
}
