import 'dart:async';
import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../support/ride_crew_fakes.dart';

class _Client extends ApiClient {
  final seen = <String?>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    seen.add(headers?['x-azaman-business']);
    return http.Response('{"success":true,"manifests":[]}', 200);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    seen.add(headers?['x-azaman-business']);
    return http.Response('{"success":true,"passengersTold":1}', 200);
  }
}

class _Delayed extends FakeCrewService {
  _Delayed() : super([]);
  final response = Completer<List<CrewTrip>>();
  @override
  Future<List<CrewTrip>> today(DateTime day) => response.future;
}

void main() {
  test('a refused scan cannot produce a successful boarding notice', () async {
    final svc = FakeCrewService([crewTrip()]);
    final c = RideCrewController(svc, store: MemoryStore(), now: () => crewNow);
    await c.load();
    final pass = crewPass('b-mother');
    svc.refuse[pass] = const RideCrewRefused('Invalid pass');
    final refused = await c.scan(pass, onTripId: 'trip-1');
    expect(refused.boarded, isFalse);
    expect(refused.message, contains('not accepted'));
    svc.online = false;
    final queued = await c.scan(pass, onTripId: 'trip-1');
    expect(queued.pending, isTrue);
    expect(queued.message, contains('Awaiting confirmation'));
    c.dispose();
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  test('manifest, updates and boarding use the selected employer', () async {
    final client = _Client();
    final service = RideCrewService(client, workplaceId: 'biz-2');
    await service.today(crewNow);
    await service.status(
      CrewTap.status(tripId: 'trip', status: 'DEPARTED', at: crewNow),
    );
    await service.board('pass', crewNow);
    expect(client.seen, ['biz-2', 'biz-2', 'biz-2']);
    expect(
      () => RideCrewService(client, workplaceId: ' '),
      throwsFormatException,
    );
  });
  test(
    'offline passengers and queued actions belong to one worker at one employer',
    () async {
      SharedPreferences.setMockInitialValues({'ride_crew_queue': 'old'});
      const own = PrefsRideCrewStore(account: 'worker', workplace: 'first');
      expect(await own.read('ride_crew_queue'), isNull);
      final svc = FakeCrewService([crewTrip()]);
      final c = RideCrewController(svc, store: own, now: () => crewNow);
      await c.load();
      svc.online = false;
      await c.tap('trip-1', 'DEPARTED');
      expect(c.state.queue, hasLength(1));
      c.dispose();
      for (final other in const [
        PrefsRideCrewStore(account: 'worker', workplace: 'second'),
        PrefsRideCrewStore(account: 'other', workplace: 'first'),
        PrefsRideCrewStore(),
      ]) {
        final next = RideCrewController(svc, store: other, now: () => crewNow);
        await next.load();
        expect(next.state.trips, isEmpty);
        expect(next.state.queue, isEmpty);
        next.dispose();
      }
      final restored = RideCrewController(svc, store: own, now: () => crewNow);
      await restored.load();
      expect(restored.state.trips, hasLength(1));
      expect(restored.state.queue, hasLength(1));
      restored.dispose();
    },
  );
  test(
    'no-signal shift handover reconciles only server-confirmed passes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final trip = crewTrip();
      final svc = FakeCrewService([trip]);
      RideCrewController start(String worker) => RideCrewController(
        svc,
        store: PrefsRideCrewStore(account: worker, workplace: 'yard'),
        now: () => crewNow,
      );
      final first = start('first');
      await first.load();
      svc.online = false;
      for (final id in ['b-mother', 'b-2']) {
        expect((await first.scan(crewPass(id))).pending, isTrue);
      }
      first.dispose();
      final second = start('second');
      await second.load();
      expect(second.state.queue, isEmpty);
      expect(second.state.trips, isEmpty);
      svc.online = true;
      svc.trips = [
        trip.copyWith(
          passengers: [
            for (final p in trip.passengers)
              if (p.bookingId == 'b-mother')
                p.copyWith(status: 'IN_PROGRESS')
              else
                p,
          ],
        ),
      ];
      await second.load();
      expect((await second.scan(crewPass('b-mother'))).boarded, isFalse);
      expect(svc.sent, isEmpty);
      second.dispose();
      final recovered = start('first');
      await recovered.load();
      expect(svc.sent, ['board:b-2@${crewNow.toUtc().toIso8601String()}']);
      expect(recovered.state.queue, isEmpty);
      expect(recovered.state.trips.single.seatsBoarded, 4);
      recovered.dispose();
      svc.online = false;
      final reopened = start('first');
      await reopened.load();
      expect(reopened.state.queue, isEmpty);
      expect(reopened.state.trips.single.seatsBoarded, 4);
      reopened.dispose();
    },
  );

  test(
    'retry waits for the reconnect manifest before sending a scan',
    () async {
      final store = MemoryStore();
      final first = FakeCrewService([crewTrip()]);
      final initial = RideCrewController(
        first,
        store: store,
        now: () => crewNow,
      );
      await initial.load();
      first.online = false;
      await initial.scan(crewPass('b-mother'));
      initial.dispose();
      final svc = _Delayed();
      final next = RideCrewController(svc, store: store, now: () => crewNow);
      final pending = next.load();
      await Future<void>.delayed(Duration.zero);
      expect(next.state.queue, hasLength(1));
      await next.reconnect();
      await next.flush();
      expect(svc.sent, isEmpty);
      svc.response.complete([crewTrip()]);
      await pending;
      expect(svc.sent, hasLength(1));
      expect(next.state.queue, isEmpty);
      next.dispose();
    },
  );

  test(
    'a late passenger response cannot revive the previous workplace',
    () async {
      final svc = _Delayed();
      final c = RideCrewController(
        svc,
        store: MemoryStore(),
        now: () => crewNow,
      );
      final load = c.load();
      await Future<void>.delayed(Duration.zero);
      c.dispose();
      svc.response.complete([crewTrip()]);
      await load;
      expect(svc.sent, isEmpty);
    },
  );
}
