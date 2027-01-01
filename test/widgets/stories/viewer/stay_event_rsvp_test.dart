import 'dart:async';
import 'dart:convert';

import 'package:azaman/experience/gateways/story_gateway.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show BusinessStory;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:azaman/widgets/stories/viewer/stay_event_rsvp.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';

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

class _Hotels extends BusinessSearchNotifier {
  _Hotels() : super(BusinessService()) {
    state = BusinessSearchState(
      results: [
        BusinessProfile.fromJson({
          'id': 'hotel',
          'bizId': 'BIZ',
          'businessName': 'Inn',
          'category': 'HOSPITALITY',
        }),
      ],
    );
  }
}

class _Viewer extends Fake implements StoryGateway {
  @override
  Set<StoryCapability> get capabilities => const {StoryCapability.view};

  @override
  Future<void> markViewed(String storyId) async {}
}

class _Api extends ApiClient {
  int reads = 0;
  final writes = <Map<String, dynamic>>[];
  http.Response data = reply(false, 1);
  Completer<http.Response>? pendingRead;
  Completer<http.Response>? pending;
  late http.Response entry;
  final requests = <Map<String, dynamic>>[];

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    expect(endpoint, '/stories/s1/entry-pass');
    expect(requireAuth, isTrue);
    requests.add(body);
    return entry;
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/stories/s1/rsvp');
    expect(requireAuth, isTrue);
    reads++;
    return pendingRead?.future ?? Future.value(data);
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
  final end = scheduled.add(const Duration(hours: 3));
  testWidgets('Stay opens a live poster through RSVP to the guest QR', (
    t,
  ) async {
    final now = DateTime.now().toUtc();
    final start = now.subtract(const Duration(hours: 1));
    final story = BusinessStory(
      id: 's1',
      userId: '6',
      businessProfileId: 'hotel',
      mediaUrl: 'https://cdn.example.com/music.jpg',
      caption: 'Music night #event',
      createdAt: start,
      eventStartsAt: start,
      expiresAt: scheduled,
    );
    final api = _Api()
      ..data = reply(true, 1)
      ..entry = http.Response(
        jsonEncode({
          'success': true,
          'storyId': 's1',
          'businessProfileId': 'hotel',
          'eventStartsAt': start.toIso8601String(),
          'issuedAt': now.add(const Duration(minutes: 3)).toIso8601String(),
          'expiresAt': now.add(const Duration(minutes: 4)).toIso8601String(),
          'pass': 'AZEVENT1.${'b' * 43}',
        }),
        200,
      );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          eventGuestProvider.overrideWithValue('guest'),
          businessSearchProvider.overrideWith((ref) => _Hotels()),
          stayEventStories.overrideWith((ref, id) async => [story]),
          storyGatewayProvider.overrideWithValue(_Viewer()),
          storyShopProvider.overrideWith(
            (ref, id) async => const StoryShop(
              id: 'hotel',
              bizId: 'BIZ',
              name: 'Inn',
              vertical: 'HOSPITALITY',
              state: StoryShopState.ready,
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StayEvents(query: '', bottomPadding: 0)),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Music night'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 650));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('story-event-rsvp')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 650));
    await t.pump();
    await t.tap(find.text('Show entry code'));
    await t.pump();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(api.requests.single['expectedStartsAt'], start.toIso8601String());
    await t.pumpWidget(const SizedBox.shrink());
  });
  Future<void> show(
    WidgetTester tester,
    _Api api, {
    bool closed = false,
    DateTime? ends,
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
                endsAt: (ends ?? end).toLocal(),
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
      {
        'going': true,
        'expectedStartsAt': scheduled.toIso8601String(),
        'expectedEndsAt': end.toIso8601String(),
      },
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
      'expectedEndsAt': end.toIso8601String(),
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

  testWidgets('a full event can be checked again without claiming a place', (
    t,
  ) async {
    final api = _Api()..data = reply(false, 2);
    await show(t, api);
    expect(find.text('This event is full.'), findsOneWidget);
    expect(find.text('Join guest list'), findsNothing);
    await t.tap(find.text('Check status'));
    await t.pumpAndSettle();
    expect(api.reads, 2);
    expect(find.text('This event is full.'), findsOneWidget);

    api.pendingRead = Completer<http.Response>();
    await t.tap(find.text('Check status'));
    await t.pump();
    expect(find.text('Check status'), findsNothing);
    expect(find.text('Join guest list'), findsNothing);
    api.pendingRead!.complete(reply(false, 1));
    await t.pumpAndSettle();
    expect(api.reads, 3);
    expect(api.writes, isEmpty);
    expect(api.requests, isEmpty);
    expect(find.text('1 of 2 places taken'), findsOneWidget);
    expect(find.text('You’re going.'), findsNothing);

    api.data = reply(true, 2);
    await t.tap(find.text('Join guest list'));
    await t.pumpAndSettle();
    expect(api.writes.single, {
      'going': true,
      'expectedStartsAt': scheduled.toIso8601String(),
      'expectedEndsAt': end.toIso8601String(),
    });
    expect(find.text('You’re going.'), findsOneWidget);
    expect(find.text('Cancel RSVP'), findsOneWidget);
    expect(find.text('Check status'), findsNothing);
  });

  testWidgets('a different event or a closed list cannot unlock joining', (
    t,
  ) async {
    final api = _Api()..data = reply(false, 2);
    await show(t, api);
    api.data = reply(false, 1, id: 's2');
    await t.tap(find.text('Check status'));
    await t.pumpAndSettle();
    expect(find.text('Could not check your RSVP.'), findsOneWidget);
    expect(find.text('Join guest list'), findsNothing);
    expect(find.text('Check status'), findsOneWidget);

    api.data = reply(false, 2);
    await show(t, api, closed: true);
    expect(find.text('RSVPs have closed.'), findsOneWidget);
    expect(find.text('Check status'), findsNothing);
    expect(find.text('Join guest list'), findsNothing);
    expect(api.writes, isEmpty);
    expect(api.requests, isEmpty);
  });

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

  testWidgets('the entry action retires while the poster stays open', (
    t,
  ) async {
    final api = _Api()..data = reply(true, 1);
    await show(
      t,
      api,
      closed: true,
      ends: DateTime.now().add(const Duration(seconds: 5)),
    );
    expect(find.text('Show entry code'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    expect(find.text('This event has ended.'), findsOneWidget);
    expect(find.text('Show entry code'), findsNothing);
    expect(find.text('Check status'), findsNothing);
    await show(
      t,
      api,
      closed: true,
      ends: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    expect(api.reads, 1);
    expect(api.requests, isEmpty);
  });

  testWidgets('only a matching live RSVP can display or replace its code', (
    t,
  ) async {
    final api = _Api()..data = reply(true, 1);
    final start = scheduled
        .subtract(const Duration(hours: 2))
        .toIso8601String();
    final identity = {
      'success': true,
      'storyId': 's1',
      'businessProfileId': 'hotel',
      'eventStartsAt': start,
    };
    final pass = {
      ...identity,
      'pass': 'AZEVENT1.${'a' * 43}',
      'issuedAt': DateTime.now().toUtc().toIso8601String(),
      'expiresAt': DateTime.now()
          .toUtc()
          .add(const Duration(seconds: 45))
          .toIso8601String(),
    };
    await show(t, api);
    expect(find.text('Show entry code'), findsNothing);
    await show(t, api, closed: true);
    for (final bad in [
      {'businessProfileId': 'different'},
      {'storyId': 's2'},
      {'pass': '123'},
      {'expiresAt': start},
      {'issuedAt': start},
      {'issuedAt': null},
      {'success': false},
    ]) {
      api.entry = http.Response(jsonEncode({...pass, ...bad}), 200);
      await t.tap(find.text('Show entry code'));
      await t.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
    }
    api.entry = http.Response(jsonEncode(pass), 200);
    await t.tap(find.text('Show entry code'));
    await t.pumpAndSettle();
    expect(api.requests.last, {
      'businessProfileId': 'hotel',
      'expectedStartsAt': start,
    });
    expect(find.byType(QrImageView), findsOneWidget);
    await t.pump(const Duration(seconds: 46));
    expect(find.byType(QrImageView), findsNothing);
    api.entry = http.Response(
      jsonEncode({
        ...identity,
        'admittedAt': DateTime.now().toUtc().toIso8601String(),
      }),
      200,
    );
    await t.tap(find.text('Show entry code'));
    await t.pumpAndSettle();
    expect(find.text('Your entry is confirmed.'), findsOneWidget);
    expect(find.text('Show entry code'), findsNothing);
  });
}
