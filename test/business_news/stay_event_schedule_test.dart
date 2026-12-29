import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/business_news/stay_event_schedule.dart';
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

class _Desk extends BusinessServer {
  _Desk() : super(owner: false, rights: ['marketing.publish']);
  @override
  String get kind => 'HOSPITALITY';
  final start = DateTime.now().toUtc().add(const Duration(days: 4));
  DateTime get end => start.add(const Duration(hours: 1));
  Json changes = {};
  Json receipt = {};
  @override
  Answer read(String path, Map<String, String> query) {
    expect(path, '/stories/events/manage');
    expect(query, {'businessProfileId': 'hotel'});
    return (
      200,
      {
        'success': true,
        'events': [
          {
            'id': 12,
            'businessProfileId': 'hotel',
            'caption': '#event Jazz night',
            'eventStartsAt': start.toIso8601String(),
            'eventEndsAt': end.toIso8601String(),
            'attending': 6,
            'eventCapacity': 20,
            'eventLocation': 'Rooftop',
            ...changes,
          },
        ],
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) {
    expect(method, 'PUT');
    expect(path, '/stories/12/schedule');
    return (
      200,
      {
        'success': true,
        'storyId': '12',
        'cancelled': body['cancel'] == true,
        'eventStartsAt': body['eventStartsAt'] ?? body['expectedStartsAt'],
        'eventEndsAt': body['eventEndsAt'] ?? body['expectedEndsAt'],
        ...receipt,
      },
    );
  }
}

void main() {
  const news = NewsScreen(businessId: 'hotel');
  Future<void> show(WidgetTester t, _Desk desk) async {
    await showPage(
      t,
      desk,
      news,
      more: [authProvider.overrideWith((_) => _Member())],
    );
    await tapKey(t, 'events-manage');
    expect(find.textContaining('6 of 20 going'), findsOneWidget);
    await tapKey(t, 'event-edit-12');
  }

  testWidgets(
    'cancel requires separate confirmation and the reviewed schedule',
    (t) async {
      final desk = _Desk();
      await show(t, desk);
      await tapKey(t, 'event-cancel');
      expect(desk.said, isEmpty);
      expect(find.textContaining('remove its public post'), findsOneWidget);
      await tapKey(t, 'event-change');
      expect(desk.said, hasLength(1));
      expect(desk.last.body, {
        'businessProfileId': 'hotel',
        'expectedStartsAt': desk.start.toIso8601String(),
        'expectedEndsAt': desk.end.toIso8601String(),
        'cancel': true,
      });
      expect(find.text('Event cancelled.'), findsOneWidget);
    },
  );

  testWidgets('conflict offers a refresh without repeating cancellation', (
    t,
  ) async {
    final desk = _Desk();
    await show(t, desk);
    desk.refuse = (409, 'EVENT_CHANGED', 'Event changed.');
    await tapKey(t, 'event-cancel');
    await tapKey(t, 'event-change');
    expect(find.text('Event cancelled.'), findsNothing);
    expect(byKey('event-change'), findsNothing);
    await tapKey(t, 'events-refresh');
    expect(desk.said, hasLength(1));
  });

  testWidgets(
    'rescheduling checks old and new dates and matching acknowledgement',
    (t) async {
      final desk = _Desk();
      await showPage(t, desk, news);
      final event = (await HotelEvent.upcoming(desk.client, 'hotel')).single;
      final from = desk.start.add(const Duration(days: 1));
      final to = desk.end.add(const Duration(days: 1));
      await event.change(
        desk.client,
        cancel: false,
        from: from.toLocal(),
        to: to,
      );
      expect(desk.last.body, {
        'businessProfileId': 'hotel',
        'expectedStartsAt': desk.start.toIso8601String(),
        'expectedEndsAt': desk.end.toIso8601String(),
        'eventStartsAt': from.toIso8601String(),
        'eventEndsAt': to.toIso8601String(),
      });
      for (final mismatched in [
        {'storyId': '99'},
        {'cancelled': true},
        {'eventStartsAt': desk.start.toIso8601String()},
      ]) {
        desk.receipt = mismatched;
        await expectLater(
          event.change(desk.client, cancel: false, from: from, to: to),
          throwsFormatException,
        );
      }
      await expectLater(
        event.change(desk.client, cancel: false, from: to, to: from),
        throwsFormatException,
      );
      expect(desk.said, hasLength(4));
    },
  );

  testWidgets('ignore a different hotel or malformed guest counts', (t) async {
    final desk = _Desk();
    await showPage(t, desk, news);
    for (final change in [
      {'businessProfileId': 'other'},
      {'attending': 21},
      {'attending': null},
    ]) {
      desk.changes = change;
      await expectLater(
        HotelEvent.upcoming(desk.client, 'hotel'),
        throwsFormatException,
      );
    }
    expect(desk.said, isEmpty);
  });
}
