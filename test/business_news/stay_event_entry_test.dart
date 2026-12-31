import 'dart:async';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/business_news/stay_event_editor.dart';
import 'package:azaman/business_news/stay_event_entry.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

class _Member extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Ama',
    'email': 'ama@example.test',
    'role': 'USER',
  });
}

class _Door extends BusinessServer {
  _Door({
    super.owner = false,
    super.rights = const ['marketing.publish', 'hotel.events.admit'],
    this.category = 'HOSPITALITY',
  });

  final String category;
  int reports = 0;
  @override
  String get kind => category;
  DateTime now = DateTime.now().toUtc();
  Duration reportAge = Duration.zero;
  Duration liveFor = const Duration(hours: 1);
  String get start => now.subtract(const Duration(hours: 1)).toIso8601String();
  int admitted = 0;
  Json changes = {};
  bool separateRooms = false;
  Json receipt = {};

  @override
  Answer read(String path, Map<String, String> query) {
    reports++;
    expect(path, '/stories/events/attendance');
    expect(query, {'businessProfileId': 'hotel'});
    return (
      200,
      {
        'success': true,
        'asOf': now.add(reportAge).toIso8601String(),
        'events': [
          for (final id in [10, 11])
            {
              'id': id,
              'businessProfileId': 'hotel',
              'caption': '#event Concert',
              if (separateRooms)
                'eventLocation': id == 10 ? 'Garden' : 'Ballroom',
              'eventStartsAt': start,
              'eventEndsAt': now
                  .add(
                    id == 10 || separateRooms
                        ? liveFor
                        : const Duration(minutes: -10),
                  )
                  .toIso8601String(),
              'attending': 7,
              'admitted': id == 10 ? admitted : 5,
              ...changes,
            },
        ],
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) {
    expect(method, 'POST');
    expect(path, '/stories/10/admit');
    admitted++;
    return (
      200,
      {
        'success': true,
        'storyId': '10',
        'businessProfileId': 'hotel',
        'eventStartsAt': start,
        'admittedAt': now.toIso8601String(),
        ...receipt,
      },
    );
  }
}

void main() {
  const page = NewsScreen(businessId: 'hotel');
  const entry = NewsScreen(businessId: 'hotel', eventEntry: true);
  final pass = 'AZEVENT1.${'a' * 43}';

  testWidgets('the door stays visible when two concerts share a start time', (
    t,
  ) async {
    final desk = _Door()..separateRooms = true;
    String? door;
    await showPage(
      t,
      desk,
      page,
      more: [
        authProvider.overrideWith((_) => _Member()),
        eventScannerProvider.overrideWithValue((
          context, {
          required title,
        }) async {
          door = title;
          return pass;
        }),
      ],
    );
    await tapKey(t, 'event-attendance');
    expect(find.textContaining('Garden · Concert'), findsOneWidget);
    expect(find.textContaining('Ballroom · Concert'), findsOneWidget);
    await tapKey(t, 'event-scan-10');
    expect(door, 'Garden · Concert');
    expect(desk.admitted, 1);
    expect(
      find.text('Entry confirmed for one guest at Garden.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'one scan waits for server confirmation then refreshes the report',
    (t) async {
      final desk = _Door();
      String scanned = 'not an event code';
      await showPage(
        t,
        desk,
        page,
        more: [
          authProvider.overrideWith((_) => _Member()),
          eventScannerProvider.overrideWithValue(
            (context, {required title}) async => scanned,
          ),
        ],
      );
      expect(byKey('event-new'), findsOneWidget);
      expect(byKey('events-manage'), findsOneWidget);
      await tapKey(t, 'event-attendance');
      expect(find.textContaining('7 RSVPs · 0 admitted'), findsOneWidget);
      expect(
        find.textContaining('RSVPs without a check-in · 7'),
        findsOneWidget,
      );
      expect(
        find.textContaining('RSVPs without a check-in · 2'),
        findsOneWidget,
      );
      expect(
        find.textContaining('7 RSVPs · 5 admitted · Ended'),
        findsOneWidget,
      );
      expect(byKey('event-scan-11'), findsNothing);
      await tapKey(t, 'event-scan-10');
      expect(desk.said, isEmpty);
      scanned = pass;
      await tapKey(t, 'event-scan-10');
      expect(desk.last.body, {
        'businessProfileId': 'hotel',
        'expectedStartsAt': desk.start,
        'pass': pass,
      });
      expect(find.text('Entry confirmed for one guest.'), findsOneWidget);
      expect(find.textContaining('7 RSVPs · 1 admitted'), findsOneWidget);
      expect(
        find.textContaining('RSVPs without a check-in · 6'),
        findsOneWidget,
      );
      desk.refuse = (409, 'ENTRY_INVALID', 'Already used');
      await tapKey(t, 'event-scan-10');
      expect(find.text('Entry confirmed for one guest.'), findsNothing);
      expect(find.textContaining('Entry refused.'), findsOneWidget);
      expect(find.textContaining('7 RSVPs · 1 admitted'), findsOneWidget);
    },
  );

  testWidgets(
    'a camera result after the server window closes cannot admit a guest',
    (t) async {
      // Neither the phone clock nor elapsed time can establish final counts.
      final desk = _Door()
        ..now = DateTime.utc(2020, 1, 1, 16, 45)
        ..liveFor = const Duration(seconds: 10);
      final camera = Completer<String?>();
      var scans = 0;
      await showPage(
        t,
        desk,
        entry,
        more: [
          authProvider.overrideWith((_) => _Member()),
          eventScannerProvider.overrideWithValue((context, {required title}) {
            scans++;
            return camera.future;
          }),
        ],
      );
      expect(find.text('Counts as of 1 Jan 2020, 16:45 GMT'), findsOneWidget);
      await tapKey(t, 'event-scan-10');
      expect(scans, 1);
      await t.pump(const Duration(seconds: 11));
      camera.complete(pass);
      await settle(t);
      expect(desk.said, isEmpty);
      expect(byKey('event-scan-10'), findsNothing);
      expect(find.textContaining('Scanning paused.'), findsOneWidget);
      expect(find.textContaining('7 RSVPs · 0 admitted · Ended'), findsNothing);
      expect(find.textContaining('Entry confirmed'), findsNothing);
      expect(desk.reports, 1);

      // Another phone checked in three guests before closing.
      desk.reportAge = const Duration(minutes: 1);
      desk.admitted = 3;
      await tapKey(t, 'attendance-refresh');
      expect(desk.reports, 2);
      expect(find.text('Counts as of 1 Jan 2020, 16:46 GMT'), findsOneWidget);
      expect(
        find.textContaining('7 RSVPs · 3 admitted · Ended'),
        findsOneWidget,
      );
      expect(
        find.textContaining('RSVPs without a check-in · 4'),
        findsOneWidget,
      );
      expect(find.textContaining('Scanning paused.'), findsNothing);
      expect(byKey('event-scan-10'), findsNothing);
    },
  );

  testWidgets('a server closure retires only the refused scan window', (
    t,
  ) async {
    final desk = _Door()..refuse = (409, 'ENTRY_CLOSED', 'Door closed');
    await showPage(
      t,
      desk,
      entry,
      more: [
        authProvider.overrideWith((_) => _Member()),
        eventScannerProvider.overrideWithValue(
          (context, {required title}) async => pass,
        ),
      ],
    );
    await tapKey(t, 'event-scan-10');
    expect(desk.said, hasLength(1));
    expect(desk.admitted, 0);
    expect(byKey('event-scan-10'), findsNothing);
    expect(find.textContaining('Scanning paused.'), findsOneWidget);
    expect(find.textContaining('refresh their code'), findsNothing);
    expect(find.textContaining('7 RSVPs · 5 admitted · Ended'), findsOneWidget);
    await tapKey(t, 'attendance-refresh');
    expect(byKey('event-scan-10'), findsOneWidget);
    expect(desk.said, hasLength(1));
    desk.refuse = (409, 'ENTRY_INVALID', 'Already used');
    await tapKey(t, 'event-scan-10');
    expect(byKey('event-scan-10'), findsOneWidget);
    expect(find.textContaining('Entry refused.'), findsOneWidget);
    expect(desk.admitted, 0);
  });

  testWidgets('a renewed report replaces the previous closing timer', (
    t,
  ) async {
    final desk = _Door()..liveFor = const Duration(seconds: 10);
    await showPage(
      t,
      desk,
      entry,
      more: [authProvider.overrideWith((_) => _Member())],
    );
    desk.liveFor = const Duration(minutes: 20);
    await tapKey(t, 'attendance-refresh');
    await t.pump(const Duration(seconds: 11));
    expect(byKey('event-scan-10'), findsOneWidget);
    expect(find.textContaining('Scanning paused.'), findsNothing);
    await t.pump(const Duration(minutes: 20));
    expect(byKey('event-scan-10'), findsNothing);
    expect(find.textContaining('Scanning paused.'), findsOneWidget);
    expect(desk.said, isEmpty);
  });

  for (final owner in [false, true]) {
    testWidgets(
      'event entry limits the desk to scanning and attendance (owner $owner)',
      (t) async {
        final desk = _Door(
          owner: owner,
          rights: owner ? [] : ['hotel.events.admit'],
        );
        await showPage(
          t,
          desk,
          entry,
          more: [
            authProvider.overrideWith((_) => _Member()),
            eventScannerProvider.overrideWithValue(
              (context, {required title}) async => pass,
            ),
          ],
        );
        expect(desk.reports, 1);
        expect(byKey('event-new'), findsNothing);
        expect(byKey('events-manage'), findsNothing);
        expect(byKey('news-write'), findsNothing);
        expect(byKey('day-new'), findsNothing);
        expect(byKey('event-scan-11'), findsNothing);
        await tapKey(t, 'event-scan-10');
        expect(desk.admitted, 1);
        expect(desk.reports, 2);
        expect(find.textContaining('7 RSVPs · 1 admitted'), findsOneWidget);
        desk.refuse = (403, 'EVENT_PERMISSION', 'Permission removed');
        await tapKey(t, 'event-scan-10');
        expect(byKey('event-scan-10'), findsNothing);
        expect(find.textContaining('RSVPs'), findsNothing);
        expect(
          find.text('You cannot admit guests for this hotel.'),
          findsOneWidget,
        );
        expect(desk.admitted, 1);
      },
    );
  }

  testWidgets(
    'a hotel publisher can still manage posters without reading attendance',
    (t) async {
      final desk = _Door(rights: ['marketing.publish']);
      await showPage(
        t,
        desk,
        page,
        more: [authProvider.overrideWith((_) => _Member())],
      );
      expect(byKey('event-new'), findsOneWidget);
      expect(byKey('events-manage'), findsOneWidget);
      expect(byKey('event-attendance'), findsNothing);
      expect(desk.reports, 0);
    },
  );

  for (final (category, right) in [
    ('HOSPITALITY', 'marketing.publish'),
    ('HOSPITALITY', 'hotel.front_desk.manage'),
    ('RETAIL', 'hotel.events.admit'),
  ]) {
    testWidgets('direct entry route rejects $category with only $right', (
      t,
    ) async {
      final desk = _Door(category: category, rights: [right]);
      await showPage(
        t,
        desk,
        entry,
        more: [authProvider.overrideWith((_) => _Member())],
      );
      expect(desk.reports, 0);
      expect(byKey('event-scan-10'), findsNothing);
      expect(byKey('event-new'), findsNothing);
      expect(find.textContaining('permission to admit guests'), findsOneWidget);
    });
  }

  testWidgets(
    'losing the door right while the camera is open discards its result',
    (t) async {
      final desk = _Door(rights: ['hotel.events.admit']);
      final camera = Completer<String?>();
      var scans = 0;
      await showPage(
        t,
        desk,
        entry,
        more: [
          authProvider.overrideWith((_) => _Member()),
          eventScannerProvider.overrideWithValue((context, {required title}) {
            scans++;
            return camera.future;
          }),
        ],
      );
      await tapKey(t, 'event-scan-10');
      expect(scans, 1);
      desk.rights
        ..clear()
        ..add('marketing.publish');
      ProviderScope.containerOf(
        t.element(find.byType(NewsScreen)),
        listen: false,
      ).invalidate(handsProvider('hotel'));
      await settle(t);
      expect(find.textContaining('RSVPs'), findsNothing);
      expect(byKey('event-scan-10'), findsNothing);
      camera.complete(pass);
      await settle(t);
      expect(desk.said, isEmpty);
      expect(find.text('Entry confirmed for one guest.'), findsNothing);
      expect(byKey('event-new'), findsNothing);
    },
  );

  testWidgets(
    'wrong hotel, impossible totals and uncertain scans fail closed',
    (t) async {
      final desk = _Door();
      await showPage(t, desk, page);
      final rows = await EventAttendance.load(desk.client, 'hotel');
      await expectLater(
        rows.last.admit(desk.client, pass),
        throwsFormatException,
      );
      expect(desk.said, isEmpty);
      for (final change in [
        {'businessProfileId': 'another'},
        {'attending': null},
        {'admitted': 8},
        {'eventLocation': false},
        {'eventLocation': 'Garden\nHall'},
      ]) {
        desk.changes = change;
        await expectLater(
          EventAttendance.load(desk.client, 'hotel'),
          throwsFormatException,
        );
      }
      for (final change in [
        {'businessProfileId': 'another'},
        {'storyId': '11'},
        {'admittedAt': null},
      ]) {
        desk.receipt = change;
        await expectLater(
          rows.first.admit(desk.client, pass),
          throwsFormatException,
        );
      }
    },
  );
}
