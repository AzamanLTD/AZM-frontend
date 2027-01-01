// A HOTEL'S STAFF ON THEIR PHONES, in the work hub: a housekeeper's rooms
// (take a task, start it, mark it done with a note, report a problem with a
// photo) and the front desk's day (check in by ID check, check out with an
// open room bill refused, move a guest to a ready room).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';

Map<String, dynamic> _task(
  String id,
  String room, {
  String type = 'CHECKOUT_CLEAN',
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
}) => {
  'id': id,
  'reservationRef': 'RES-$id',
  'status': status,
  'customer': {'username': guest},
  'startDatetime': '2026-12-11T14:00:00.000Z',
  'endDatetime': '2026-12-13T11:00:00.000Z',
  'partySize': 2,
  'room': {'id': 'room-$room', 'roomNumber': room},
};

class _Fake extends HotelStaffService {
  _Fake() : super(ApiClient());

  final List<Map<String, dynamic>> tasks = [
    _task(
      't1',
      '204',
      type: 'GUEST_TOWELS',
      status: 'IN_PROGRESS',
      mine: true,
      priority: 3,
      description: 'Fresh towels — two bath towels · asked by ama',
      forGuest: true,
    ),
    _task('t2', '305', mine: true),
    _task('t3', '101', type: 'DEEP_CLEAN'),
  ];
  String? takenBySomeoneElse;
  final finished = <String, (String?, String?)>{};
  final problems = <(String, String, String?)>[];
  int uploads = 0;

  FrontDeskDay day = FrontDeskDay.fromJson({
    'availableRooms': 3,
    'arrivalList': [_stay('r1', 'ama', '204')],
    'departureList': [_stay('r2', 'kofi', '305', status: 'CHECKED_IN')],
    'inHouseList': [
      _stay('r2', 'kofi', '305', status: 'CHECKED_IN'),
      _stay('r3', 'esi', '110', status: 'CHECKED_IN'),
    ],
  });
  final checkIns = <(String, String)>[];
  bool billOpen = false;
  bool roomsRefused = false;
  final moves = <(String, String, String)>[];
  final expectations = <(String, String)>[];
  Object? moveFailure;
  int dayReads = 0;

  @override
  Future<MyRooms> myRooms() async => MyRooms.fromJson({
    'mine': tasks
        .where((t) => t['mine'] == true && t['status'] != 'COMPLETED')
        .toList(),
    'open': tasks.where((t) => t['mine'] != true).toList(),
    'doneToday': tasks.where((t) => t['status'] == 'COMPLETED').toList(),
  });

  @override
  Future<HousekeepingTask> take(String taskId) async {
    if (taskId == takenBySomeoneElse) {
      throw ApiException(
        message: 'Someone else has this one, or it is done already.',
        statusCode: 409,
        code: 'TASK_TAKEN',
      );
    }
    final t = tasks.firstWhere((t) => t['id'] == taskId);
    t['mine'] = true;
    t['status'] = 'IN_PROGRESS';
    return HousekeepingTask.fromJson(t);
  }

  @override
  Future<HousekeepingTask> finish(
    String taskId, {
    Map<String, dynamic>? checklistReview,
    String? note,
    String? photoUrl,
  }) async {
    finished[taskId] = (note?.trim(), photoUrl);
    final t = tasks.firstWhere((t) => t['id'] == taskId);
    t['status'] = 'COMPLETED';
    return HousekeepingTask.fromJson(t);
  }

  @override
  Future<HousekeepingTask> reportProblem(
    String roomId, {
    required String note,
    String? photoUrl,
  }) async {
    problems.add((roomId, note, photoUrl));
    return HousekeepingTask.fromJson(
      _task('p1', roomId.replaceFirst('room-', ''), type: 'MAINTENANCE'),
    );
  }

  @override
  Future<String> uploadPhoto(File file) async {
    uploads += 1;
    return 'https://res.cloudinary.com/demo/image/upload/${file.path}';
  }

  @override
  Future<FrontDeskDay> frontDesk(DateTime day) async {
    dayReads++;
    return this.day;
  }

  @override
  Future<bool> checkInById(String reservationId, String azamanId) async {
    checkIns.add((reservationId, azamanId.trim()));
    return true;
  }

  @override
  Future<void> checkOut(String reservationId) async {
    if (billOpen) {
      throw ApiException(
        message: 'Room bill open',
        statusCode: 409,
        code: 'ROOM_BILL_OPEN',
      );
    }
  }

  @override
  Future<List<StaffRoom>> freeRooms() async {
    if (roomsRefused) {
      throw ApiException(message: 'Forbidden', statusCode: 403);
    }
    return [
      StaffRoom.fromJson({'id': 'room-110', 'roomNumber': '110'})!,
      StaffRoom.fromJson({'id': 'room-402', 'roomNumber': '402'})!,
    ];
  }

  @override
  Future<void> moveRoom(
    String reservationId, {
    required String newRoomId,
    required String reason,
    required String expectedRoomId,
    required String expectedStatus,
  }) async {
    moves.add((reservationId, newRoomId, reason.trim()));
    expectations.add((expectedRoomId, expectedStatus));
    if (moveFailure case final failure?) throw failure;
  }
}

