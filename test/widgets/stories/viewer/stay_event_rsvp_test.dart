import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/stories/viewer/stay_event_rsvp.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

http.Response reply(
  bool going,
  int count, {
  int? limit = 2,
  String id = 's1',
}) => http.Response(
  jsonEncode({
    'success': true,
    'storyId': id,
    'going': going,
    'capacity': limit,
    'attending': count,
  }),
  200,
);

class _Api extends ApiClient {
  int reads = 0;
  final writes = <Map<String, dynamic>>[];
  http.Response data = reply(false, 1);
  Completer<http.Response>? pending;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/stories/s1/rsvp');
    expect(requireAuth, isTrue);
    reads++;
    return data;
  }

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/stories/s1/rsvp');
    expect(requireAuth, isTrue);
    writes.add(body);
    return pending?.future ?? Future.value(data);
  }
}

void main() {
  final scheduled = DateTime.now().toUtc().add(const Duration(hours: 1));
  Future<void> show(
    WidgetTester tester,
    _Api api, {
    bool closed = false,
    String? guest = 'guest',
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          apiClientProvider.overrideWithValue(api),
          eventGuestProvider.overrideWithValue(guest),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StayEventRsvp(
              event: ScheduledEventVenue(
                id: 'hotel',
                bizId: 'BIZ',
                name: 'Inn',
                storyId: 's1',
                title: 'Music night',
                startsAt: closed
                    ? scheduled.subtract(const Duration(hours: 2))
                    : scheduled.toLocal(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('join and cancel wait for the matching acknowledgement', (
    t,
  ) async {
    final api = _Api()..pending = Completer<http.Response>();
    await show(t, api);
    await t.tap(find.text('Join guest list'));
    await t.pump();
    expect(api.writes, [
      {'going': true, 'expectedStartsAt': scheduled.toIso8601String()},
    ]);
    expect(find.text('You’re going.'), findsNothing);
    expect(find.text('Join guest list'), findsNothing);
    api.pending!.complete(reply(true, 2));
    await t.pumpAndSettle();
    expect(find.text('You’re going.'), findsOneWidget);
    api.pending = null;
    await t.tap(find.text('Cancel RSVP'));
    await t.pumpAndSettle();
    expect(api.writes.last, {
      'going': false,
      'expectedStartsAt': scheduled.toIso8601String(),
    });
    expect(find.text('Join guest list'), findsOneWidget);
  });

  testWidgets(
    'a conflict or wrong acknowledgement permits a read and no repeated write',
    (t) async {
      for (final bad in [
        http.Response('{}', 409),
        reply(true, 2, id: 's2'),
        reply(false, 1),
        reply(true, 3),
        reply(true, 0),
      ]) {
        final api = _Api();
        await show(t, api);
        api.data = bad;
        await t.tap(find.text('Join guest list'));
        await t.pumpAndSettle();
        expect(find.text('You’re going.'), findsNothing);
        api.data = reply(false, 2);
        await t.tap(find.text('Check status'));
        await t.pumpAndSettle();
        expect(find.text('This event is full.'), findsOneWidget);
        expect(find.text('Join guest list'), findsNothing);
        expect(api.writes, hasLength(1));
        expect(api.reads, 2);
      }
    },
  );

  testWidgets('guests cannot change a started event or read signed out', (
    t,
  ) async {
    final api = _Api()..data = reply(true, 1, limit: null);
    await show(t, api, closed: true);
    expect(find.text('1 going'), findsOneWidget);
    expect(find.text('Cancel RSVP'), findsNothing);
    await show(t, api, guest: null);
    expect(find.text('1 going'), findsNothing);
    expect(api.reads, 1);
    expect(api.writes, isEmpty);
  });
}
