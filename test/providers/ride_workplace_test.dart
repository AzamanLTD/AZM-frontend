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
