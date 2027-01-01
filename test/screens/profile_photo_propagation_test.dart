// A new profile photo reaches the avatar at the top right of Home: it is sent
// as an image (the server refuses anything else), it arrives even when the
// Profile page is closed before the upload ends, and neither an older profile
// read nor an account switch can put the wrong picture there.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/visual/az_avatar_art.dart';
import 'package:azaman/widgets/home/home_persistent_header.dart';

// Drawn on the phone, so no picture is ever fetched under test.
final _old = avatarArtUrl(AvatarArtStyle.man, 11);
final _new = avatarArtUrl(AvatarArtStyle.gele, 5);

User _user(String id) => User(
  id: id,
  username: 'user$id',
  email: '$id@example.invalid',
  token: 'tok',
  role: 'USER',
);

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

class _Api extends ApiClient {
  String stored = _old;
  http.MultipartRequest? sent;
  Completer<http.Response>? upload;

  /// When set, the next profile read waits here and answers with the picture
  /// the server held when the read began.
  Completer<void>? holdRead;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.startsWith('/auth/me/') || endpoint == '/users/profile') {
      final picture = stored;
      final hold = holdRead;
      holdRead = null;
      if (hold != null) await hold.future;
      return _json({
        'success': true,
        'data': {
          'id': endpoint == '/users/profile' ? '1' : endpoint.split('/').last,
          'username': 'ama',
          'email': 'ama@example.invalid',
          'role': 'USER',
          'profilePictureUrl': picture,
        },
      });
    }
    throw ApiException(message: 'not under test', statusCode: 404);
  }

  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) {
    expect(endpoint, '/users/profile/avatar');
    sent = request;
    return (upload = Completer<http.Response>()).future;
  }

  void confirm() {
    stored = _new;
    upload!.complete(
      _json({
        'success': true,
        'data': {'id': 1, 'profilePictureUrl': _new},
      }),
    );
  }
}

String? _homePicture(WidgetTester tester) => tester
    .widget<HomeHeaderAvatar>(
      find.byType(HomeHeaderAvatar, skipOffstage: false),
    )
    .imageUrl;

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Home's real header with the Profile page open above it.
Future<AuthProvider> _openProfile(
  WidgetTester tester,
  _Api api, {
  String path = 'picked.jpg',
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': 0});
  AppConfig.setPresenceOverrideForTest(false);
  addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
  addTearDown(() => AuthGuard.isAuthenticated = false);
  tester.view
    ..physicalSize = const Size(390, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final auth = AuthProvider(client: api);
  await auth.setSessionFromLogin(_user('1'));
  final tint = ValueNotifier<double>(0);
  addTearDown(tint.dispose);
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        apiClientProvider.overrideWithValue(api),
        presenceApiGatewayProvider.overrideWithValue(
          FakePresenceGateway(enabled: false),
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: HomePersistentHeader(
                onOpenSettings: null,
                handoff: kAlwaysDismissedAnimation,
                scrollTint: tint,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _frames(tester);
  expect(_homePicture(tester), _old);

  unawaited(
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(
          client: api,
          pickPhoto: () async =>
              XFile.fromData(Uint8List.fromList([1, 2, 3]), path: path),
        ),
      ),
    ),
  );
  await _frames(tester);
  return auth;
}

Future<void> _startUpload(WidgetTester tester, _Api api) async {
  await tester.tap(find.byKey(const ValueKey('profile-photo')));
  await _frames(tester);
  expect(api.upload, isNotNull);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  // Session restoration reads the pending registration before fetching a
  // profile. Widget tests have no platform keychain to answer that read.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final (path, name, type) in [
    ('picked.jpg', 'avatar.jpg', 'image/jpeg'),
    ('scaled_pick.PNG', 'avatar.png', 'image/png'),
    ('pick.webp', 'avatar.webp', 'image/webp'),
  ]) {
    testWidgets('$path is sent as $type and shows on Home once confirmed', (
      tester,
    ) async {
      final api = _Api();
      await _openProfile(tester, api, path: path);
      await _startUpload(tester, api);

      final file = api.sent!.files.single;
      expect(file.field, 'avatar');
      expect(file.filename, name);
      expect(file.contentType.mimeType, type);
      // Nothing changes before the server's answer.
      expect(_homePicture(tester), _old);

      api.confirm();
      await _frames(tester);
      expect(_homePicture(tester), _new);
      expect(find.text('Photo updated'), findsOneWidget);
      await _close(tester);
    });
  }

  testWidgets('closing Profile before the upload ends still updates Home', (
    tester,
  ) async {
    final api = _Api();
    await _openProfile(tester, api);
    await _startUpload(tester, api);
    Navigator.of(tester.element(find.byType(ProfileScreen))).pop();
    await _frames(tester);
    expect(find.byType(ProfileScreen), findsNothing);
    expect(_homePicture(tester), _old);

    api.confirm();
    await _frames(tester);
    expect(_homePicture(tester), _new);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('an answer without a picture is not shown as saved', (
    tester,
  ) async {
    final api = _Api();
    await _openProfile(tester, api);
    await _startUpload(tester, api);
    api.upload!.complete(_json({'success': true}));
    await _frames(tester);
    expect(_homePicture(tester), _old);
    expect(find.text('Photo updated'), findsNothing);
    expect(find.textContaining('Could not update photo'), findsOneWidget);
    await _close(tester);
  });

  test('a profile read begun before the upload keeps the photo', () async {
    addTearDown(() => AuthGuard.isAuthenticated = false);
    final api = _Api();
    final auth = AuthProvider(client: api);
    await auth.setSessionFromLogin(_user('1'));
    expect(auth.user!.profilePictureUrl, _old);

    final hold = api.holdRead = Completer<void>();
    final read = auth.fetchUserDetails();
    auth.updateProfilePicture('1', _new);
    hold.complete();
    await read;
    expect(auth.user!.profilePictureUrl, _new);
    expect(auth.status, AuthStatus.authenticated);

    // A later read is the server's word again.
    await auth.fetchUserDetails();
    expect(auth.user!.profilePictureUrl, _old);
  });

  test('a photo confirmed after an account switch is not given to the new '
      'account', () async {
    addTearDown(() => AuthGuard.isAuthenticated = false);
    final auth = AuthProvider(client: _Api());
    await auth.setSessionFromLogin(_user('1'));
    await auth.setSessionFromLogin(_user('2'));
    auth.updateProfilePicture('1', _new);
    expect(auth.user!.id, '2');
    expect(auth.user!.profilePictureUrl, _old);
  });
}
