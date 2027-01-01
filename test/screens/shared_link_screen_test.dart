// Shared links and phone-camera scans that had no page before: a person
// (/id, /user) and a restaurant table (/t, /table).
import 'dart:convert';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/screens/shared_link_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/chat_server_fake.dart' show SignedInMember;

class _Diner extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

const _token = 'AbCdEfGhIjKlMnOpQrStUvWx';

class _Server extends ApiClient {
  final posts = <(String, Object?)>[];
  bool offline = false;
  ApiException? refusal;

  /// What stands between the member and Kofi.
  Map<String, Object>? friendship;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (offline) throw Exception('no network');
    final body = switch (endpoint) {
      '/users/lookup/AZM-123456789' => {
        'success': true,
        'data': {'azamanId': 'AZM-123456789', 'displayName': 'Ama Mensah'},
      },
      '/friends/search?q=kofi' => {
        'users': [
          {'id': 8, 'username': 'kofi_two'},
          {'id': 9, 'username': 'Kofi'},
        ],
      },
      '/friends/profile/9' => {
        'success': true,
        'friendship': friendship,
        'profile': {'id': 9, 'username': 'Kofi', 'bio': 'Bakes bread'},
      },
      _ => {'users': <Object>[]},
    };
    return http.Response(jsonEncode(body), 200);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    posts.add((endpoint, body));
    if (refusal != null) throw refusal!;
    return http.Response('{"success":true}', 201);
  }
}

