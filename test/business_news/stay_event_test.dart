import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/business_news/stay_event_publish.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../support/business_page_harness.dart';

class _Hotel extends BusinessServer {
  _Hotel({super.owner, super.rights, this.kind = 'HOSPITALITY'});

  @override
  final String kind;
  int reads = 0;

  @override
  Answer read(String path, Map<String, String> query) {
    reads++;
    if (path.startsWith('/ad-posts/active/')) {
      return (200, {'success': true, 'ads': []});
    }
    return path.endsWith('/followers')
        ? (
            200,
            {
              'data': {'total': 3, 'wantNews': 2},
            },
          )
        : (
            200,
            {
              'success': true,
              'broadcasts': [],
              'perWeek': 3,
              'leftThisWeek': 2,
            },
          );
  }

  @override
  Answer act(String method, String path, Json body) =>
      throw StateError('Unexpected write');
}

class _Api extends ApiClient {
  int calls = 0;
  late http.MultipartRequest upload;
  Json changes = {};
  int status = 201;

  @override
  Future<http.Response> uploadFile(
    Future<http.MultipartRequest> Function() build,
  ) async {
    calls++;
    upload = await build();
    final fields = upload.fields;
    return http.Response(
      jsonEncode({
        'success': true,
        'story': {
          'id': 's1',
          'businessProfileId': fields['linkedBizId'],
          'eventStartsAt': fields['eventStartsAt'],
          'eventEndsAt': fields['eventEndsAt'],
          'expiresAt': fields['eventEndsAt'],
          'eventLocation': fields['eventLocation'],
          'eventCapacity': int.tryParse(fields['eventCapacity'] ?? ''),
          ...changes,
        },
      }),
      status,
    );
  }
}

