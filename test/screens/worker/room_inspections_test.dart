import 'dart:convert';
import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_catalog_pushed.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/room_inspections.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Hotel extends ApiClient {
  int ahead = 0;
  final row = <String, dynamic>{
    'id': 'a',
    'businessProfileId': 'hotel',
    'roomId': 'r',
    'status': 'COMPLETED',
    'completedAt': '2026-12-28T13:00:00Z',
    'taskType': 'CHECKOUT_CLEAN',
    'room': {'id': 'r', 'roomNumber': '201'},
    'checklistItems': [
      {'task': 'Towels', 'done': true},
    ],
  };
  final requests = <Map<String, dynamic>>[];
  int reads = 0;
  bool wrongRoom = false;
  bool conflict = false;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(headers?['x-azaman-business'], 'hotel');
    expect(endpoint, '/business-os/hotel/housekeeping');
    reads++;
    return http.Response(
      jsonEncode({
        'success': true,
        'board': {
          'completed': [
            for (var i = 0; i < ahead; i++)
              {
                ...row,
                'id': 'clean-$i',
                'roomId': 'room-$i',
                'room': {'id': 'room-$i', 'roomNumber': '${300 + i}'},
              },
            if (requests.isEmpty || conflict) row,
          ],
        },
      }),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    expect(headers?['x-azaman-business'], 'hotel');
    expect(endpoint, '/business-os/hotel/housekeeping/a/inspect');
    requests.add(body);
    if (conflict) throw StateError('Already inspected');
    return http.Response(
      jsonEncode({
        'success': true,
        'task': {
          ...row,
          if (wrongRoom) 'roomId': 'other',
          'inspectionPassed': body['passed'],
          'status': body['passed'] ? 'INSPECTED' : 'IN_PROGRESS',
        },
      }),
      200,
    );
  }
}

