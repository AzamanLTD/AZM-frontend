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
  final now = DateTime.now().toUtc();
  String get start => now.subtract(const Duration(hours: 1)).toIso8601String();
  int admitted = 0;
  Json changes = {};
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
        'asOf': now.toIso8601String(),
        'events': [
          for (final id in [10, 11])
            {
              'id': id,
              'businessProfileId': 'hotel',
              'caption': '#event Concert',
              'eventStartsAt': start,
              'eventEndsAt': now
                  .add(Duration(minutes: id == 10 ? 60 : -10))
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
      desk.refuse = (409, 'ENTRY_INVALID', 'Already used');
      await tapKey(t, 'event-scan-10');
      expect(find.text('Entry confirmed for one guest.'), findsNothing);
      expect(find.textContaining('Entry refused.'), findsOneWidget);
      expect(find.textContaining('7 RSVPs · 1 admitted'), findsOneWidget);
    },
  );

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
