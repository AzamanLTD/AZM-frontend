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
  _Door() : super(owner: false, rights: ['marketing.publish']);

  @override
  String get kind => 'HOSPITALITY';
  final now = DateTime.now().toUtc();
  String get start => now.subtract(const Duration(hours: 1)).toIso8601String();
  int admitted = 0;
  Json changes = {};
  Json receipt = {};

  @override
  Answer read(String path, Map<String, String> query) {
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
