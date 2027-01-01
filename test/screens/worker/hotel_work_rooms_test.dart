// MY ROOMS INSIDE WORK MODE: the lower body only. One big room to do next,
// compact rows after it, and every action the standalone screen has.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/duty_handovers.dart';
import '../../support/chat_server_fake.dart' show SignedInMember;
import '../../support/secure_storage_stub.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

Map<String, dynamic> _task(
  String id,
  String room, {
  String type = 'CHECKOUT_CLEAN',
  String status = 'IN_PROGRESS',
  bool mine = true,
  int priority = 5,
  bool forGuest = false,
  bool needsRework = false,
  String? reason,
}) => {
  'id': id,
  'taskType': type,
  'status': status,
  'priority': priority,
  'mine': mine,
  'forGuest': forGuest,
  'needsRework': needsRework,
  'inspectionReason': reason,
  'room': {
    'id': 'room-$room',
    'roomNumber': room,
    'floor': 2,
    'roomType': 'DOUBLE',
  },
};

class _Fake extends HotelStaffService {
  _Fake(this.tasks, {String? workplace})
    : super(ApiClient(), workplaceId: workplace);

  int reads = 0;

  final List<Map<String, dynamic>> tasks;
  final taken = <String>[];
  final finished = <String>[];
  bool refuse = false;
  Completer<void>? hold;

  @override
  Future<MyRooms> myRooms() async {
    reads++;
    bool open(Map t) =>
        t['status'] == 'PENDING' || t['status'] == 'IN_PROGRESS';
    return MyRooms.fromJson({
      'mine': tasks.where((t) => t['mine'] == true && open(t)).toList(),
      'open': tasks.where((t) => t['mine'] != true && open(t)).toList(),
      'doneToday': tasks.where((t) => !open(t)).toList(),
    });
  }

