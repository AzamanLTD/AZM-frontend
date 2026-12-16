// The sign-up never claims success before the server confirms, and keeps
// nothing on the phone that the server did not confirm.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/services/api_client.dart';

class _FakeRepo implements EarlyAccessRepository {
  _FakeRepo(this.onJoin, {this.onMine});
  final Future<void> Function(LaunchFeature) onJoin;
  final Future<Set<LaunchFeature>> Function()? onMine;
  final List<LaunchFeature> sent = [];
  final List<EarlyAccessContact?> contacts = [];

  @override
  Future<void> join(LaunchFeature feature, {EarlyAccessContact? contact}) {
    sent.add(feature);
    contacts.add(contact);
    return onJoin(feature);
  }

  @override
  Future<Set<LaunchFeature>> mine() =>
      onMine?.call() ?? Future.value(<LaunchFeature>{});
}

class _FakeApi extends ApiClient {
  _FakeApi(this.answer, {this.onGet});
  final Future<http.Response> Function(String, Map<String, dynamic>) answer;
  final Future<http.Response> Function(String)? onGet;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) => onGet!(endpoint);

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

  ProviderContainer containerWith(
    EarlyAccessRepository repo, {
    bool signedIn = true,
  }) {
    final c = ProviderContainer(
      overrides: [
        earlyAccessRepositoryProvider.overrideWithValue(repo),
        earlyAccessSignedInProvider.overrideWithValue(signedIn),
      ],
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

  test('signed out: a missing or unusable contact sends nothing', () async {
    final repo = _FakeRepo((_) async {});
    final c = containerWith(repo, signedIn: false);
    final n = c.read(earlyAccessSignupProvider.notifier);
    await n.join(LaunchFeature.save);
    expect(phase(c, LaunchFeature.save), SignupPhase.badContact);
    await n.join(LaunchFeature.save, contactText: 'not a contact');
    expect(phase(c, LaunchFeature.save), SignupPhase.badContact);
    expect(repo.sent, isEmpty);
    await n.join(LaunchFeature.save, contactText: ' +233 24 123 4567 ');
    expect(phase(c, LaunchFeature.save), SignupPhase.joined);
    expect(repo.contacts.single?.phone, '+233241234567');
    // The contact is never kept on the phone.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().join(), isNot(contains('233')));
    expect(prefs.getString(kEarlyAccessConfirmedKey), '["save"]');
  });

  test('a server that rejects the contact says check it, not saved', () async {
    final repo = _FakeRepo(
      (_) async => throw const EarlyAccessContactRejected(),
    );
    final c = containerWith(repo);
    await c.read(earlyAccessSignupProvider.notifier).join(LaunchFeature.save);
    expect(phase(c, LaunchFeature.save), SignupPhase.badContact);
  });

  test('signed in: the member\'s own lists come from the server', () async {
    final c = containerWith(
      _FakeRepo(
        (_) async {},
        onMine: () async => {LaunchFeature.susu, LaunchFeature.walletTools},
      ),
    );
    c.read(earlyAccessSignupProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(phase(c, LaunchFeature.susu), SignupPhase.joined);
    expect(phase(c, LaunchFeature.walletTools), SignupPhase.joined);
    expect(phase(c, LaunchFeature.save), SignupPhase.idle);
  });

  test('signed in but offline: the phone keeps what it knew', () async {
    SharedPreferences.setMockInitialValues({
      kEarlyAccessConfirmedKey: '["bills"]',
    });
    final c = containerWith(
      _FakeRepo((_) async {}, onMine: () async => throw StateError('offline')),
    );
    c.read(earlyAccessSignupProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(phase(c, LaunchFeature.bills), SignupPhase.joined);
  });

  test('signed out: /mine is never asked', () async {
    var asked = false;
    final c = containerWith(
      _FakeRepo(
        (_) async {},
        onMine: () async {
          asked = true;
          return <LaunchFeature>{};
        },
      ),
      signedIn: false,
    );
    c.read(earlyAccessSignupProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asked, isFalse);
  });

  test(
    'reading the sign-up provider in a demo session never throws before build ends',
    () async {
      // In a demo session the first load step has nothing to await, so it used
      // to touch `state` while build() was still running (a StateError).
      AppConfig.enableDemoMode();
      addTearDown(AppConfig.clearDemoModeOverrideForTest);
      final c = containerWith(_FakeRepo((_) async {}), signedIn: false);

      expect(
        c.read(earlyAccessSignupProvider).phaseOf(LaunchFeature.save),
        SignupPhase.idle,
      );
      // Let the deferred load run; it must not throw either.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        c.read(earlyAccessSignupProvider).phaseOf(LaunchFeature.save),
        SignupPhase.idle,
      );
    },
  );

  group('contact parsing', () {
    test('email and phone, nothing else', () {
      expect(EarlyAccessContact.parse(' A@B.co ')?.email, 'a@b.co');
      expect(EarlyAccessContact.parse('024 123 4567')?.phone, '0241234567');
      expect(
        EarlyAccessContact.parse('+233(24)1234567')?.phone,
        '+233241234567',
      );
      expect(EarlyAccessContact.parse(''), isNull);
      expect(EarlyAccessContact.parse('a@b'), isNull);
      expect(EarlyAccessContact.parse('12345'), isNull);
      expect(EarlyAccessContact.parse('abc'), isNull);
    });
  });

  group('the API repository', () {
    const ok201 =
        '{"success":true,"feature":"save","joinedAt":"2026-12-15T00:00:00.000Z","alreadyJoined":false}';
    const ok200 =
        '{"success":true,"feature":"save","joinedAt":"2026-12-15T00:00:00.000Z","alreadyJoined":true}';

    test(
      'posts to /early-access with the server name; 201 is joined',
      () async {
        final api = _FakeApi((_, __) async => http.Response(ok201, 201));
        await ApiEarlyAccessRepository(api).join(LaunchFeature.walletTools);
        expect(api.lastEndpoint, '/early-access');
        expect(api.lastBody, {'feature': 'wallet_tools'});
      },
    );

    test('alreadyJoined (200) is a success too', () async {
      final api = _FakeApi((_, __) async => http.Response(ok200, 200));
      final c = containerWith(ApiEarlyAccessRepository(api));
      await c.read(earlyAccessSignupProvider.notifier).join(LaunchFeature.save);
      expect(phase(c, LaunchFeature.save), SignupPhase.joined);
    });

    test('sends the email or phone when given', () async {
      final api = _FakeApi((_, __) async => http.Response(ok201, 201));
      await ApiEarlyAccessRepository(
        api,
      ).join(LaunchFeature.save, contact: EarlyAccessContact.parse('a@b.co'));
      expect(api.lastBody, {'feature': 'save', 'email': 'a@b.co'});
    });

    test(
      'a 2xx that is not the server\'s success body is not a join',
      () async {
        for (final body in ['', '<html>', '{}', '{"success":false}']) {
          final api = _FakeApi((_, __) async => http.Response(body, 200));
          expect(
            ApiEarlyAccessRepository(api).join(LaunchFeature.save),
            throwsA(isA<StateError>()),
            reason: body,
          );
        }
      },
    );

    test(
      '400 CONTACT_REQUIRED / INVALID_* mean the contact was rejected',
      () async {
        for (final code in [
          'CONTACT_REQUIRED',
          'INVALID_EMAIL',
          'INVALID_PHONE',
        ]) {
          final api = _FakeApi(
            (_, __) async =>
                throw ApiException(message: 'x', statusCode: 400, code: code),
          );
          expect(
            ApiEarlyAccessRepository(api).join(LaunchFeature.save),
            throwsA(isA<EarlyAccessContactRejected>()),
            reason: code,
          );
        }
      },
    );

    test('UNKNOWN_FEATURE, 429, 503 and 500 are failures', () async {
      for (final e in [
        ApiException(message: 'x', statusCode: 400, code: 'UNKNOWN_FEATURE'),
        ApiException(message: 'x', statusCode: 429),
        ApiException(message: 'x', statusCode: 503, code: 'NOT_INSTALLED'),
        ApiException(message: 'x', statusCode: 500),
      ]) {
        final api = _FakeApi((_, __) async => throw e);
        final c = containerWith(ApiEarlyAccessRepository(api));
        await c
            .read(earlyAccessSignupProvider.notifier)
            .join(LaunchFeature.save);
        expect(phase(c, LaunchFeature.save), SignupPhase.failed);
      }
    });

    test('a missing route (404) is a failure, never a success', () async {
      final api = _FakeApi((_, __) async => http.Response('nope', 404));
      expect(
        ApiEarlyAccessRepository(api).join(LaunchFeature.save),
        throwsA(isA<StateError>()),
      );
    });

    test('mine reads GET /early-access/mine and maps server names', () async {
      final api = _FakeApi(
        (_, __) async => http.Response('', 200),
        onGet: (path) async {
          expect(path, '/early-access/mine');
          return http.Response(
            '{"success":true,"features":["save","wallet_tools","bogus"],'
            '"joined":[{"feature":"save","joinedAt":"2026-12-15T00:00:00.000Z"}]}',
            200,
          );
        },
      );
      expect(await ApiEarlyAccessRepository(api).mine(), {
        LaunchFeature.save,
        LaunchFeature.walletTools,
      });
    });

    test('mine with a bad body or an error throws', () async {
      final bad = _FakeApi(
        (_, __) async => http.Response('', 200),
        onGet: (_) async => http.Response('{"success":true}', 200),
      );
      expect(ApiEarlyAccessRepository(bad).mine(), throwsA(isA<StateError>()));
    });
  });
}
