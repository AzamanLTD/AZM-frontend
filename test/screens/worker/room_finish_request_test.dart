// "TELL US WHAT YOU FINISHED" on My rooms: typed words are matched against my
// own started tasks, read again from the server, and open the usual finish
// sheet. Nothing is taken, started or finished by the words themselves.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/screens/worker/hotel/room_finish_request.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/work_ui.dart';

Map<String, dynamic> _task(
  String id,
  String room, {
  String type = 'CHECKOUT_CLEAN',
  String status = 'IN_PROGRESS',
  bool mine = true,
}) => {
  'id': id,
  'taskType': type,
  'status': status,
  'mine': mine,
  'room': {'id': 'room-$room', 'roomNumber': room},
};

MyRooms _rooms(List<Map<String, dynamic>> tasks) {
  bool open(Map t) => t['status'] == 'PENDING' || t['status'] == 'IN_PROGRESS';
  return MyRooms.fromJson({
    'mine': tasks.where((t) => t['mine'] == true && open(t)).toList(),
    'open': tasks.where((t) => t['mine'] != true && open(t)).toList(),
    'doneToday': tasks.where((t) => !open(t)).toList(),
  });
}

class _Fake extends HotelStaffService {
  _Fake(this.tasks) : super(ApiClient());

  List<Map<String, dynamic>> tasks;
  int reads = 0;
  final taken = <String>[];
  final finished = <String>[];
  Map<String, dynamic>? review;
  String? finishNote;
  bool offline = false;
  final problems = <String>[];
  Completer<void>? holdReport;
  String problemRoom = '204';
  Completer<void>? hold;
  Completer<void>? holdTake;
  Completer<void>? holdUpload;
  int uploads = 0;
  Map<String, dynamic>? takeResponse;
  Map<String, dynamic>? finishResponse;
  Completer<void>? holdFinish;
  ApiException? refusal;

  @override
  Future<String> uploadPhoto(File file) async {
    uploads++;
    await holdUpload?.future;
    return 'https://example.test/room.jpg';
  }

  @override
  Future<HousekeepingTask> reportProblem(
    String roomId, {
    required String note,
    String? photoUrl,
  }) async {
    problems.add(roomId);
    await holdReport?.future;
    return HousekeepingTask.fromJson(
      _task('p1', problemRoom, type: 'MAINTENANCE', status: 'PENDING'),
    );
  }

  @override
  Future<MyRooms> myRooms() async {
    reads += 1;
    await hold?.future;
    if (offline) throw Exception('offline');
    return _rooms(tasks);
  }

  @override
  Future<HousekeepingTask> take(String taskId) async {
    taken.add(taskId);
    await holdTake?.future;
    if (takeResponse != null) return HousekeepingTask.fromJson(takeResponse!);
    final task = tasks.firstWhere((t) => t['id'] == taskId);
    task['status'] = 'IN_PROGRESS';
    task['mine'] = true;
    return HousekeepingTask.fromJson(task);
  }

  @override
  Future<HousekeepingTask> finish(
    String taskId, {
    Map<String, dynamic>? checklistReview,
    String? note,
    String? photoUrl,
  }) async {
    review = checklistReview;
    finishNote = note;
    finished.add(taskId);
    await holdFinish?.future;
    if (refusal != null) throw refusal!;
    if (finishResponse != null) {
      return HousekeepingTask.fromJson(finishResponse!);
    }
    final t = tasks.firstWhere((t) => t['id'] == taskId);
    if (checklistReview != null) t['checklistItems'] = checklistReview['items'];
    t['status'] = 'COMPLETED';
    return HousekeepingTask.fromJson(t);
  }
}

/// The server's answer about rights: a [StaffAccess], null for none, or an
/// error to throw.
final _rights = StateProvider<Object?>((ref) => _access(_keepRooms));
const _keepRooms = 'hotel.housekeeping.manage';

StaffAccess _access(String right) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'hotel-a',
    'bizId': 'AZB-STAY01',
    'businessName': 'Test Hotel',
    'category': 'HOSPITALITY',
  }),
  permissions: {right},
);

ProviderContainer _scope(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(MaterialApp)),
  listen: false,
);

/// Keeps the rights read, as the Work screen under a sheet does.
Future<void> _watchRights(WidgetTester tester) async {
  final sub = _scope(tester).listen(staffAccessProvider, (_, _) {});
  addTearDown(sub.close);
  await _settle(tester);
}

Future<void> _tapKey(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await _settle(tester);
}

