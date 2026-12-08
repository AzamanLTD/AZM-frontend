// =============================================================================
// HOTEL STAFF — phone-size screenshots of a hotel's staff screens in the work
// hub: a housekeeper's rooms on Saturday morning, the front desk's day, and
// checking a guest in by ID check.
//
// Not a golden comparison: these render the real widgets with a realistic
// hotel so a pull request can show what they look like. They only run when
// AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/hotel_staff_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/hotel_staff/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

Map<String, dynamic> _task(
  String id,
  String room,
  String type, {
  String status = 'PENDING',
  bool mine = false,
  int priority = 5,
  String? description,
  bool forGuest = false,
}) => {
  'id': id,
  'taskType': type,
  'status': status,
  'priority': priority,
  'mine': mine,
  'forGuest': forGuest,
  'description': ?description,
  'room': {'id': 'room-$room', 'roomNumber': room, 'floor': 2},
};

Map<String, dynamic> _stay(
  String id,
  String guest,
  String room, {
  String status = 'CONFIRMED',
  int party = 2,
  int startDay = 11,
  int endDay = 13,
}) => {
  'id': id,
  'reservationRef': 'RES-$id',
  'status': status,
  'customer': {'username': guest},
  'startDatetime':
      '2026-12-${startDay.toString().padLeft(2, '0')}T14:00:00.000Z',
  'endDatetime': '2026-12-${endDay.toString().padLeft(2, '0')}T11:00:00.000Z',
  'partySize': party,
  'room': {'id': 'room-$room', 'roomNumber': room},
};

class _Staff extends HotelStaffService {
  _Staff() : super(ApiClient());

  @override
  Future<MyRooms> myRooms() async => MyRooms.fromJson({
    'mine': [
      _task(
        't1',
        '204',
        'GUEST_TOWELS',
        status: 'IN_PROGRESS',
        mine: true,
        priority: 3,
        description: 'Fresh towels — two bath towels · asked by ama',
        forGuest: true,
      ),
      _task('t2', '207', 'CHECKOUT_CLEAN', mine: true),
      _task('t3', '210', 'DAILY_REFRESH', mine: true, forGuest: true),
    ],
    'open': [
      _task(
        't4',
        '305',
        'MAINTENANCE',
        priority: 2,
        description: 'The shower tap drips · asked by kofi',
        forGuest: true,
      ),
      _task('t5', '101', 'DEEP_CLEAN'),
    ],
    'doneToday': [
      _task('t6', '202', 'CHECKOUT_CLEAN', status: 'COMPLETED', mine: true),
    ],
  });

  @override
  Future<FrontDeskDay> frontDesk(DateTime day) async => FrontDeskDay.fromJson({
    'availableRooms': 6,
    'arrivalList': [
      _stay('r1', 'ama', '204'),
      _stay('r4', 'yaw', '305', party: 1, endDay: 14),
    ],
    'departureList': [
      _stay('r2', 'kofi', '207', status: 'CHECKED_IN', startDay: 9, endDay: 11),
    ],
    'inHouseList': [
      _stay('r2', 'kofi', '207', status: 'CHECKED_IN', startDay: 9, endDay: 11),
      _stay('r3', 'esi', '110', status: 'CHECKED_IN', startDay: 10, endDay: 12),
    ],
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

Future<void> _shot(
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

  final Widget body = shot == 'my_rooms'
      ? const MyRoomsScreen()
      : FrontDeskScreen(today: DateTime(2026, 12, 11));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        hotelStaffServiceProvider.overrideWithValue(_Staff()),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: kGoldenFontFamily,
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: body,
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (shot == 'front_desk_checkin') {
    await tester.tap(find.byKey(const ValueKey('stay-checkin-r1')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.enterText(
      find.byKey(const Key('checkin-azm-id')),
      'AZM-000004242',
    );
    await tester.tap(find.byKey(const Key('checkin-looked')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/hotel_staff/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final shot in ['my_rooms', 'front_desk', 'front_desk_checkin']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Hotel staff, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
