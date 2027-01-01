// Opening the app on a stored session.
//
// Only the server can end a session. No network and a server fault keep the
// person signed in, without claiming a balance; 401 and 403 sign them out.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/splash_screen.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/services/session_reconfirm.dart';
import 'package:azaman/services/version_gate_service.dart';
import 'package:azaman/widgets/azaman_connectivity_banner.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

late Map<String, String> _stored;

void _useStorage(Map<String, String> values) {
  _stored = values;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        final key = call.arguments['key'] as String?;
        switch (call.method) {
          case 'read':
            return _stored[key];
          case 'write':
            _stored[key!] = call.arguments['value'] as String;
          case 'delete':
            _stored.remove(key);
        }
        return null;
      });
}

Map<String, String> _signedIn() => {
  'auth_token': 'tok-u1',
  'refresh_token': 'refresh-u1',
  'user_id': 'u1',
  'user_role': 'user',
  'session_profile': jsonEncode({
    'id': 'u1',
    'username': 'ama',
    'displayName': 'Ama Mensah',
  }),
};

http.Response _json(Object body, int status) =>
    http.Response(jsonEncode(body), status);

http.Response _profile() => _json({
  'data': {
    'id': 'u1',
    'username': 'ama',
    'displayName': 'Ama Mensah',
    'email': 'ama@example.com',
    'role': 'USER',
    'availableBalance': 120.5,
  },
}, 200);

final _storedUser = User(
  id: 'u1',
  username: '',
  email: '',
  token: 'tok-u1',
  role: 'user',
);

final _refProbe = Provider<Ref>((ref) => ref);

typedef _Reply = Future<http.Response> Function(http.Request request);

(AuthProvider, ProviderContainer) _auth(_Reply reply) {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final auth = AuthProvider(
    ref: container.read(_refProbe),
    client: ApiClient(client: MockClient(reply)),
  );
  return (auth, container);
}

class _SeenIntro extends IntroStore {
  const _SeenIntro();
  @override
  Future<bool> hasSeenIntro() async => true;
}

late GoRouter _router;
String _place() => _router.routerDelegate.currentConfiguration.uri.path;

Future<void> _pass(WidgetTester tester, Duration time) async {
  const step = Duration(milliseconds: 100);
  for (var t = Duration.zero; t < time; t += step) {
    await tester.pump(step);
  }
}

/// The version check, with the oldest version the server still takes.
VersionGateService _gate({String oldest = '0.0.1', Duration? after}) =>
    VersionGateService(
      client: MockClient((_) async {
        if (after != null) await Future<void>.delayed(after);
        return _json({
          'versionGate': {'minVersion': oldest},
        }, 200);
      }),
    );

