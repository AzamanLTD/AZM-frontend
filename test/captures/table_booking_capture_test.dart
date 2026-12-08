// =============================================================================
// TABLE BOOKING — phone-size screenshots of "Book a table".
//
// Not a golden comparison: these render the real screen against a stand-in
// server so a pull request can show what it looks like. They only run when
// AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/table_booking_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/table_booking/.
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
import 'package:azaman/screens/marketplace/table_booking_screen.dart';
import 'package:azaman/services/api_client.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');
final _now = DateTime.utc(2026, 12, 8, 13, 0);

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _slot(String hhmm, bool free) {
  final start = DateTime.parse('2026-12-08T$hhmm:00Z');
  return {
    'startsAt': start.toIso8601String(),
    'endsAt': start.add(const Duration(minutes: 90)).toIso8601String(),
    'available': free,
  };
}

MockClient _client({required bool withBooking}) => MockClient((req) async {
  final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
  if (path == '/dine-in/bookings/slots') {
    return _json({
      'success': true,
      'date': '2026-12-08',
      'partySize': 2,
      'bookingMinutes': 90,
      'largestTable': 8,
      'tooLarge': false,
      'slots': [
        for (final (t, free) in const [
          ('17:00', true),
          ('17:30', true),
          ('18:00', false),
          ('18:30', false),
          ('19:00', true),
          ('19:30', false),
          ('20:00', true),
          ('20:30', true),
        ])
          _slot(t, free),
      ],
    });
  }
  if (path == '/dine-in/bookings/me') {
    return _json({
      'success': true,
      'bookings': [
        if (withBooking)
          {
            'id': 'b1',
            'ref': 'TB-7Q2K',
            'business': {'id': 'bp-1', 'name': "Auntie Muni's Kitchen"},
            'table': {'label': 'Window 4'},
            'partySize': 2,
            'startsAt': '2026-12-12T19:30:00Z',
            'endsAt': '2026-12-12T21:00:00Z',
            'status': 'BOOKED',
          },
      ],
    });
  }
  if (path == '/dine-in/bookings/waitlist/me') {
    return _json({'success': true, 'entries': []});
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
          ApiClient(client: _client(withBooking: shot == 'with_booking')),
        ),
        themeProvider.overrideWith((ref) => theme),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: TableBookingScreen(
            bizId: 'BIZ-1',
            businessName: "Auntie Muni's Kitchen",
            businessProfileId: 'bp-1',
            clock: () => _now,
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/table_booking/${shot}_${dark ? 'dark' : 'light'}.png',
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
  for (final shot in ['times', 'with_booking']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Table booking, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