/// Taps outside the sheet and stops while it is still sliding away.
Future<void> _dismissPartWay(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

const _entry = ValueKey('rooms-finish-ask');
const _field = Key('rooms-finish-words');
const _look = Key('rooms-finish-look');
const _note = Key('done-note');

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Fake fake, {
  bool standalone = false,
  _Fake? otherWorkplace,
  Size size = const Size(390, 1600),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hotelStaffServiceProvider.overrideWith(
          (ref) =>
              ref.watch(activeWorkplaceProvider) == 'other' &&
                  otherWorkplace != null
              ? otherWorkplace
              : fake,
        ),
        staffAccessProvider.overrideWith((ref) async {
          final answer = ref.watch(_rights);
          if (answer is Exception) throw answer;
          return answer as StaffAccess?;
        }),
        staffPhotoPickerProvider.overrideWithValue(
          () async => File('room.jpg'),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: standalone
            ? const MyRoomsScreen()
            : Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Consumer(
                    builder: (context, ref, _) => RoomAssignments(
                      rooms: ref.watch(myRoomsProvider),
                      tone: AzTwoTone.of(ref.watch(themeProvider)),
                      workTone: WorkTone.of(null),
                    ),
                  ),
                ),
              ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _open(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(_entry));
  await tester.tap(find.byKey(_entry));
  await _settle(tester);
}

Future<void> _say(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(_field), words);
  await tester.ensureVisible(find.byKey(_look));
  await tester.tap(find.byKey(_look));
  await _settle(tester);
}