Future<_Fake> _pump(WidgetTester tester, Widget screen, {_Fake? fake}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final f = fake ?? _Fake();
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => screen),
      GoRoute(
        path: '/marketplace/business/checkin',
        builder: (_, _) => const Scaffold(body: Text('scanner open')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hotelStaffServiceProvider.overrideWithValue(f),
        staffPhotoPickerProvider.overrideWithValue(
          () async => File('room.jpg'),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await _settle(tester);
  return f;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await _settle(tester);
}

void main() {
  for (final desk in [true, false]) {
    testWidgets(
      '${desk ? "Check-in" : "Finish clean"} stays reachable above the keyboard',
      (tester) async {
        await _pump(
          tester,
          desk
              ? FrontDeskScreen(today: DateTime(2026, 12, 21))
              : const MyRoomsScreen(),
        );
        await _tap(tester, ValueKey(desk ? 'stay-checkin-r1' : 'task-done-t1'));
        await tester.binding.setSurfaceSize(const Size(360, 640));
        await _settle(tester);
        await tester.enterText(
          find.byKey(Key(desk ? 'checkin-azm-id' : 'done-note')),
          desk ? 'AZM-000000123' : 'All done',
        );
        addTearDown(tester.view.resetViewInsets);
        tester.view.viewInsets = FakeViewPadding(
          bottom: 300 * tester.view.devicePixelRatio,
        );
        await _settle(tester);
        if (desk) await _tap(tester, const Key('checkin-looked'));
        final action = find.byKey(Key(desk ? 'checkin-by-id' : 'done-send'));
        await tester.ensureVisible(action);
        await _settle(tester);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        expect(tester.getBottomLeft(action).dy, lessThanOrEqualTo(340.1));
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  group('My rooms', () {
    testWidgets('shows mine, the ones to take, and the guest\'s words', (
      tester,
    ) async {
      await _pump(tester, const MyRoomsScreen());
      expect(find.text('2 for you · 1 to take'), findsOneWidget);
      expect(find.text('Fresh towels'), findsOneWidget);
      expect(
        find.text('Fresh towels — two bath towels · asked by ama'),
        findsOneWidget,
      );
      expect(find.text('Guest'), findsOneWidget);
      // Under way: Done. Given but not started: Start. Nobody's: Take.
      expect(find.byKey(const ValueKey('task-done-t1')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-start-t2')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-take-t3')), findsOneWidget);
    });

    testWidgets('taking a task makes it mine; a taken one says so', (
      tester,
    ) async {
      final fake = _Fake();
      await _pump(tester, const MyRoomsScreen(), fake: fake);
      await _tap(tester, const ValueKey('task-take-t3'));
      expect(find.text('Room 101 is yours.'), findsOneWidget);
      expect(find.byKey(const ValueKey('task-done-t3')), findsOneWidget);
      expect(find.text('3 for you'), findsOneWidget);

      fake.takenBySomeoneElse = 't2';
      await _tap(tester, const ValueKey('task-start-t2'));
      expect(
        find.text('Someone else has this one, or it is done already.'),
        findsOneWidget,
      );
    });

    testWidgets('done with a note and a photo', (tester) async {
      final fake = await _pump(tester, const MyRoomsScreen());
      await _tap(tester, const ValueKey('task-done-t1'));
      await tester.enterText(
        find.byKey(const Key('done-note')),
        'Left at the door',
      );
      await _tap(tester, const Key('done-photo'));
      expect(find.text('Photo added'), findsOneWidget);
      await _tap(tester, const Key('done-send'));
      expect(fake.uploads, 1);
      expect(fake.finished['t1']?.$1, 'Left at the door');
      expect(fake.finished['t1']?.$2, startsWith('https://'));
      expect(find.text('Done. Room 204 is off your list.'), findsOneWidget);
      expect(find.text('Done today'), findsOneWidget);
    });

    testWidgets('a problem needs words; the photo goes with it', (
      tester,
    ) async {
      final fake = await _pump(tester, const MyRoomsScreen());
      await _tap(tester, const ValueKey('task-problem-t2'));
      expect(find.text('Problem in room 305'), findsOneWidget);
      await _tap(tester, const Key('problem-send'));
      expect(find.text('Say what is wrong.'), findsOneWidget);
      expect(fake.problems, isEmpty);

      await tester.enterText(
        find.byKey(const Key('problem-note')),
        'AC leaking onto the floor',
      );
      await _tap(tester, const Key('problem-photo'));
      await _tap(tester, const Key('problem-send'));
      expect(fake.problems, hasLength(1));
      expect(fake.problems.single.$1, 'room-305');
      expect(fake.problems.single.$2, 'AC leaking onto the floor');
      expect(fake.problems.single.$3, startsWith('https://'));
      expect(
        find.text('Sent. Room 305 is on the repair list.'),
        findsOneWidget,
      );
    });
  });

  group('Front desk', () {
    final today = DateTime(2026, 12, 11);

    testWidgets('the day: arriving, leaving, and the others in', (
      tester,
    ) async {
      await _pump(tester, FrontDeskScreen(today: today));
      expect(
        find.text('Today: 1 arriving · 1 leaving · 2 in · 3 rooms ready'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('stay-checkin-r1')), findsOneWidget);
      expect(find.byKey(const ValueKey('stay-checkout-r2')), findsOneWidget);
      // Kofi is leaving, so he is listed once, under Leaving.
      expect(find.byKey(const ValueKey('stay-r2')), findsOneWidget);
      expect(find.byKey(const ValueKey('stay-move-r3')), findsOneWidget);
      expect(find.byKey(const ValueKey('stay-checkin-r3')), findsNothing);

      await _tap(tester, const ValueKey('front-desk-tomorrow'));
      expect(find.textContaining('Tomorrow: 1 arriving'), findsOneWidget);
      expect(find.text('Arriving tomorrow'), findsOneWidget);
      expect(find.text('In the hotel'), findsNothing);
    });

    testWidgets('check in by ID needs the AZM-ID and the ID looked at', (
      tester,
    ) async {
      final fake = await _pump(tester, FrontDeskScreen(today: today));
      await _tap(tester, const ValueKey('stay-checkin-r1'));
      final button = find.byKey(const Key('checkin-by-id'));
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('checkin-azm-id')),
        ' AZM-000000123 ',
      );
      await tester.pump();
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await _tap(tester, const Key('checkin-looked'));
      await _tap(tester, const Key('checkin-by-id'));
      expect(fake.checkIns, [('r1', 'AZM-000000123')]);
      expect(
        find.textContaining('asked to confirm it was them'),
        findsOneWidget,
      );
    });

    testWidgets('scanning opens the check-in scanner', (tester) async {
      await _pump(tester, FrontDeskScreen(today: today));
      await _tap(tester, const ValueKey('stay-checkin-r1'));
      await _tap(tester, const Key('checkin-scan'));
      expect(find.text('scanner open'), findsOneWidget);
    });

    testWidgets('an open room bill stops checkout', (tester) async {
      final fake = _Fake()..billOpen = true;
      await _pump(tester, FrontDeskScreen(today: today), fake: fake);
      await _tap(tester, const ValueKey('stay-checkout-r2'));
      await _tap(tester, const Key('checkout-confirm'));
      expect(
        find.text(
          'The room bill is still open. It must be paid before checkout.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('moving a guest: a ready room and the reason', (tester) async {
      final fake = await _pump(tester, FrontDeskScreen(today: today));
      await _tap(tester, const ValueKey('stay-move-r3'));
      // Esi is in 110 already, so only 402 is offered.
      expect(find.byKey(const ValueKey('move-to-room-110')), findsNothing);
      await _tap(tester, const ValueKey('move-to-room-402'));
      final send = find.byKey(const Key('move-send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('move-reason')),
        'The AC is broken',
      );
      await tester.pump();
      await _tap(tester, const Key('move-send'));
      expect(fake.moves, [('r3', 'room-402', 'The AC is broken')]);
      expect(fake.expectations, [('room-110', 'CHECKED_IN')]);
      expect(find.text('esi is now in room 402.'), findsOneWidget);
    });

    for (final stale in [true, false]) {
      testWidgets(
        'a ${stale ? "stale" : "missing"} move reply locks the old choice and reloads the desk',
        (tester) async {
          final fake = await _pump(tester, FrontDeskScreen(today: today));
          fake.moveFailure = stale
              ? ApiException(
                  message: 'Changed',
                  statusCode: 409,
                  code: 'BOOKING_CHANGED',
                )
              : const FormatException('Missing assignment');
          await _tap(tester, const ValueKey('stay-move-r3'));
          await _tap(tester, const ValueKey('move-to-room-402'));
          await tester.enterText(
            find.byKey(const Key('move-reason')),
            'The AC is broken',
          );
          await tester.pump();
          final reads = fake.dayReads;
          await _tap(tester, const Key('move-send'));
          expect(find.text('esi is now in room 402.'), findsNothing);
          expect(find.byKey(const Key('move-error')), findsOneWidget);
          expect(
            find.textContaining(
              stale ? 'The booking or room changed' : 'Move not confirmed',
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<FilledButton>(find.byKey(const Key('move-send')))
                .onPressed,
            isNull,
          );
          expect(fake.dayReads, greaterThan(reads));
          expect(fake.moves, hasLength(1));
        },
      );
    }

    testWidgets('without the right to see rooms, the move says so', (
      tester,
    ) async {
      final fake = _Fake()..roomsRefused = true;
      await _pump(tester, FrontDeskScreen(today: today), fake: fake);
      await _tap(tester, const ValueKey('stay-move-r3'));
      expect(find.byKey(const Key('move-rooms-error')), findsOneWidget);
      expect(find.textContaining('Ask your manager'), findsOneWidget);
    });
  });
}