void main() {
  final now = DateTime.now().toUtc();
  final start = DateTime.utc(now.year, now.month, now.day + 3, 18);
  final end = start.add(const Duration(hours: 2));
  StayEventDraft draft({
    String title = 'Jazz #EVENT',
    String eventLocation = '',
    String capacity = '',
    DateTime? from,
    DateTime? to,
  }) => StayEventDraft(
    businessId: 'b1',
    title: title,
    eventLocation: eventLocation,
    capacity: capacity,
    start: from ?? start,
    end: to ?? end,
  );
  StoryUpload media({bool video = false}) => StoryUpload(
    bytes: Uint8List.fromList([1, 2, 3]),
    name: video ? 'short.mp4' : 'poster.jpg',
    type: video ? MediaType('video', 'mp4') : MediaType('image', 'jpeg'),
  );
  for (final video in [false, true]) {
    test(
      'hotel ${video ? "video" : "poster"} includes Ghana dates, one tag and no offer or audience',
      () async {
        final api = _Api();
        await draft().publish(api, media(video: video));
        expect(api.calls, 1);
        expect(api.upload.url.path, endsWith('/stories'));
        expect(api.upload.files.single.field, 'file');
        expect(api.upload.fields, {
          'linkedBizId': 'b1',
          'caption': '#event Jazz',
          'eventStartsAt': start.toIso8601String(),
          'eventEndsAt': end.toIso8601String(),
        });
      },
    );
  }
  test('sends only the trimmed event venue, omitting blank input', () async {
    final api = _Api();
    await draft(eventLocation: '  Roof terrace  ').publish(api, media());
    expect(api.upload.fields['eventLocation'], 'Roof terrace');
    await draft(eventLocation: '  ').publish(api, media());
    expect(api.upload.fields.containsKey('eventLocation'), isFalse);
    await draft(eventLocation: 'a' * 120).publish(api, media());
    expect(api.upload.fields['eventLocation'], 'a' * 120);
  });
  test(
    'optional capacity must be a positive whole number and be confirmed',
    () async {
      final api = _Api();
      for (final invalid in ['0', '-1', '100001', '3.5', '2e1', '0x10']) {
        await expectLater(
          draft(capacity: invalid).publish(api, media()),
          throwsA(isA<StoryPublishFailure>()),
        );
      }
      expect(api.calls, 0);
      await draft().publish(api, media());
      expect(api.upload.fields.containsKey('eventCapacity'), isFalse);
      await draft(capacity: ' 100000 ').publish(api, media());
      expect(api.upload.fields['eventCapacity'], '100000');
      for (final wrong in [null, 7, '3', 3.0]) {
        api.changes = {'eventCapacity': wrong};
        await expectLater(
          draft(capacity: '3').publish(api, media()),
          throwsA(
            isA<StoryPublishFailure>().having(
              (e) => e.mayBePosted,
              'unknown',
              true,
            ),
          ),
        );
      }
    },
  );
  test('a missing or changed room cannot confirm the event', () async {
    for (final venue in [null, 'Lobby']) {
      final api = _Api()..changes = {'eventLocation': venue};
      await expectLater(
        draft(eventLocation: 'Terrace').publish(api, media()),
        throwsA(
          isA<StoryPublishFailure>().having(
            (e) => e.mayBePosted,
            'unknown',
            true,
          ),
        ),
      );
      expect(api.calls, 1);
    }
  });
  test(
    'reject past dates, empty names, reversed times and multi-year listings before upload',
    () async {
      final api = _Api();
      for (final invalid in [
        draft(from: now),
        draft(eventLocation: 'a' * 121),
        draft(eventLocation: 'Roof\nterrace'),
        draft(eventLocation: 'Roof\u0090terrace'),
        draft(eventLocation: 'Roof\r'),
        draft(eventLocation: 'Roof\u2028terrace'),
        draft(title: '#event'),
        draft(title: 'a' * 500),
        draft(to: start),
        draft(to: now.add(const Duration(days: 366))),
      ]) {
        await expectLater(
          invalid.publish(api, media()),
          throwsA(isA<StoryPublishFailure>()),
        );
      }
      await expectLater(
        draft().publish(api, media().meant(closeFriends: true)),
        throwsA(isA<StoryPublishFailure>()),
      );
      expect(api.calls, 0);
    },
  );
  test(
    'legacy servers, wrong venues or mismatched expiry never confirm a scheduled event',
    () async {
      for (final changes in <Json>[
        {'eventStartsAt': null},
        {'eventLocation': 'Unexpected room'},
        {'eventEndsAt': null},
        {'expiresAt': start.toIso8601String()},
        {'businessProfileId': 'other'},
        {'id': ''},
      ]) {
        final api = _Api()..changes = changes;
        await expectLater(
          draft().publish(api, media()),
          throwsA(
            isA<StoryPublishFailure>().having(
              (e) => e.mayBePosted,
              'unknown',
              true,
            ),
          ),
        );
        expect(api.calls, 1);
      }
    },
  );
  test('access revoked during publication is a refusal', () async {
    final api = _Api()..status = 403;
    await expectLater(
      draft().publish(api, media()),
      throwsA(
        isA<StoryPublishFailure>().having(
          (e) => e.mayBePosted,
          'unknown',
          false,
        ),
      ),
    );
    expect(api.calls, 1);
  });
  const news = NewsScreen(businessId: 'b1');
  testWidgets(
    'publish-only hotel staff can compose inline without reading broadcasts',
    (t) async {
      final server = _Hotel(owner: false, rights: ['marketing.publish']);
      await showPage(t, server, news);
      await tapKey(t, 'event-new');
      expect(byKey('event-title'), findsOneWidget);
      expect(byKey('event-location'), findsOneWidget);
      expect(byKey('event-capacity'), findsOneWidget);
      expect(byKey('news-write'), findsNothing);
      expect(t.widget<SettingsButton>(byKey('event-publish')).onTap, isNull);
      expect(server.reads, 0);
      expect(server.said, isEmpty);
    },
  );
  testWidgets('hotel owner also keeps regular news', (t) async {
    await showPage(t, _Hotel(), news);
    expect(byKey('event-new'), findsOneWidget);
    expect(byKey('news-write'), findsOneWidget);
  });
  testWidgets('view and broadcast do not grant event publishing', (t) async {
    await showPage(
      t,
      _Hotel(owner: false, rights: ['marketing.view', 'followers.broadcast']),
      news,
    );
    expect(byKey('event-new'), findsNothing);
  });
  testWidgets('retail owners do not get hotel event actions', (t) async {
    await showPage(t, _Hotel(kind: 'RETAIL'), news);
    expect(byKey('event-new'), findsNothing);
  });
}