void main() {
  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthGuard.isAuthenticated = true;
    server = _Server();
  });
  tearDown(() => AuthGuard.isAuthenticated = false);

  Future<GoRouter> open(
    WidgetTester tester,
    String link, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = ThemeProvider();
    await tester.runAsync(() async {
      while (!tp.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });
    final router = createAppRouter();
    addTearDown(router.dispose);
    router.go(link);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => tp),
          apiClientProvider.overrideWithValue(server),
          ...overrides,
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    return router;
  }

  testWidgets('a person link shows them and sends nothing by itself', (
    tester,
  ) async {
    await open(tester, '/id/AZM-123456789');
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('AZM-123-456-789'), findsOneWidget);
    expect(server.posts, isEmpty);

    await tester.tap(find.text('Add friend'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.posts.single.$1, '/friends/request');
    expect(
      server.posts.single.$2,
      containsPair('addresseeAzamanId', 'AZM-123456789'),
    );
    expect(find.text('Friend request sent.'), findsOneWidget);
    expect(find.text('Add friend'), findsNothing);
  });

  testWidgets('a refusal is shown in the server\'s words, never as sent', (
    tester,
  ) async {
    server.refusal = ApiException(
      message: 'You are already friends with this user.',
      statusCode: 409,
    );
    await open(tester, '/id/AZM-123456789');
    await tester.tap(find.text('Add friend'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('You are already friends with this user.'),
      findsOneWidget,
    );
    expect(find.text('Friend request sent.'), findsNothing);
  });

  testWidgets('a username code opens that exact person, and sends nothing', (
    tester,
  ) async {
    await open(tester, 'azaman://user/kofi');
    expect(find.text('Kofi'), findsOneWidget);
    expect(find.text('Bakes bread'), findsOneWidget);
    expect(server.posts, isEmpty);
    await tester.tap(find.text('Add friend'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('add-friend-send')), findsOneWidget);
    expect(server.posts, isEmpty);
    // The friends list settles its own timers.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('the link of a friend offers Message, not Add friend', (
    tester,
  ) async {
    server.friendship = {'id': 'f1', 'status': 'ACCEPTED', 'sentByMe': true};
    await open(tester, '/user/kofi');
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Add friend'), findsNothing);
  });

  testWidgets('a person found by username can be reported or blocked', (
    tester,
  ) async {
    await open(tester, 'azaman://user/kofi');
    await tester.tap(find.byKey(const ValueKey('person-more')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Report Kofi'), findsOneWidget);
    expect(find.text('Block Kofi'), findsOneWidget);
    expect(server.posts, isEmpty);
  });

  testWidgets('a number alone gives no one to report', (tester) async {
    await open(tester, '/id/AZM-123456789');
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.byKey(const ValueKey('person-more')), findsNothing);
  });

  testWidgets('no such number is final; no network can be tried again', (
    tester,
  ) async {
    await open(tester, '/id/12345');
    expect(find.text('That is not an Azaman ID.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    server.offline = true;
    await open(tester, '/user/kofi');
    expect(find.text('Try again'), findsOneWidget);
    server.offline = false;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Kofi'), findsOneWidget);
  });

  testWidgets('a table link opens no bill until asked', (tester) async {
    server.refusal = ApiException(
      message: 'x',
      statusCode: 404,
      code: 'TABLE_NOT_FOUND',
    );
    AppConfig.setPresenceOverrideForTest(true);
    addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
    final scanner = FakePresenceScanner();
    final gateway = FakePresenceGateway(
      preferences: const ServerPresencePreferences(
        consentVersion: 1,
        nearbyDiscovery: true,
        notifications: false,
        personalisation: false,
      ),
      session: PresenceSession(
        id: 'session-1',
        businessId: 'eat-1',
        bizId: 'BIZ-EAT',
        businessName: 'Kitchen',
        locationId: 'branch-1',
        role: PresenceRole.customer,
        signal: PresenceSignal.beacon,
        method: PresenceMatchMethod.beacon,
        expiresAt: DateTime.now().add(const Duration(minutes: 2)),
      ),
    );
    await open(
      tester,
      '/t/$_token',
      overrides: [
        authProvider.overrideWith((_) => _Diner()),
        moneyAccessProvider.overrideWith((_) {
          final money = MoneyAccessController();
          money.finishUnlock(money.beginUnlock());
          return money;
        }),
        presenceApiGatewayProvider.overrideWithValue(gateway),
        presenceScannerProvider.overrideWithValue(scanner),
      ],
    );
    expect(find.byType(SharedTableScreen), findsOneWidget);
    expect(find.text('Open my table'), findsNothing);
    expect(server.posts, isEmpty);
    expect(scanner.scanCount, 0);
    await tester.tap(find.text('Scan'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Azaman Presence detected'), findsOneWidget);
    expect(server.posts, isEmpty);
    expect(scanner.scanCount, 1);
    await tester.tap(find.text('Open my table'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.posts.single.$1, '/dine-in/tables/$_token/join');
    expect(
      server.posts.single.$2,
      containsPair('presenceSessionId', 'session-1'),
    );
    expect(
      find.text('That table code is no longer in use. Please ask a waiter.'),
      findsOneWidget,
    );
  });

  testWidgets('a broken table link has no button', (tester) async {
    await open(tester, '/t/short');
    expect(find.text('Scan'), findsNothing);
    expect(find.text('That is not an Azaman table code.'), findsOneWidget);
    expect(find.text('Open my table'), findsNothing);
  });

  test('these links wait for sign-in', () {
    for (final path in ['/id/AZM-123456789', '/user/kofi', '/t/$_token']) {
      PendingDeepLink.hold(Uri.parse('https://azaman.me$path'));
      expect(PendingDeepLink.take(), path);
    }
  });

  test('store links work with and without www, and only on our site', () {
    const path = '/business/BIZ-1?product=p1';
    for (final host in kAzamanWebHosts) {
      expect(marketplaceLocation(Uri.parse('https://$host$path')), path);
    }
    for (final host in [
      'azaman.app',
      'azaman.me.evil.com',
      'x@azaman.me',
      'azaman.tech.evil.com',
      'x@azaman.tech',
    ]) {
      expect(marketplaceLocation(Uri.parse('https://$host$path')), isNull);
    }
  });
}
