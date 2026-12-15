// The sign-up never claims success before the server confirms, and keeps
// nothing on the phone that the server did not confirm.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/services/api_client.dart';

class _FakeRepo implements EarlyAccessRepository {
  _FakeRepo(this.onJoin);
  final Future<void> Function(LaunchFeature) onJoin;
  final List<LaunchFeature> sent = [];

  @override
  Future<void> join(LaunchFeature feature) {
    sent.add(feature);
    return onJoin(feature);
  }
}

class _FakeApi extends ApiClient {
  _FakeApi(this.answer);
  final Future<http.Response> Function(String, Map<String, dynamic>) answer;
  String? lastEndpoint;
  Map<String, dynamic>? lastBody;

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    lastEndpoint = endpoint;
    lastBody = body;
    return answer(endpoint, body);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  ProviderContainer containerWith(EarlyAccessRepository repo) {
    final c = ProviderContainer(
      overrides: [earlyAccessRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  SignupPhase phase(ProviderContainer c, LaunchFeature f) =>
      c.read(earlyAccessSignupProvider).phaseOf(f);

  test('words are exactly the owner-approved ones', () {
    expect(EarlyAccessCopy.notifyMe, 'Notify me');
    expect(EarlyAccessCopy.saving, 'Saving…');
    expect(EarlyAccessCopy.onTheList, "You're on the list");
    expect(EarlyAccessCopy.failed, 'Could not save. Try again.');
  });

  test('saving until the server answers, joined only after', () async {
    final gate = Completer<void>();
    final repo = _FakeRepo((_) => gate.future);
    final c = containerWith(repo);
    expect(phase(c, LaunchFeature.susu), SignupPhase.idle);

    final done = c
        .read(earlyAccessSignupProvider.notifier)
        .join(LaunchFeature.susu);
    expect(phase(c, LaunchFeature.susu), SignupPhase.saving);
    await Future<void>.delayed(Duration.zero);
    expect(phase(c, LaunchFeature.susu), SignupPhase.saving);

    gate.complete();
    await done;
    expect(phase(c, LaunchFeature.susu), SignupPhase.joined);
    expect(repo.sent, [LaunchFeature.susu]);
    // Other features are untouched.
    expect(phase(c, LaunchFeature.bills), SignupPhase.idle);
  });

  test('a second tap while saving sends nothing more', () async {
    final gate = Completer<void>();
    final repo = _FakeRepo((_) => gate.future);
    final c = containerWith(repo);
    final n = c.read(earlyAccessSignupProvider.notifier);
    final first = n.join(LaunchFeature.save);
    await n.join(LaunchFeature.save);
    expect(repo.sent, hasLength(1));
    gate.complete();
    await first;
  });

  test('a failure says failed, stores nothing, and can be retried', () async {
    var calls = 0;
    final repo = _FakeRepo((_) async {
      calls++;
      if (calls == 1) throw StateError('route absent');
    });
    final c = containerWith(repo);
    final n = c.read(earlyAccessSignupProvider.notifier);

    await n.join(LaunchFeature.bills);
    expect(phase(c, LaunchFeature.bills), SignupPhase.failed);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kEarlyAccessConfirmedKey), isNull);

    await n.join(LaunchFeature.bills);
    expect(phase(c, LaunchFeature.bills), SignupPhase.joined);
    expect(prefs.getString(kEarlyAccessConfirmedKey), '["bills"]');
  });

  test('only confirmed ids are read back as joined', () async {
    SharedPreferences.setMockInitialValues({
      kEarlyAccessConfirmedKey: '["susu","bogus"]',
    });
    final c = containerWith(_FakeRepo((_) async {}));
    c.read(earlyAccessSignupProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(phase(c, LaunchFeature.susu), SignupPhase.joined);
    expect(phase(c, LaunchFeature.save), SignupPhase.idle);
  });

  group('the API repository', () {
    test('posts the feature id and completes on a 2xx', () async {
      final api = _FakeApi((_, __) async => http.Response('{}', 201));
      await ApiEarlyAccessRepository(api).join(LaunchFeature.walletTools);
      expect(api.lastEndpoint, '/early-access');
      expect(api.lastBody, {'feature': 'wallet-tools'});
    });

    test('a missing route (404) is a failure, never a success', () async {
      final api = _FakeApi((_, __) async => http.Response('nope', 404));
      expect(
        ApiEarlyAccessRepository(api).join(LaunchFeature.save),
        throwsA(isA<StateError>()),
      );
      final c = containerWith(ApiEarlyAccessRepository(api));
      await c.read(earlyAccessSignupProvider.notifier).join(LaunchFeature.save);
      expect(phase(c, LaunchFeature.save), SignupPhase.failed);
    });

    test('an exception from the client is a failure', () async {
      final api = _FakeApi(
        (_, __) async =>
            throw ApiException(message: 'route not found', statusCode: 404),
      );
      final c = containerWith(ApiEarlyAccessRepository(api));
      await c.read(earlyAccessSignupProvider.notifier).join(LaunchFeature.send);
      expect(phase(c, LaunchFeature.send), SignupPhase.failed);
    });
  });
}
