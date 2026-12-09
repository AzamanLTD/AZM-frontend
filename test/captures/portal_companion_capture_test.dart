// =============================================================================
// PAIR WITH THE PORTAL — phone-size screenshots. Only runs with AZ_CAPTURE:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/portal_companion_capture_test.dart --update-goldens
//
// and writes PNGs to docs/screenshots/portal_companion/.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/portal_companion_screen.dart';
import 'package:azaman/services/api_client.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

MockClient _client({required bool paired}) => MockClient((req) async {
  final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
  if (path == '/devices/pairings/me') {
    return http.Response(
      jsonEncode({
        'success': true,
        'pairing': paired
            ? {
                'id': 'p1',
                'label': 'Front counter',
                'status': 'PAIRED',
                'endsAt': '2026-12-08T22:00:00.000Z',
                'business': {'id': 'bp-1', 'name': "Auntie Muni's Kitchen"},
              }
            : null,
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  return http.Response('{}', 404);
});

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

Future<void> _shoot(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(
          ApiClient(client: _client(paired: shot == 'paired')),
        ),
        themeProvider.overrideWith((ref) => theme),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: const PortalCompanionScreen(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/portal_companion/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });
  for (final shot in ['unpaired', 'paired']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Pair with the portal, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
