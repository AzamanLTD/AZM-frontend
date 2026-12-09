// =============================================================================
// WAITER FLOOR — phone-size screenshots of the waiter's floor and one table.
//
// Not a golden comparison: these render the real screens against the floor
// fixture so a pull request can show what they look like. They only run when
// AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/waiter_floor_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/waiter_floor/.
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
import 'package:azaman/screens/worker/floor/waiter_floor_screen.dart';
import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/services/api_client.dart';

import '../fixtures/floor_fixtures.dart';
import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');
final _now = DateTime.utc(2026, 12, 8, 13, 0);

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

MockClient _client() {
  final floor = floorFixture();
  return MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    if (path == '/dine-in/floor')
      return _json({'success': true, 'floor': floor});
    if (path.startsWith('/dine-in/floor/tabs/')) {
      final id = path.split('/').last;
      final t = (floor['tables'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((x) => x['tabId'] == id);
      return _json({'success': true, 'table': t});
    }
    return http.Response('{}', 404);
  });
}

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

  final Widget home = switch (shot) {
    'table_ready' => WaiterTableScreen(tabId: 'mine-ready', clock: () => _now),
    'table_confirm' => WaiterTableScreen(tabId: 'mine-wait', clock: () => _now),
    _ => WaiterFloorScreen(
      businessName: "Auntie Muni's Kitchen",
      clock: () => _now,
    ),
  };

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(ApiClient(client: _client())),
        themeProvider.overrideWith((ref) => theme),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: home,
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    // Let the stand-in server's answers (real async) land between frames.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/waiter_floor/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 31));
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });
  for (final shot in ['floor', 'table_ready', 'table_confirm']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Waiter floor, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