void main() {
  Map<String, dynamic> clean() => {
    ..._task('t1', '204'),
    'checklistVersion': '2026-12-31T11:45:20.000Z',
    'checklistItems': [
      {'task': ' Change sheets ', 'done': false},
      {'task': 'Inspect sink', 'done': true},
    ],
  };
  testWidgets(
    'room checks stay local until explicit Finish with the reviewed note',
    (tester) async {
      final fake = _Fake([clean()]);
      await _pump(tester, fake);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      final finish = find.byKey(const Key('done-send'));
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      await _tapKey(tester, const ValueKey('room-check-0'));
      expect(fake.finished, isEmpty);
      await tester.enterText(find.byKey(_note), 'Fresh linen');
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, ['t1']);
      expect(fake.finishNote, 'Fresh linen');
      expect(fake.review, {
        'version': '2026-12-31T11:45:20.000Z',
        'roomId': 'room-204',
        'items': [
          {'task': 'Change sheets', 'done': true},
          {'task': 'Inspect sink', 'done': true},
        ],
      });
      expect(finish, findsNothing);
    },
  );

  testWidgets('checks from a previous inspection do not carry over to rework', (
    tester,
  ) async {
    final fake = _Fake([
      {
        ...clean(),
        'needsRework': true,
        'inspectionReason': 'Please check again',
      },
    ]);
    await _pump(tester, fake);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    await _tapKey(tester, const ValueKey('room-check-0'));
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('done-send'))).onPressed,
      isNull,
    );
    await _tapKey(tester, const ValueKey('room-check-1'));
    fake.tasks.single['checklistVersion'] = '2026-12-31T11:46:20.000Z';
    await _tapKey(tester, const Key('done-send'));
    expect(fake.finished, isEmpty);
    expect(find.textContaining('This task changed'), findsOneWidget);
  });

  testWidgets('a completion response must include every reviewed check', (
    tester,
  ) async {
    final fake = _Fake([clean()])
      ..finishResponse = {...clean(), 'status': 'COMPLETED'};
    await _pump(tester, fake);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    await _tapKey(tester, const ValueKey('room-check-0'));
    await _tapKey(tester, const Key('done-send'));
    expect(fake.finished, ['t1']);
    expect(
      find.textContaining('Completion could not be confirmed'),
      findsOneWidget,
    );
  });

  group('matching', () {
    final rooms = _rooms([
      _task('clean', '204'),
      _task('towels', '12', type: 'GUEST_TOWELS'),
      _task('waiting', '305', status: 'PENDING'),
      _task('open', '400', mine: false, status: 'PENDING'),
    ]);

    void sure(String words, String id) => test('"$words" is $id', () {
      final a = roomFinishRequest(words, rooms);
      expect(a.sure, isTrue);
      expect(a.tasks.single.id, id);
    });

    sure('done cleaning', 'clean');
    sure('I’ve finished cleaning the room', 'clean');
    sure('Room 204 done.', 'clean');
    sure('204', 'clean');
    sure('finished the towels', 'towels');
    sure('12 is done', 'towels');

    void asks(String words, List<String> ids) => test('"$words" asks', () {
      final a = roomFinishRequest(words, rooms);
      expect(a.sure, isFalse);
      expect(a.say, isNotEmpty);
      expect(a.tasks.map((t) => t.id), ids);
    });

    asks('done', ['clean', 'towels']);
    asks('204 and 12 done', ['clean', 'towels']);
    // The named room has no such task in progress.
    asks('done cleaning 12', ['towels']);
    // Words it does not know, and rooms that are not in progress for me.
    asks('204 done except the bathroom', ['clean']);
    asks('done cleaning 999', ['clean', 'towels']);
    asks('done cleaning 400', ['clean', 'towels']);
    asks('done cleaning A-12', ['clean', 'towels']);
    asks('done cleaning 2045', ['clean', 'towels']);
    // Not finished, not started, or not a finish at all.
    asks('not done with 204', []);
    asks("204 isn't done", []);
    asks('still cleaning 204', []);
    asks('done 305', []);
    asks('hello', []);

    test('a room not started says to start it', () {
      expect(
        roomFinishRequest('done 305', rooms).say,
        'Room 305 is not started. Start it on your list first.',
      );
    });

    test('a longer room number is not read as a shorter one', () {
      final a = roomFinishRequest(
        'a-12 done',
        _rooms([_task('short', '12'), _task('long', 'A-12')]),
      );
      expect(a.sure, isTrue);
      expect(a.tasks.single.id, 'long');
    });
  });

  for (final standalone in [true, false]) {
    testWidgets(
      '${standalone ? 'My rooms' : 'Work mode'}: done cleaning opens the '
      'finish sheet, and only Mark done finishes',
      (tester) async {
        final fake = _Fake([
          _task('t1', '204'),
          _task('t2', '305', status: 'PENDING'),
        ]);
        await _pump(tester, fake, standalone: standalone);
        await _open(tester);
        await _say(tester, 'Done cleaning');
        expect(find.byKey(_field), findsNothing);
        expect(find.byKey(_note), findsOneWidget);
        expect(find.byKey(const Key('done-photo')), findsOneWidget);
        expect(find.text('Finish checkout clean in room 204'), findsOneWidget);
        expect(fake.finished, isEmpty);
        expect(fake.taken, isEmpty);

        await tester.tap(find.byKey(const Key('done-send')));
        await _settle(tester);
        expect(fake.finished, ['t1']);
        expect(find.text('Done. Room 204 is off your list.'), findsOneWidget);
      },
    );
  }

  testWidgets('changing workplace with proof open blocks submission', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501')]);
    await _pump(tester, fake, otherWorkplace: other);
    await _open(tester);
    await _say(tester, 'done cleaning');
    ProviderScope.containerOf(
      tester.element(find.byKey(_note)),
      listen: false,
    ).read(activeWorkplaceProvider.notifier).state = 'other';
    await _settle(tester);
    await tester.tap(find.byKey(const Key('done-send')));
    await _settle(tester);
    expect(fake.finished, isEmpty);
    expect(other.finished, isEmpty);
    expect(
      find.text('Your workplace changed. Reopen your room list.'),
      findsOneWidget,
    );
  });

  for (final (name, answer) in [
    ('the right to keep rooms', _access('hotel.front_desk.manage')),
    ('the job', null),
  ]) {
    testWidgets('losing $name with proof open blocks submission', (
      tester,
    ) async {
      final fake = _Fake([_task('t1', '204')]);
      await _pump(tester, fake);
      await _watchRights(tester);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      _scope(tester).read(_rights.notifier).state = answer;
      await _settle(tester);
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, isEmpty);
      expect(
        find.text('Your access changed. Reopen your room list.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('rights that cannot be read leave the answer to the server', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake);
    await _watchRights(tester);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    _scope(tester).read(_rights.notifier).state = Exception('offline');
    await _settle(tester);
    await _tapKey(tester, const Key('done-send'));
    expect(fake.finished, ['t1']);
    expect(find.text('Done. Room 204 is off your list.'), findsOneWidget);
  });

  for (final (what, changed) in [
    ('reassigned', _task('t1', '204', mine: false)),
    ('different room', _task('t1', '305')),
    ('different work', _task('t1', '204', type: 'GUEST_TOWELS')),
  ]) {
    testWidgets('photo upload cannot finish a changed assignment: $what', (
      tester,
    ) async {
      final fake = _Fake([_task('t1', '204')]);
      await _pump(tester, fake, standalone: true);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      await _tapKey(tester, const Key('done-photo'));
      final held = fake.holdUpload = Completer<void>();
      await _tapKey(tester, const Key('done-send'));
      fake.tasks = [changed];
      held.complete();
      await _settle(tester);
      expect(fake.finished, isEmpty);
      expect(find.textContaining('This task changed.'), findsOneWidget);
      await _tapKey(tester, const Key('done-send'));
      expect(find.byKey(_note), findsNothing);
      expect(fake.finished, isEmpty);
      expect(find.textContaining('is off your list'), findsNothing);
    });
  }

  testWidgets(
    'retrying an assignment read reuses the proof without sending it twice',
    (tester) async {
      final fake = _Fake([_task('t1', '204')]);
      await _pump(tester, fake);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      await _tapKey(tester, const Key('done-photo'));
      fake.offline = true;
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, isEmpty);
      expect(fake.uploads, 1);
      fake.offline = false;
      await _tapKey(tester, const Key('done-send'));
      expect(fake.uploads, 1);
      expect(fake.finished, ['t1']);
    },
  );

  testWidgets(
    'rework keeps the reason visible and refuses a changed inspection',
    (tester) async {
      final task = _task('t1', '204')
        ..addAll({'needsRework': true, 'inspectionReason': 'Clean shower'});
      final fake = _Fake([task]);
      await _pump(tester, fake);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      expect(find.text('Rework: Clean shower'), findsOneWidget);
      task['inspectionReason'] = 'Replace towels';
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, isEmpty);
      expect(find.text('Back to rooms'), findsOneWidget);
    },
  );

  testWidgets('an unconfirmed start never announces room ownership', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204', status: 'PENDING')])
      ..takeResponse = _task('t1', '204', mine: false);
    await _pump(tester, fake, standalone: true);
    await _tapKey(tester, const ValueKey('task-start-t1'));
    expect(
      find.textContaining('Assignment could not be confirmed'),
      findsOneWidget,
    );
    expect(find.text('Room 204 is yours.'), findsNothing);
  });

  testWidgets(
    'a completion for another room does not report success or allow another submit',
    (tester) async {
      final fake = _Fake([_task('t1', '204')])
        ..finishResponse = _task('t1', '305', status: 'COMPLETED');
      await _pump(tester, fake);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      await _tapKey(tester, const Key('done-send'));
      expect(
        find.textContaining('Completion could not be confirmed'),
        findsOneWidget,
      );
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, ['t1']);
      expect(find.textContaining('is off your list'), findsNothing);
    },
  );

  testWidgets('changing workplace during the photo upload finishes nothing', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501')]);
    await _pump(tester, fake, otherWorkplace: other);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    await _tapKey(tester, const Key('done-photo'));
    final hold = fake.holdUpload = Completer<void>();
    await _tapKey(tester, const Key('done-send'));
    _scope(tester).read(activeWorkplaceProvider.notifier).state = 'other';
    hold.complete();
    await _settle(tester);
    expect(fake.finished, isEmpty);
    expect(other.finished, isEmpty);
    expect(
      find.text('Your workplace changed. Reopen your room list.'),
      findsOneWidget,
    );
  });

  testWidgets('a finish confirmed after changing workplace is not claimed on '
      'the new list', (tester) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501')]);
    await _pump(tester, fake, otherWorkplace: other);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    final hold = fake.holdFinish = Completer<void>();
    await _tapKey(tester, const Key('done-send'));
    _scope(tester).read(activeWorkplaceProvider.notifier).state = 'other';
    await _settle(tester);
    hold.complete();
    await _settle(tester);
    expect(fake.finished, ['t1']);
    expect(other.finished, isEmpty);
    expect(find.byKey(_note), findsNothing);
    expect(find.textContaining('is off your list'), findsNothing);
    expect(find.byKey(const ValueKey('task-b1')), findsOneWidget);
  });

  testWidgets('closing the sheet while it saves keeps the page and reads the '
      'list again', (tester) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake, standalone: true);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    final hold = fake.holdFinish = Completer<void>();
    await _tapKey(tester, const Key('done-send'));
    await _dismissPartWay(tester);
    hold.complete();
    await _settle(tester);
    expect(find.byType(MyRoomsScreen), findsOneWidget);
    expect(find.byKey(_note), findsNothing);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-t1')), findsNothing);
  });

  testWidgets('closing the sheet during the photo upload finishes nothing', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake, standalone: true);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    await _tapKey(tester, const Key('done-photo'));
    final hold = fake.holdUpload = Completer<void>();
    await _tapKey(tester, const Key('done-send'));
    await _dismissPartWay(tester);
    hold.complete();
    await _settle(tester);
    expect(fake.finished, isEmpty);
    expect(find.byType(MyRoomsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-t1')), findsOneWidget);
  });

  testWidgets('closing the question while it reads keeps the page', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake, standalone: true);
    await _open(tester);
    final hold = fake.hold = Completer<void>();
    await _say(tester, 'done cleaning');
    await _dismissPartWay(tester);
    hold.complete();
    await _settle(tester);
    expect(find.byType(MyRoomsScreen), findsOneWidget);
    expect(find.byKey(_note), findsNothing);
  });

  testWidgets(
    'a lost response requires checking the room before another finish',
    (tester) async {
      final fake = _Fake([_task('t1', '204')])
        ..refusal = ApiException(
          message: 'Connection interrupted',
          statusCode: 503,
        );
      await _pump(tester, fake);
      await _tapKey(tester, const ValueKey('task-done-t1'));
      final before = fake.reads;
      await _tapKey(tester, const Key('done-send'));
      expect(
        find.textContaining('Completion could not be confirmed'),
        findsOneWidget,
      );
      expect(fake.reads, greaterThan(before));
      await _tapKey(tester, const Key('done-send'));
      expect(fake.finished, ['t1']);
      expect(find.textContaining('is off your list'), findsNothing);
    },
  );

  testWidgets('a refused finish reads the list again', (tester) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake);
    await _tapKey(tester, const ValueKey('task-done-t1'));
    fake
      ..refusal = ApiException(message: 'Not yours now.', statusCode: 409)
      ..tasks = [_task('t2', '305')];
    await _tapKey(tester, const Key('done-send'));
    expect(find.text('Not yours now.'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-t1')), findsNothing);
    expect(find.byKey(const ValueKey('task-t2')), findsOneWidget);
  });

  for (final switchDesk in [false, true]) {
    testWidgets(
      'a repair reply cannot confirm another room or desk (switch $switchDesk)',
      (tester) async {
        final fake = _Fake([_task('t1', '204')])
          ..holdReport = Completer<void>();
        if (!switchDesk) fake.problemRoom = '501';
        await _pump(tester, fake, otherWorkplace: _Fake([_task('b1', '501')]));
        await _tapKey(tester, const ValueKey('task-problem-t1'));
        await tester.enterText(
          find.byKey(const Key('problem-note')),
          'AC leaks',
        );
        await _tapKey(tester, const Key('problem-send'));
        if (switchDesk) {
          _scope(tester).read(activeWorkplaceProvider.notifier).state = 'other';
        }
        await _settle(tester);
        fake.holdReport!.complete();
        await _settle(tester);
        expect(find.textContaining('is on the repair list.'), findsNothing);
        expect(find.textContaining('Report not confirmed'), findsOneWidget);
        await _tapKey(tester, const Key('problem-send'));
        expect(fake.problems, ['room-204']);
      },
    );
  }

  testWidgets('a problem is never sent to a workplace chosen meanwhile', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501')]);
    await _pump(tester, fake, otherWorkplace: other);
    await _tapKey(tester, const ValueKey('task-problem-t1'));
    await tester.enterText(find.byKey(const Key('problem-note')), 'AC leaks');
    _scope(tester).read(activeWorkplaceProvider.notifier).state = 'other';
    await _settle(tester);
    await _tapKey(tester, const Key('problem-send'));
    expect(fake.problems, isEmpty);
    expect(other.problems, isEmpty);
    expect(
      find.text('Your workplace changed. Reopen the room to report this.'),
      findsOneWidget,
    );
  });

  testWidgets('a start names its own room when the list moves meanwhile', (
    tester,
  ) async {
    final first = _task('t1', '204', status: 'PENDING');
    final second = _task('t2', '305', status: 'PENDING');
    final fake = _Fake([first, second]);
    await _pump(tester, fake, standalone: true);
    final hold = fake.holdTake = Completer<void>();
    // Not settled: the button spins until the server answers.
    await tester.tap(find.byKey(const ValueKey('task-start-t2')));
    await tester.pump();
    fake.tasks = [second, first];
    _scope(tester).invalidate(myRoomsProvider);
    await _settle(tester);
    hold.complete();
    await _settle(tester);
    expect(fake.taken, ['t2']);
    expect(find.text('Room 305 is yours.'), findsOneWidget);
    expect(find.text('Room 204 is yours.'), findsNothing);
  });

  testWidgets('the summary never shows the last workplace while loading', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501'), _task('b2', '502')]);
    final hold = other.hold = Completer<void>();
    await _pump(tester, fake, standalone: true, otherWorkplace: other);
    expect(find.text('1 for you'), findsOneWidget);
    _scope(tester).read(activeWorkplaceProvider.notifier).state = 'other';
    await _settle(tester);
    expect(find.text('1 for you'), findsNothing);
    expect(find.text('Your rooms for today.'), findsOneWidget);
    hold.complete();
    await _settle(tester);
    expect(find.text('2 for you'), findsOneWidget);
  });

  testWidgets('two cleans in progress: the person picks the room', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204'), _task('t2', '305')]);
    await _pump(tester, fake);
    await _open(tester);
    await _say(tester, 'done cleaning');
    expect(find.text('Which one did you finish?'), findsOneWidget);
    expect(find.byKey(_note), findsNothing);
    final pick = find.byKey(const ValueKey('rooms-finish-pick-t2'));
    expect(tester.getSize(pick).height, greaterThanOrEqualTo(48));
    await tester.tap(pick);
    await _settle(tester);
    expect(find.text('Finish checkout clean in room 305'), findsOneWidget);
    expect(fake.finished, isEmpty);
  });

  testWidgets('a pick given to someone else meanwhile does not open', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204'), _task('t2', '305')]);
    await _pump(tester, fake);
    await _open(tester);
    await _say(tester, 'done cleaning');
    fake.tasks = [_task('t1', '204')];
    await tester.tap(find.byKey(const ValueKey('rooms-finish-pick-t2')));
    await _settle(tester);
    expect(
      find.text('That task is no longer in progress for you.'),
      findsOneWidget,
    );
    expect(find.byKey(_note), findsNothing);
  });

  testWidgets('the words are matched against a new read, not the list shown', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake);
    await _open(tester);
    fake.tasks = [_task('t9', '410')];
    final before = fake.reads;
    await _say(tester, 'done cleaning');
    expect(fake.reads, greaterThan(before));
    expect(find.text('Finish checkout clean in room 410'), findsOneWidget);
  });

  testWidgets('a failed read opens nothing, and trying again works', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    await _pump(tester, fake);
    await _open(tester);
    fake.offline = true;
    await _say(tester, '204 done');
    expect(
      find.text('Your tasks did not load. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(_note), findsNothing);
    fake.offline = false;
    await _say(tester, '204 done');
    expect(find.byKey(_note), findsOneWidget);
    expect(fake.finished, isEmpty);
  });

  testWidgets('an answer for the workplace just left is not used', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204')]);
    final other = _Fake([_task('b1', '501')]);
    await _pump(tester, fake, otherWorkplace: other);
    await _open(tester);
    final hold = fake.hold = Completer<void>();
    await _say(tester, 'done cleaning');
    expect(find.text('Checking your tasks…'), findsOneWidget);
    ProviderScope.containerOf(
      tester.element(find.byKey(_field)),
      listen: false,
    ).read(activeWorkplaceProvider.notifier).state = 'other';
    hold.complete();
    await _settle(tester);
    expect(
      find.text('Your workplace changed. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(_note), findsNothing);
    await _say(tester, 'done cleaning');
    expect(find.text('Finish checkout clean in room 501'), findsOneWidget);
  });

  testWidgets('with nothing of mine there is nothing to ask', (tester) async {
    await _pump(
      tester,
      _Fake([_task('t1', '204', mine: false, status: 'PENDING')]),
    );
    expect(find.byKey(_entry), findsNothing);
  });

  testWidgets('labelled, 48 points, spoken, and fits large text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      _Fake([_task('t1', '204'), _task('t2', '305')]),
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(tester.getSize(find.byKey(_entry)).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Tell us what you finished'), findsOneWidget);
    await _open(tester);
    expect(find.text('Your task or room'), findsOneWidget);
    await _say(tester, 'done cleaning');
    expect(
      tester.getSemantics(find.byKey(const Key('rooms-finish-say'))),
      isSemantics(label: 'Which one did you finish?', isLiveRegion: true),
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