/// Pumps the real start-up page and returns the address it leaves for.
Future<(String, AuthProvider)> _boot(
  WidgetTester tester,
  _Reply reply, {
  VersionGateService? gate,
  Duration wait = const Duration(seconds: 10),
}) async {
  final client = ApiClient(client: MockClient(reply));
  late AuthProvider auth;
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => SplashScreen(
          introStore: const _SeenIntro(),
          versionGate: gate ?? _gate(),
        ),
      ),
      GoRoute(
        path: AzRoutes.shell,
        builder: (_, __) => const Scaffold(body: Text('SHELL')),
      ),
      GoRoute(
        path: AzRoutes.login,
        builder: (_, __) => const Scaffold(body: Text('LOGIN')),
      ),
      GoRoute(
        path: AzRoutes.onboarding,
        builder: (_, __) => const Scaffold(body: Text('SETUP')),
      ),
      GoRoute(
        path: AzRoutes.forceUpdate,
        builder: (_, __) => const Scaffold(body: Text('UPDATE')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(client),
        connectivityProvider.overrideWith((_) => Stream.value(true)),
        authProvider.overrideWith((_) => auth = AuthProvider(client: client)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => AzamanConnectivityBanner(child: child!),
      ),
    ),
  );
  await _pass(tester, wait);
  _router = router;
  return (router.routerDelegate.currentConfiguration.uri.path, auth);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppConfig.clearDemoModeOverrideForTest();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthGuard.isAuthenticated = false;
    _useStorage(_signedIn());
    PackageInfo.setMockInitialValues(
      appName: 'Azaman',
      packageName: 'azaman',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  tearDown(() => AuthGuard.isAuthenticated = false);

  test(
    'resumed setup belongs to this member until the server confirms it',
    () async {
      final (auth, _) = _auth((_) async => _profile());
      await PendingIdentity.remember('u1', {'handleChosen': true});
      await auth.resumeStoredSession(_storedUser);
      expect(AuthGuard.requiredSetup, {
        'identityRequired': true,
        'handleChosen': true,
        'phoneVerified': false,
      });
      await PendingIdentity.clear('another');
      expect(AuthGuard.requiredSetup, isNotNull);
      await PendingIdentity.remember('u1', {
        'handleChosen': true,
        'phoneVerified': true,
      });
      expect(AuthGuard.requiredSetup?['phoneVerified'], isTrue);
      await PendingIdentity.clear('u1');
      expect(AuthGuard.requiredSetup, isNull);
      await PendingIdentity.remember('u1', {'handleChosen': true});
      AuthGuard.isAuthenticated = false;
      AuthGuard.isAuthenticated = true;
      expect(AuthGuard.requiredSetup, isNull);
    },
  );

  final outOfReach = <String, _Reply>{
    'no network': (_) async => throw http.ClientException('no network'),
    'a 500': (_) async => _json({'message': 'boom'}, 500),
    'a 503 with no JSON': (_) async => http.Response('<html/>', 503),
    'an expired token and no network for the refresh': (request) async =>
        request.url.path.endsWith('/auth/refresh')
        ? throw http.ClientException('no network')
        : _json({'code': 'TOKEN_EXPIRED'}, 401),
    'an expired token and a 500 from the refresh': (request) async =>
        request.url.path.endsWith('/auth/refresh')
        ? _json({'message': 'boom'}, 500)
        : _json({'code': 'TOKEN_EXPIRED'}, 401),
  };

  group('the person stays signed in after', () {
    for (final entry in outOfReach.entries) {
      test(entry.key, () async {
        final (auth, container) = _auth(entry.value);

        expect(await auth.checkAuthStatus(), isTrue);
        expect(auth.sessionUnconfirmed, isTrue);
        expect(_stored['auth_token'], 'tok-u1');
        expect(_stored['refresh_token'], 'refresh-u1');

        await auth.resumeStoredSession(_storedUser);
        expect(auth.status, AuthStatus.authenticated);
        expect(AuthGuard.isAuthenticated, isTrue);
        expect(auth.user?.profileName, 'Ama Mensah');

        // No balance is claimed: the amount shows the waiting state.
        expect(
          container.read(balanceReadinessProvider),
          isNot(BalanceReadiness.loaded),
        );
      });
    }
  });

  group('the person is signed out after', () {
    for (final status in [401, 403]) {
      test('a $status', () async {
        final (auth, _) = _auth((_) async => _json({'message': 'no'}, status));
        expect(await auth.checkAuthStatus(), isFalse);
        expect(auth.user, isNull);
        expect(auth.status, AuthStatus.unauthenticated);
        expect(auth.sessionUnconfirmed, isFalse);
        expect(AuthGuard.isAuthenticated, isFalse);
        // Nothing is left to reopen at the next start without a network.
        expect(_stored, isEmpty);
      });
    }

    test('an expired token whose refresh is refused', () async {
      final (auth, _) = _auth(
        (request) async => request.url.path.endsWith('/auth/refresh')
            ? _json({'code': 'REFRESH_INVALID'}, 401)
            : _json({'code': 'TOKEN_EXPIRED'}, 401),
      );
      expect(await auth.checkAuthStatus(), isFalse);
      expect(_stored, isEmpty);
    });

    test('no stored session, without asking the server', () async {
      _useStorage({});
      var asked = false;
      final (auth, _) = _auth((_) async {
        asked = true;
        return _profile();
      });
      expect(await auth.checkAuthStatus(), isFalse);
      expect(asked, isFalse);
    });
  });

  for (final code in ['TOKEN_EXPIRED', 'TOKEN_STALE']) {
    test('$code is answered by a refresh and the session goes on', () async {
      final (auth, _) = _auth((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          return _json({'accessToken': 'new', 'refreshToken': 'new-r'}, 200);
        }
        return request.headers['Authorization'] == 'Bearer new'
            ? _profile()
            : _json({'code': code}, 401);
      });
      expect(await auth.checkAuthStatus(), isTrue);
      expect(auth.sessionUnconfirmed, isFalse);
      expect(_stored['auth_token'], 'new');
      expect(_stored['refresh_token'], 'new-r');
    });
  }

  for (final invalid in [
    <String, dynamic>{},
    {'id': 'u2', 'role': 'ADMIN', 'availableBalance': 42},
    {'id': 'u1', 'success': false},
  ]) {
    test(
      'an unrelated or incomplete response cannot confirm a stored account: $invalid',
      () async {
        final (auth, container) = _auth((_) async => _json(invalid, 200));
        await auth.openStoredSession();
        expect(await auth.confirmSession(), isTrue);
        expect(auth.user?.id, 'u1');
        expect(auth.user?.profileName, 'Ama Mensah');
        expect(auth.sessionUnconfirmed, isTrue);
        expect(
          container.read(balanceReadinessProvider),
          BalanceReadiness.unresolved,
        );
        expect(jsonDecode(_stored['session_profile']!)['id'], 'u1');
      },
    );
  }
  test('an omitted balance cannot become a confirmed zero', () async {
    final (auth, container) = _auth(
      (_) async => _json({'id': 'u1', 'username': 'ama'}, 200),
    );
    await auth.openStoredSession();
    await auth.confirmSession();
    expect(auth.sessionUnconfirmed, isFalse);
    expect(
      container.read(balanceReadinessProvider),
      BalanceReadiness.unresolved,
    );
  });
  test(
    'a stored account switch separates outstanding confirmation and clears the previous balance',
    () async {
      final old = Completer<http.Response>();
      final started = Completer<void>();
      final next = Completer<http.Response>();
      var reads = 0;
      final (auth, container) = _auth((request) async {
        if (reads++ == 0) return _profile();
        if (request.url.path.endsWith('u1')) {
          started.complete();
          return old.future;
        }
        return next.future;
      });
      await auth.openStoredSession();
      await auth.confirmSession();
      expect(container.read(balanceReadinessProvider), BalanceReadiness.loaded);
      await auth.resumeStoredSession(_storedUser);
      final previous = auth.confirmSession();
      await started.future;
      _stored['user_id'] = 'u2';
      _stored['auth_token'] = 'tok-u2';
      await auth.openStoredSession();
      expect(
        container.read(balanceReadinessProvider),
        BalanceReadiness.unresolved,
      );
      final current = auth.confirmSession();
      expect(current, isNot(same(previous)));
      old.complete(_profile());
      await previous;
      expect(auth.confirming, same(current));
      expect(auth.user?.id, 'u2');
      next.complete(
        _json({'id': 'u2', 'username': 'kwame', 'availableBalance': 21}, 200),
      );
      expect(await current, isTrue);
      expect(auth.sessionUnconfirmed, isFalse);
      expect(auth.user?.username, 'kwame');
      expect(container.read(balanceDataProvider).availableBalance, 21);
    },
  );

  test('a stored name belongs to its own account only', () async {
    final (auth, _) = _auth((_) async => throw http.ClientException('off'));
    await auth.resumeStoredSession(
      User(id: 'u2', username: '', email: '', token: 't', role: 'user'),
    );
    expect(auth.user?.id, 'u2');
    expect(auth.user?.profileName, isEmpty);
  });

  test('the server answering later confirms or ends the session', () async {
    var status = 0;
    Future<http.Response> reply(http.Request _) async => switch (status) {
      0 => throw http.ClientException('off'),
      200 => _profile(),
      _ => _json({'message': 'no'}, status),
    };
    final (auth, container) = _auth(reply);
    await auth.checkAuthStatus();
    await auth.resumeStoredSession(_storedUser);

    expect(await auth.confirmSession(), isTrue);
    expect(auth.sessionUnconfirmed, isTrue);

    status = 200;
    expect(await auth.confirmSession(), isTrue);
    expect(auth.sessionUnconfirmed, isFalse);
    expect(container.read(balanceDataProvider).availableBalance, 120.5);

    await auth.resumeStoredSession(_storedUser);
    status = 401;
    expect(await auth.confirmSession(), isFalse);
    expect(auth.user, isNull);
    expect(_stored, isEmpty);
  });

  group('the start-up page', () {
    testWidgets('opens the app with the offline strip when there is no '
        'network', (tester) async {
      final (path, auth) = await _boot(
        tester,
        (_) async => throw http.ClientException('no network'),
      );
      expect(path, AzRoutes.shell);
      expect(auth.user?.profileName, 'Ama Mensah');
      expect(find.text('Offline — showing your last update'), findsOneWidget);
    });

    testWidgets('opens the app after a 500', (tester) async {
      final (path, _) = await _boot(
        tester,
        (_) async => _json({'message': 'boom'}, 500),
      );
      expect(path, AzRoutes.shell);
    });

    for (final status in [401, 403]) {
      testWidgets('goes to sign-in after a $status', (tester) async {
        final (path, _) = await _boot(
          tester,
          (_) async => _json({'message': 'no'}, status),
        );
        expect(path, AzRoutes.login);
      });
    }

    testWidgets('asks each question once', (tester) async {
      final asked = <String>[];
      final (path, auth) = await _boot(tester, (request) async {
        asked.add(request.url.path.replaceFirst(RegExp(r'^/api'), ''));
        return request.url.path.contains('/auth/me/')
            ? _profile()
            : _json({'data': <String, Object>{}}, 200);
      });
      expect(path, AzRoutes.shell);
      expect(auth.sessionUnconfirmed, isFalse);
      expect(find.text('Offline — showing your last update'), findsNothing);
      expect(asked.where((p) => p == '/auth/me/u1'), hasLength(1));
      expect(asked.where((p) => p == '/users/preferences'), hasLength(1));
    });

    testWidgets('a line that never answers does not hold it: Home opens on '
        'the stored name, without the offline strip', (tester) async {
      final never = Completer<http.Response>();
      final (path, auth) = await _boot(
        tester,
        (_) => never.future,
        wait: const Duration(seconds: 5),
      );
      expect(path, AzRoutes.shell);
      expect(auth.user?.profileName, 'Ama Mensah');
      expect(auth.sessionUnconfirmed, isTrue);
      expect(find.text('Offline — showing your last update'), findsNothing);
      // Now nobody answers for so long that the question is given up.
      await _pass(tester, AppConfig.requestTimeout);
      expect(find.text('Offline — showing your last update'), findsOneWidget);
    });

    testWidgets('without a stored name it waits for the server, but not for '
        'ever', (tester) async {
      _stored.remove('session_profile');
      final never = Completer<http.Response>();
      final (path, _) = await _boot(
        tester,
        (_) => never.future,
        wait: const Duration(seconds: 5),
      );
      expect(path, '/');
      await _pass(tester, const Duration(seconds: 5));
      expect(_place(), AzRoutes.shell);
      await _pass(tester, AppConfig.requestTimeout);
    });

    testWidgets('a refusal that comes late still ends the session', (
      tester,
    ) async {
      final answer = Completer<http.Response>();
      final (path, auth) = await _boot(
        tester,
        (_) => answer.future,
        wait: const Duration(seconds: 5),
      );
      expect(path, AzRoutes.shell);
      answer.complete(_json({'message': 'no'}, 401));
      await _pass(tester, const Duration(seconds: 1));
      expect(_place(), AzRoutes.login);
      expect(auth.user, isNull);
      expect(_stored, isEmpty);
    });

    testWidgets('a late refusal does not touch somebody who has signed in '
        'since', (tester) async {
      final answer = Completer<http.Response>();
      final (_, auth) = await _boot(
        tester,
        (request) async => request.url.path.endsWith('/auth/me/u2')
            ? _json({
                'data': {'id': 'u2', 'username': 'kofi'},
              }, 200)
            : answer.future,
        wait: const Duration(seconds: 5),
      );
      await auth.setSessionFromLogin(
        User(id: 'u2', username: 'kofi', email: '', token: 't2', role: 'user'),
      );
      answer.complete(_json({'message': 'no'}, 401));
      await _pass(tester, const Duration(seconds: 1));
      expect(_place(), AzRoutes.shell);
      expect(auth.user?.id, 'u2');
    });

    for (final late in [false, true]) {
      testWidgets(
        'an unfinished setup takes over${late ? ', also late' : ''}',
        (tester) async {
          final (path, _) = await _boot(tester, (request) async {
            if (!request.url.path.endsWith('/users/onboarding')) {
              return _profile();
            }
            if (late) await Future<void>.delayed(const Duration(seconds: 5));
            return _json({
              'data': {'completed': false},
            }, 200);
          }, wait: Duration(milliseconds: late ? 4500 : 6000));
          expect(path, late ? AzRoutes.shell : AzRoutes.onboarding);
          await _pass(tester, const Duration(seconds: 2));
          expect(_place(), AzRoutes.onboarding);
        },
      );

      testWidgets('a forced update takes over${late ? ', also late' : ''}', (
        tester,
      ) async {
        await _boot(
          tester,
          (_) async => _profile(),
          gate: _gate(
            oldest: '999.0.0',
            after: late ? const Duration(milliseconds: 3900) : null,
          ),
        );
        expect(_place(), AzRoutes.forceUpdate);
      });
    }
  });

  testWidgets('a session opened offline is checked again on its own', (
    tester,
  ) async {
    var status = 0;
    final client = ApiClient(
      client: MockClient(
        (_) async => status == 0
            ? throw http.ClientException('off')
            : _json({'message': 'no'}, status),
      ),
    );
    final auth = AuthProvider(client: client);
    await auth.resumeStoredSession(_storedUser);
    var refused = 0;
    late SessionReconfirm check;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityProvider.overrideWith((_) => Stream.value(false)),
          authProvider.overrideWith((_) => auth),
        ],
        child: Consumer(
          builder: (_, ref, __) {
            check = SessionReconfirm(
              ref: ref,
              onConfirmed: () {},
              onRefused: () => refused++,
            );
            return const SizedBox();
          },
        ),
      ),
    );
    check.start();
    await tester.pump(SessionReconfirm.retryEvery);
    await tester.pump();
    expect(refused, 0);
    expect(auth.sessionUnconfirmed, isTrue);

    status = 401;
    await tester.pump(SessionReconfirm.retryEvery);
    await tester.pump();
    await tester.pump();
    expect(refused, 1);
    await tester.pump(SessionReconfirm.retryEvery * 2);
    expect(refused, 1);
  });
}
