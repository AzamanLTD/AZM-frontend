import 'dart:convert';

import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/worker_time_off_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Jobs extends ApiClient {
  final sent = <Map>[];
  bool confirm = true;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(jsonEncode({'success': true, 'requests': []}), 200);
  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    sent.add({...body, 'job': headers?['x-azaman-business'], 'path': endpoint});
    return http.Response(
      jsonEncode({
        'success': true,
        if (confirm)
          'request': {...body, 'businessProfileId': 'west', 'id': 'r'},
      }),
      201,
    );
  }
}

void main() {
  for (final confirmed in [true, false]) {
    testWidgets(
      'chosen time off is scoped to the selected job, confirmed $confirmed',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final api = _Jobs()..confirm = confirmed;
        final c = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            currentWorkplaceProvider.overrideWithValue(
              const Workplace(
                id: "west",
                businessName: "West Lodge",
                vertical: "HOSPITALITY",
                roleLabel: "Receptionist",
              ),
            ),
          ],
        );
        addTearDown(c.dispose);
        c.read(activeWorkplaceProvider.notifier).state = 'west';
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: const MaterialApp(home: WorkerTimeOffScreen()),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Request for West Lodge'), findsOneWidget);
        final submit = find.widgetWithText(ElevatedButton, 'Submit Request');
        expect(t.widget<ElevatedButton>(submit).onPressed, isNull);
        await t.tap(find.text('Choose days off'));
        await t.pumpAndSettle();
        final year = DateTime.now().year + 1;
        Navigator.of(t.element(find.byType(DateRangePickerDialog))).pop(
          DateTimeRange(start: DateTime(year, 1, 3), end: DateTime(year, 1, 4)),
        );
        await t.pumpAndSettle();
        await t.ensureVisible(submit);
        await t.tap(submit);
        await t.pumpAndSettle();
        expect(api.sent.single, containsPair('job', 'west'));
        expect(api.sent.single['startDate'], '$year-01-03');
        expect(api.sent.single['endDate'], '$year-01-04');
        expect(
          api.sent.single['path'],
          '/business-os/employees/time-off?workplace=west',
        );
        expect(
          find.text('Time off request submitted'),
          confirmed ? findsOneWidget : findsNothing,
        );
        if (!confirmed) {
          expect(find.textContaining('Request unconfirmed'), findsOneWidget);
        }
      },
    );
  }
}