const manage = 'hotel.housekeeping.manage';
const inspect = 'hotel.housekeeping.inspect';
final job = StateProvider<String>((ref) => 'hotel');
Future<_Hotel> _open(
  WidgetTester t, {
  Set<String> rights = const {manage, inspect},
  int ahead = 0,
}) async {
  SharedPreferences.setMockInitialValues({});
  await t.binding.setSurfaceSize(const Size(320, 1100));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final api = _Hotel()..ahead = ahead;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        staffAccessProvider.overrideWith(
          (ref) async => StaffAccess(
            business: BusinessProfile.fromJson({
              'id': ref.watch(job),
              'category': 'HOSPITALITY',
              'businessName': 'Stay',
            }),
            permissions: rights,
          ),
        ),
        hotelStaffServiceProvider.overrideWith(
          (ref) => HotelStaffService(api, workplaceId: ref.watch(job)),
        ),
      ],
      child: const MaterialApp(home: RoomInspections(businessId: 'hotel')),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tap(WidgetTester t, String label) async {
  await t.ensureVisible(find.text(label));
  await t.pumpAndSettle();
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'catalog opens a populated board and returns work to the cleaner',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      AppConfig.enableDemoMode();
      DemoState.instance.reset();
      addTearDown(AppConfig.clearDemoModeOverrideForTest);
      addTearDown(DemoState.instance.reset);
      final entry = demoPushedCatalog.singleWhere(
        (s) => s.id == 'room-inspections',
      );
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: Builder(builder: entry.builder!)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Room 101'), findsOneWidget);
      await tap(t, 'Review');
      await t.enterText(find.byType(TextField), 'Replace towels');
      await tap(t, 'Send back');
      expect(find.text('No finished work waiting'), findsOneWidget);
      DemoState.instance.workMode = true;
      final rooms = await HotelStaffService(
        ApiClient(),
        workplaceId: 'stay',
      ).myRooms();
      expect(
        rooms.sentBack.singleWhere((task) => task.id == 't4').inspectionReason,
        'Replace towels',
      );
    },
  );

  for (final mismatch in ['roomId', 'businessProfileId', 'status']) {
    test('reject a board with an unexpected $mismatch', () async {
      final api = _Hotel();
      api.row[mismatch] = 'other';
      await expectLater(
        HotelStaffService(api, workplaceId: 'hotel').inspections(),
        throwsFormatException,
      );
    });
  }

  for (final right in [manage, inspect]) {
    testWidgets('only $right cannot open the inspection queue', (t) async {
      final api = await _open(t, rights: {right});
      expect(api.reads, 0);
      expect(find.text('Review'), findsNothing);
    });
  }
  testWidgets('a failed inspection needs a reason and refreshes the list', (
    t,
  ) async {
    final api = await _open(t);
    await tap(t, 'Review');
    expect(find.text('Towels · Done'), findsOneWidget);
    await tap(t, 'Send back');
    expect(api.requests, isEmpty);
    await t.enterText(find.byType(TextField), '  Replace linen  ');
    await tap(t, 'Send back');
    expect(api.requests, [
      {
        'passed': false,
        'expectedCompletedAt': '2026-12-28T13:00:00.000Z',
        'notes': 'Replace linen',
      },
    ]);
    expect(find.text('No finished work waiting'), findsOneWidget);
  });
  testWidgets('a later clean is not approved by an earlier review', (t) async {
    final api = await _open(t);
    await tap(t, 'Review');
    api.row['completedAt'] = '2026-12-28T14:00:00Z';
    await tap(t, 'Pass inspection');
    expect(api.requests, isEmpty);
    expect(find.text('Review'), findsOneWidget);
  });
  testWidgets('older work remains reviewable as more rooms finish', (t) async {
    final api = await _open(t, ahead: 25);
    expect(find.text('Room 201'), findsNothing);
    expect(find.text('Review'), findsNWidgets(20));
    await tap(t, 'Show more (6 left)');
    expect(find.text('Room 201'), findsOneWidget);
    final review = find.descendant(
      of: find.byKey(const ValueKey('a')),
      matching: find.text('Review'),
    );
    await t.ensureVisible(review);
    await t.pumpAndSettle();
    await t.tap(review);
    await t.pumpAndSettle();
    api.ahead = 45;
    await tap(t, 'Pass inspection');
    expect(api.requests, [
      {'passed': true, 'expectedCompletedAt': '2026-12-28T13:00:00.000Z'},
    ]);
    expect(api.reads, 3);
    expect(find.text('Inspection passed.'), findsOneWidget);
    // The success message temporarily covers the bottom of a compact screen.
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    await tap(t, 'Show more (5 left)');
    expect(find.text('Review'), findsNWidgets(45));
    expect(find.text('Room 201'), findsNothing);
  });
  testWidgets('changing hotel removes the open review', (t) async {
    final api = await _open(t);
    await tap(t, 'Review');
    ProviderScope.containerOf(
      t.element(find.byType(RoomInspections)),
      listen: false,
    ).read(job.notifier).state = 'other';
    await t.pumpAndSettle();
    expect(find.text('Room 201'), findsNothing);
    expect(api.requests, isEmpty);
    expect(api.reads, 1);
  });
  for (final result in ['ok', 'wrong room', 'conflict']) {
    testWidgets('inspecting a room with result $result', (t) async {
      final api = await _open(t);
      api.wrongRoom = result == 'wrong room';
      api.conflict = result == 'conflict';
      await tap(t, 'Review');
      await tap(t, 'Pass inspection');
      expect(api.requests, [
        {'passed': true, 'expectedCompletedAt': '2026-12-28T13:00:00.000Z'},
      ]);
      expect(api.reads, 3);
      expect(
        find.text('Inspection passed.'),
        result == 'ok' ? findsOneWidget : findsNothing,
      );
      if (result != 'ok') {
        expect(find.textContaining('Inspection not confirmed'), findsOneWidget);
      }
    });
  }
}
