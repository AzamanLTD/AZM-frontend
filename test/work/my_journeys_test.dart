import 'dart:convert';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/ride/my_journeys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const route = {
  'id': 't1',
  'routeName': 'Tamale express',
  'departureAt': '2026-12-22T11:00:00Z',
  'arrivalAt': null,
  'status': 'DELAYED',
};
const duty = <String, dynamic>{
  'id': 'a1',
  'businessProfileId': 'north',
  'status': 'ASSIGNED',
  'role': 'DRIVER',
  'assignmentDate': '2026-12-21T00:00:00Z',
  'trip': route,
  'vehicle': {'licensePlate': 'GR 102'},
};
Map<String, dynamic> answer(List rows) => {'success': true, 'schedule': rows};

class _Api extends Fake implements ApiClient {
  final calls = <String?>[];
  Object next = answer([duty]);
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/business-os/transit/drivers/my-schedule?view=work');
    calls.add(headers?['x-azaman-business']);
    return http.Response(jsonEncode(next), 200);
  }
}

void main() {
  test('the role must belong to this active workplace', () {
    BusinessEmployee staff(String role, [String status = 'ACTIVE']) =>
        BusinessEmployee.fromJson({
          'businessProfileId': 'north',
          'role': role,
          'status': status,
        });
    expect(drivesAt(staff('DRIVER'), 'north'), isTrue);
    expect(drivesAt(staff('MANAGER'), 'north'), isTrue);
    expect(drivesAt(staff('DRIVER'), 'south'), isFalse);
    expect(drivesAt(staff('DRIVER', 'SUSPENDED'), 'north'), isFalse);
    expect(drivesAt(staff('STAFF'), 'north'), isFalse);
    expect(drivesAt(null, 'north'), isFalse);
  });
  test('uses the moved trip time and sorts duties without a trip by day', () {
    final rows = DriverJourney.read(
      answer([
        duty,
        {...duty, 'id': 'a2', 'trip': null, 'vehicle': null},
      ]),
      'north',
    );
    expect(rows.first.datedOnly, isTrue);
    expect(rows.first.plate, '—');
    expect(rows.last.departure, DateTime.utc(2026, 12, 22, 11));
    expect(rows.last.status, 'Delayed');
  });
  test(
    'a malformed, legacy, closed or foreign row fails the whole schedule',
    () {
      for (final bad in [
        {...duty, 'businessProfileId': 'south'},
        {...duty, 'employee': {}},
        {...duty, 'status': 'CANCELLED'},
        {
          ...duty,
          'trip': {...route, 'status': 'ARRIVED'},
        },
        {
          ...duty,
          'trip': {...route, 'departureAt': 'unknown'},
        },
        {...duty, 'vehicle': {}},
      ]) {
        expect(
          () => DriverJourney.read(
            answer([
              duty,
              {...bad, 'id': 'a2'},
            ]),
            'north',
          ),
          throwsFormatException,
        );
      }
      expect(
        () => DriverJourney.read(answer([duty, duty]), 'north'),
        throwsFormatException,
      );
      expect(
        () => DriverJourney.read({'success': false, 'schedule': []}, 'north'),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'a workplace switch hides the old vehicle and a failed read can be retried',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _Api();
      Widget page(String id) => ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => ThemeProvider()),
          apiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MyJourneys(
              key: ValueKey(id),
              job: (businessId: id, employeeId: 'me'),
            ),
          ),
        ),
      );
      await tester.pumpWidget(page('north'));
      await tester.pumpAndSettle();
      expect(find.text('Tamale express'), findsOneWidget);
      expect(find.textContaining('GR 102'), findsOneWidget);
      expect(find.textContaining('11:00'), findsOneWidget);
      expect(find.text('Arrives —'), findsOneWidget);
      await tester.pumpWidget(page('south'));
      await tester.pumpAndSettle();
      expect(find.textContaining('GR 102'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      api.next = answer([]);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No journeys assigned here.'), findsOneWidget);
      expect(api.calls, ['north', 'south', 'south']);
    },
  );
}