  @override
  Future<HousekeepingTask> take(String taskId) async {
    await hold?.future;
    if (refuse) {
      throw ApiException(
        message: 'Someone else has this one.',
        statusCode: 409,
      );
    }
    taken.add(taskId);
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
    finished.add(taskId);
    final t = tasks.firstWhere((t) => t['id'] == taskId);
    t['status'] = 'COMPLETED';
    t['needsRework'] = false;
    return HousekeepingTask.fromJson(t);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Fake fake, {
  double width = 390,
  double textScale = 1,
  AsyncValue<MyRooms>? rooms,
  List<Override> more = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [hotelStaffServiceProvider.overrideWithValue(fake), ...more],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Consumer(
              builder: (context, ref, _) => RoomAssignments(
                rooms: rooms ?? ref.watch(myRoomsProvider),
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

Finder _in(String id, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey('task-$id')), matching: matching);

double _top(WidgetTester tester, String id) =>
    tester.getTopLeft(find.byKey(ValueKey('task-$id'))).dy;

void main() {
  for (final role in ['housekeeper', 'desk', 'other hotel', 'owner']) {
    testWidgets('room handovers check the job and rights for $role', (
      tester,
    ) async {
      stubSecureStorage(token: 'signed-in');
      final reads = <String>[];
      final service = _Fake([], workplace: 'hotel1');
      final api = ApiClient(
        client: MockClient((request) async {
          reads.add(
            '${request.headers['x-azaman-business']} ${request.url.path}?${request.url.query}',
          );
          return http.Response(
            '{"success":true,"offers":[],"eligible":[],"review":[]}',
            200,
          );
        }),
      );
      await _pump(
        tester,
        service,
        more: [
          authProvider.overrideWith((_) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          staffAccessProvider.overrideWith(
            (_) async => role == 'owner'
                ? null
                : StaffAccess(
                    business: BusinessProfile.fromJson({
                      'id': role == 'other hotel' ? 'hotel2' : 'hotel1',
                      'bizId': 'BIZ-HOTEL',
                      'businessName': 'House',
                      'category': 'HOSPITALITY',
                    }),
                    permissions: {
                      role == 'desk'
                          ? 'hotel.front_desk.manage'
                          : 'hotel.housekeeping.manage',
                    },
                  ),
          ),
          handsProvider.overrideWith(
            (_, id) async => Hands(
              businessName: 'House',
              kind: 'HOSPITALITY',
              isOwner: role == 'owner' && id == 'hotel1',
              rights: const {},
            ),
          ),
        ],
      );
      final handovers = find.byType(DutyHandovers);
      if (role == 'desk' || role == 'other hotel') {
        expect(handovers, findsNothing);
        expect(reads, isEmpty);
        return;
      }
      expect(reads, hasLength(1));
      expect(reads.single, startsWith('hotel1 '));
      expect(reads.single, endsWith('/business-os/duty-handovers?kind=ROOM'));
      final duty = tester.widget<DutyHandovers>(handovers);
      expect(duty.businessId, 'hotel1');
      expect(duty.kind, 'ROOM');
      final before = service.reads;
      service.tasks.add(_task('t1', '310'));
      duty.onChanged();
      await _settle(tester);
      expect(service.reads, greaterThan(before));
      expect(find.byKey(const ValueKey('task-t1')), findsOneWidget);
    });
  }

  testWidgets('a sent back room leads, over an urgent guest request', (
    tester,
  ) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '101'),
        _task(
          't2',
          '112',
          type: 'GUEST_TOWELS',
          priority: 1,
          forGuest: true,
          status: 'PENDING',
        ),
        _task('t3', '204', needsRework: true, reason: 'Replace the towels'),
        _task('t4', '308', mine: false, status: 'PENDING'),
      ]),
    );
    expect(_in('t3', find.text('Sent back')), findsOneWidget);
    expect(_in('t3', find.text('Floor 2  /  Double')), findsOneWidget);
    expect(
      _in('t3', find.text('Inspector: Replace the towels')),
      findsOneWidget,
    );
    expect(_in('t3', find.text('Finish clean')), findsOneWidget);
    expect(find.byType(WorkButton), findsOneWidget);
    // Then the urgent guest request, the rest of mine, and the ones to take.
    expect(_top(tester, 't3'), lessThan(_top(tester, 't2')));
    expect(_top(tester, 't2'), lessThan(_top(tester, 't1')));
    expect(_top(tester, 't1'), lessThan(_top(tester, 't4')));
    expect(find.byKey(const ValueKey('task-start-t2')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-take-t4')), findsOneWidget);
  });

  testWidgets('an urgent guest request nobody has leads over ordinary work', (
    tester,
  ) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '101'),
        _task(
          't2',
          '112',
          type: 'GUEST_TOWELS',
          priority: 1,
          forGuest: true,
          mine: false,
          status: 'PENDING',
        ),
      ]),
    );
    expect(_in('t2', find.byType(WorkButton)), findsOneWidget);
    expect(_in('t2', find.text('Urgent')), findsOneWidget);
    expect(find.text('Yours'), findsOneWidget);
    expect(find.text('To take'), findsNothing);
  });

  testWidgets('every sent back room keeps its reason', (tester) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '204', needsRework: true),
        _task('t2', '205', needsRework: true, reason: 'Bins not emptied'),
      ]),
    );
    expect(
      _in('t1', find.text('Did not pass inspection. No reason was written.')),
      findsOneWidget,
    );
    expect(find.text('Also sent back'), findsOneWidget);
    expect(_in('t2', find.text('Inspector: Bins not emptied')), findsOneWidget);
  });

  testWidgets('finish clean opens the sheet; nothing is done before it', (
    tester,
  ) async {
    final fake = _Fake([_task('t1', '204', needsRework: true)]);
    await _pump(tester, fake);
    final button = find.byKey(const ValueKey('task-done-t1'));
    // Full width inside the page's 16 and the card's 18 point padding.
    expect(tester.getSize(button).width, 390 - 32 - 36);
    await tester.tap(button);
    await _settle(tester);
    expect(find.byKey(const Key('done-note')), findsOneWidget);
    expect(find.byKey(const Key('done-photo')), findsOneWidget);
    expect(fake.finished, isEmpty);
    await tester.tap(find.byKey(const Key('done-send')));
    await _settle(tester);
    expect(fake.finished, ['t1']);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('Nothing given to you right now.'), findsOneWidget);
    expect(button, findsNothing);
  });

  testWidgets('taking a row waits for the server, and a refusal is said', (
    tester,
  ) async {
    final fake = _Fake([
      _task('t1', '101'),
      _task('t2', '112', mine: false, status: 'PENDING'),
    ])..hold = Completer<void>();
    await _pump(tester, fake);
    final take = find.byKey(const ValueKey('task-take-t2'));
    await tester.tap(take);
    await tester.pump();
    expect(tester.widget<TextButton>(take).onPressed, isNull);
    fake.refuse = true;
    fake.hold!.complete();
    await _settle(tester);
    expect(find.text('Someone else has this one.'), findsOneWidget);
    expect(take, findsOneWidget);

    fake.refuse = false;
    await tester.tap(take);
    await _settle(tester);
    expect(fake.taken, ['t2']);
    expect(find.byKey(const ValueKey('task-done-t2')), findsOneWidget);
  });

  testWidgets('problem buttons are 48 points and open the sheet', (
    tester,
  ) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '101'),
        _task('t2', '112', mine: false, status: 'PENDING'),
      ]),
    );
    for (final key in ['task-problem-t1', 'task-problem-t2', 'task-take-t2']) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
    }
    await tester.tap(find.byKey(const ValueKey('task-problem-t2')));
    await _settle(tester);
    expect(find.text('Problem in room 112'), findsOneWidget);
    expect(find.byKey(const Key('problem-note')), findsOneWidget);
  });

  testWidgets('no tasks at all says so', (tester) async {
    await _pump(tester, _Fake([]));
    expect(find.text('Nothing given to you right now.'), findsOneWidget);
    expect(find.text('Every task has someone.'), findsOneWidget);
  });

  testWidgets('loading shows progress', (tester) async {
    await _pump(tester, _Fake([]), rooms: const AsyncValue.loading());
    expect(find.byType(AzLoadingRows), findsOneWidget);
  });

  testWidgets('an error says how to try again', (tester) async {
    await _pump(
      tester,
      _Fake([]),
      rooms: const AsyncValue.error('offline', StackTrace.empty),
    );
    expect(
      find.text('Your rooms did not load. Pull to try again.'),
      findsOneWidget,
    );
  });

  testWidgets('a narrow phone with large text does not overflow', (
    tester,
  ) async {
    await _pump(
      tester,
      _Fake([
        _task('t1', '1204', needsRework: true, reason: 'Bins not emptied'),
        _task('t2', '1205', type: 'GUEST_AMENITY', forGuest: true),
        _task('t3', '1206', mine: false, status: 'PENDING', priority: 1),
        _task('t4', '1207', status: 'INSPECTED'),
      ]),
      width: 320,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Checked and passed'), findsOneWidget);
  });
}
