import 'dart:async';
import 'dart:convert';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/client_telemetry.dart';

const _keys = {
  'frames',
  'slowFrames',
  'assistantOpened',
  'assistantSuggested',
  'assistantAccepted',
  'assistantFailed',
};

FrameTiming _frame({int build = 1000, int raster = 1000}) => FrameTiming(
  vsyncStart: 0,
  buildStart: 100,
  buildFinish: 100 + build,
  rasterStart: 100 + build,
  rasterFinish: 100 + build + raster,
  rasterFinishWallTime: 100 + build + raster,
);

User _user(String id) => User(
  id: id,
  username: id,
  email: '$id@example.test',
  token: 'token-$id',
  role: 'USER',
  azmBalance: 0,
  availableBalance: 0,
);

class _Auth extends AuthProvider {
  User? current;
  @override
  User? get user => current;

  void become(User? user) {
    current = user;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('batching', () {
    String? session;
    late List<Map<String, dynamic>> sent;
    late ClientTelemetry telemetry;
    setUp(() {
      session = 'a';
      sent = [];
      telemetry = ClientTelemetry(
        session: () => session,
        send: (body, stillCurrent) async {
          if (stillCurrent()) sent.add(body);
        },
      );
    });

    testWidgets('sends one batch a minute with exactly the agreed keys', (
      tester,
    ) async {
      telemetry
        ..recordFrames([_frame()]) // may predate the session: dropped
        ..recordFrames([_frame(), _frame(build: 17000), _frame(raster: 40000)])
        ..record(TelemetryCount.assistantOpened);
      await tester.pump(const Duration(seconds: 59));
      expect(sent, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(sent, [
        {
          'counts': {
            'frames': 3,
            'slowFrames': 2,
            'assistantOpened': 1,
            'assistantSuggested': 0,
            'assistantAccepted': 0,
            'assistantFailed': 0,
          },
        },
      ]);

      // Nothing happened, so nothing is sent and no timer is left running.
      await tester.pump(const Duration(minutes: 5));
      expect(sent, hasLength(1));

      telemetry.record(TelemetryCount.assistantFailed);
      await tester.pump(const Duration(minutes: 1));
      expect(sent, hasLength(2));
      expect((sent.last['counts'] as Map)['frames'], 0);
    });

    testWidgets('a frame is slow on build or raster work over 16.667 ms', (
      tester,
    ) async {
      telemetry
        ..recordFrames([_frame()])
        ..recordFrames([
          _frame(build: 16667, raster: 16667),
          _frame(build: 16668),
        ]);
      await tester.pump(ClientTelemetry.interval);
      expect((sent.single['counts'] as Map)['frames'], 2);
      expect((sent.single['counts'] as Map)['slowFrames'], 1);
    });

    testWidgets('counts stop at the server limit', (tester) async {
      telemetry
        ..record(TelemetryCount.frames, 99999)
        ..record(TelemetryCount.frames, 99999);
      await tester.pump(ClientTelemetry.interval);
      expect((sent.single['counts'] as Map)['frames'], 100000);
    });

    testWidgets('a changed session discards the old counts', (tester) async {
      telemetry.record(TelemetryCount.assistantOpened);
      await tester.pump(const Duration(seconds: 50));
      session = 'b';
      telemetry.record(TelemetryCount.assistantFailed);
      await tester.pump(const Duration(seconds: 59));
      expect(sent, isEmpty, reason: 'the new session waits its own minute');
      await tester.pump(const Duration(seconds: 1));
      expect((sent.single['counts'] as Map)['assistantOpened'], 0);
      expect((sent.single['counts'] as Map)['assistantFailed'], 1);
    });

    testWidgets('a change with no later activity also sends nothing', (
      tester,
    ) async {
      telemetry.record(TelemetryCount.assistantOpened);
      session = 'b';
      await tester.pump(const Duration(minutes: 3));
      session = null;
      telemetry
        ..record(TelemetryCount.assistantOpened)
        ..recordFrames([_frame()])
        ..recordFrames([_frame()]);
      await tester.pump(const Duration(minutes: 3));
      expect(sent, isEmpty);
    });

    testWidgets('a failed batch is not kept or sent again', (tester) async {
      var attempts = 0;
      final bodies = <Map<String, dynamic>>[];
      final failing = ClientTelemetry(
        session: () => 'a',
        send: (body, _) async {
          attempts++;
          bodies.add(body);
          throw StateError('offline');
        },
      )..record(TelemetryCount.assistantOpened);
      await tester.pump(const Duration(minutes: 5));
      expect(attempts, 1);
      failing.record(TelemetryCount.assistantAccepted);
      await tester.pump(ClientTelemetry.interval);
      expect((bodies.last['counts'] as Map)['assistantOpened'], 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a session that ends during a send withdraws the batch', (
      tester,
    ) async {
      final gate = Completer<void>();
      bool? allowed;
      final slow = ClientTelemetry(
        session: () => 'a',
        send: (_, stillCurrent) async {
          await gate.future;
          allowed = stillCurrent();
        },
      )..record(TelemetryCount.assistantOpened);
      await tester.pump(ClientTelemetry.interval);
      slow.discard(); // signed out and back in to the same account
      gate.complete();
      await tester.pump();
      expect(allowed, isFalse);
    });
  });

  group('in the app', () {
    late List<http.Request> requests;
    late _Auth auth;
    late http.Response reply;
    ProviderContainer container({bool? enabled = true}) {
      final api = ApiClient(
        client: MockClient((request) async {
          requests.add(request);
          return reply;
        }),
      );
      return ProviderContainer(
        overrides: [
          if (enabled != null)
            clientTelemetryEnabledProvider.overrideWithValue(enabled),
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => auth),
        ],
      );
    }

    setUp(() {
      requests = [];
      reply = http.Response('{}', 202);
      auth = _Auth()..current = _user('a');
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'token-a'});
    });

    test('is off unless the build asks for it', () {
      expect(AppConfig.clientTelemetryEnabled, isFalse);
      final c = container(enabled: null);
      addTearDown(c.dispose);
      expect(c.read(clientTelemetryProvider), isNull);
    });

    testWidgets('posts engine frame timings with the normal sign-in', (
      tester,
    ) async {
      final c = container();
      c.read(clientTelemetryProvider);
      final report =
          SchedulerBinding.instance.platformDispatcher.onReportTimings;
      report!([_frame()]);
      report([_frame(), _frame(build: 20000)]);
      await tester.pump(ClientTelemetry.interval);
      await tester.pump();

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), '${ApiClient.baseUrl}/telemetry/client');
      expect(request.url.path, '/api/telemetry/client');
      expect(request.headers['Authorization'], 'Bearer token-a');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body.keys, ['counts']);
      final counts = body['counts'] as Map<String, dynamic>;
      expect(counts.keys.toSet(), _keys);
      expect(counts.values, everyElement(isA<int>()));
      expect(counts['frames'], 2);
      expect(counts['slowFrames'], 1);

      // Frames after the app scope is gone (demo reset) count nowhere.
      c.dispose();
      report([_frame()]);
      report([_frame()]);
      await tester.pump(const Duration(minutes: 2));
      expect(requests, hasLength(1));
    });

    testWidgets('a refusal causes no refresh, prompt or second request', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': 'token-a',
        'refresh_token': 'refresh-a',
      });
      final c = container();
      for (final code in ['TOKEN_EXPIRED', 'PASSWORD_REQUIRED']) {
        requests.clear();
        reply = http.Response(jsonEncode({'code': code}), 401);
        c.read(clientTelemetryProvider)!.record(TelemetryCount.assistantOpened);
        await tester.pump(ClientTelemetry.interval);
        await tester.pump(const Duration(minutes: 2));
        expect(requests, hasLength(1), reason: code);
        expect(requests.single.url.path, '/api/telemetry/client');
      }
      c.dispose();
    });

    testWidgets('sign-out and sign-in to the same account starts empty', (
      tester,
    ) async {
      final c = container();
      final telemetry = c.read(clientTelemetryProvider)!
        ..record(TelemetryCount.assistantOpened);
      auth
        ..become(null)
        ..become(_user('a'));
      await tester.pump(const Duration(minutes: 2));
      expect(requests, isEmpty);
      telemetry.record(TelemetryCount.assistantFailed);
      await tester.pump(ClientTelemetry.interval);
      await tester.pump();
      final counts = jsonDecode(requests.single.body)['counts'] as Map;
      expect(counts['assistantOpened'], 0);
      expect(counts['assistantFailed'], 1);
      c.dispose();
    });

    testWidgets('nothing leaves without a token or in demo mode', (
      tester,
    ) async {
      final c = container();
      final telemetry = c.read(clientTelemetryProvider)!;
      FlutterSecureStorage.setMockInitialValues({});
      telemetry.record(TelemetryCount.assistantOpened);
      await tester.pump(ClientTelemetry.interval);
      await tester.pump();
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'token-a'});
      AppConfig.enableDemoMode();
      addTearDown(AppConfig.clearDemoModeOverrideForTest);
      telemetry.record(TelemetryCount.assistantOpened);
      await tester.pump(ClientTelemetry.interval);
      await tester.pump();
      expect(requests, isEmpty);
      c.dispose();
    });
  });
}
