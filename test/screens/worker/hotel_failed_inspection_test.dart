// A CLEAN SENT BACK BY AN INSPECTOR, on the housekeeper's phone: it leads My
// rooms with the inspector's reason, and is done again like any other task.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';

Map<String, dynamic> _task(
  String id,
  String room, {
  String status = 'IN_PROGRESS',
  bool needsRework = false,
  String? reason,
}) => {
  'id': id,
  'taskType': 'CHECKOUT_CLEAN',
  'status': status,
  'priority': 5,
  'mine': true,
  'forGuest': false,
  'needsRework': needsRework,
  'inspectionReason': reason,
  'room': {'id': 'room-$room', 'roomNumber': room, 'floor': 2},
};

class _Fake extends HotelStaffService {
  _Fake(this.mine) : super(ApiClient());

  final List<Map<String, dynamic>> mine;
  final done = <Map<String, dynamic>>[];

  @override
  Future<MyRooms> myRooms() async =>
      MyRooms.fromJson({'mine': mine, 'open': const [], 'doneToday': done});

  @override
  Future<HousekeepingTask> finish(
    String taskId, {
    Map<String, dynamic>? checklistReview,
    String? note,
    String? photoUrl,
  }) async {
    final t = mine.firstWhere((t) => t['id'] == taskId);
    mine.remove(t);
    final finished = {
      ...t,
      'status': 'COMPLETED',
      'needsRework': false,
      'inspectionReason': null,
    };
    done.add(finished);
    return HousekeepingTask.fromJson(finished);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(WidgetTester tester, _Fake fake) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [hotelStaffServiceProvider.overrideWithValue(fake)],
      child: const MaterialApp(home: MyRoomsScreen()),
    ),
  );
  await _settle(tester);
}

void main() {
  testWidgets(
    'finish sheet shows recorded checks without guessing missing states',
    (tester) async {
      await _pump(
        tester,
        _Fake([
          {
            ..._task('t2', '204', needsRework: true),
            'checklistItems': [
              {'task': 'Replace towels', 'done': true},
              {'task': 'Empty bins', 'done': false},
              {'task': 'Dust shelves'},
              null,
              {'task': ' '},
            ],
          },
        ]),
      );
      await tester.tap(find.byKey(const ValueKey('task-done-t2')));
      await _settle(tester);
      expect(find.text('Replace towels · Marked done'), findsOneWidget);
      expect(find.text('Empty bins · Not checked'), findsOneWidget);
      expect(find.text('Dust shelves · —'), findsOneWidget);
    },
  );

  test('an answer without the inspection fields is not sent back', () {
    final t = HousekeepingTask.fromJson({
      'id': 't1',
      'status': 'IN_PROGRESS',
      'mine': true,
    });
    expect(t.needsRework, isFalse);
    expect(t.inspectionReason, isNull);
  });

  testWidgets('leads the list with the reason, then the rest', (tester) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '101'),
        _task(
          't2',
          '204',
          needsRework: true,
          reason: 'Hair in the shower, bins not emptied',
        ),
      ]),
    );
    expect(find.text('1 sent back · 1 for you'), findsOneWidget);
    expect(find.text('Sent back to you'), findsOneWidget);
    expect(find.text('Do again'), findsOneWidget);
    expect(
      find.text('Inspector: Hair in the shower, bins not emptied'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('task-reason-t1')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('task-t2'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('task-t1'))).dy),
    );
  });

  testWidgets('says so when no reason was written', (tester) async {
    await _pump(tester, _Fake([_task('t2', '204', needsRework: true)]));
    expect(
      find.text('Did not pass inspection. No reason was written.'),
      findsOneWidget,
    );
    expect(find.text('Nothing else given to you right now.'), findsOneWidget);
  });

  testWidgets('done again, it leaves the sent back list', (tester) async {
    final fake = _Fake([
      _task('t2', '204', needsRework: true, reason: 'Bins not emptied'),
    ]);
    await _pump(tester, fake);
    await tester.tap(find.byKey(const ValueKey('task-done-t2')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('done-send')));
    await _settle(tester);
    expect(find.text('Sent back to you'), findsNothing);
    expect(find.text('Inspector: Bins not emptied'), findsNothing);
    expect(find.text('Done today'), findsOneWidget);
  });
}
