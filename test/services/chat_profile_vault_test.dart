import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/chat_server_fake.dart' show useSecureStorage;

Map<String, dynamic> _row(String type, {bool ticket = false}) => {
  'id': 'm1',
  'friendshipId': 'friend-1',
  'source': ticket ? 'TICKET' : 'DIRECT',
  'ticketId': ticket ? 'ticket-2' : null,
  'type': type,
  'senderId': 8,
  'createdAt': '2026-01-01T00:00:00.000Z',
  'expiresAt': null,
  if (type == 'LINK')
    'content': 'https://example.org/new'
  else
    'mediaUrl': '/uploads/chat/file',
};

Map<String, dynamic> _groupRow(String type) => _row(type)
  ..remove('friendshipId')
  ..remove('ticketId')
  ..['source'] = 'GROUP'
  ..['groupId'] = 'g-1';

Map<String, dynamic> _page(List<Map<String, dynamic>> rows, {String? next}) => {
  'success': true,
  'count': rows.length,
  'items': rows,
  'hasMore': next != null,
  'nextCursor': next,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = ChatProfileService.instance;
  late Map<String, dynamic> answer;
  late int status;
  final requests = <http.Request>[];
  setUpAll(() {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(answer),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  setUp(() {
    requests.clear();
    useSecureStorage({'auth_token': 'session-token'});
    status = 200;
    answer = _page([]);
  });

  test('group docs and media keep the group, cursor and expiry', () async {
    answer = _page([_groupRow('LINK')], next: 'A_B-37');
    final docs = await service.getGroupDocsAndLinks('g-1', limit: 3);
    expect(requests.single.url.path, endsWith('/group-chats/g-1/docs-links'));
    expect(requests.single.url.queryParameters, {'limit': '3'});
    expect(docs.items.single.source, 'GROUP');
    expect(docs.items.single.groupId, 'g-1');
    expect(docs.items.single.friendshipId, isNull);
    expect(docs.items.single.ticketId, isNull);
    expect(docs.items.single.content, 'https://example.org/new');
    expect(docs.hasMore, isTrue);
    answer = _page([_groupRow('DOCUMENT')]);
    await service.getGroupDocsAndLinks('g-1', cursor: docs.nextCursor);
    expect(requests.last.url.queryParameters['cursor'], 'A_B-37');
    answer = _page([
      _groupRow('VIDEO')..['expiresAt'] = '2000-01-01T00:00:00Z',
      _groupRow('VIDEO')..['expiresAt'] = '2099-12-25T02:00:00+02:00',
    ]);
    final media = await service.getGroupMedia(
      'g-1',
      type: 'video',
      cursor: 'M_1',
      limit: 2,
    );
    expect(requests.last.url.path, endsWith('/group-chats/g-1/media'));
    expect(requests.last.url.queryParameters, {
      'limit': '2',
      'type': 'VIDEO',
      'cursor': 'M_1',
    });
    expect(media.items.single.expiresAt, DateTime.utc(2099, 12, 25));
  });

  test(
    'group attachments cannot cross group or friendship boundaries',
    () async {
      for (final bad in [
        _row('IMAGE'),
        _row('IMAGE', ticket: true),
        _groupRow('IMAGE')..['groupId'] = 'g-2',
        _groupRow('IMAGE')..['friendshipId'] = 'friend-1',
        _groupRow('IMAGE')..['ticketId'] = 't',
        _groupRow('IMAGE')..['senderId'] = '8',
        _groupRow('IMAGE')..['senderId'] = 0,
        _groupRow('IMAGE')..remove('expiresAt'),
        _groupRow('IMAGE')..['expiresAt'] = 'later',
      ]) {
        answer = _page([bad]);
        await expectLater(service.getGroupMedia('g-1'), throwsFormatException);
      }
      answer = _page([_groupRow('IMAGE')])
        ..remove('hasMore')
        ..remove('nextCursor');
      await expectLater(service.getGroupMedia('g-1'), throwsFormatException);
      answer = _page([_row('IMAGE')..['groupId'] = 'g-1']);
      await expectLater(service.getMedia('friend-1'), throwsFormatException);
    },
  );

  test(
    'leaving a group neither retries nor falls back to friend routes',
    () async {
      status = 403;
      answer = {'success': false, 'message': 'Membership required'};
      await expectLater(
        service.getGroupDocsAndLinks('g-1', cursor: 'from-earlier'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
      expect(requests.single.url.path, endsWith('/group-chats/g-1/docs-links'));
    },
  );

  test('both sources retain order and the opaque continuation', () async {
    answer = _page([
      _row('DOCUMENT')..['content'] = 'report.pdf',
      _row('DOCUMENT', ticket: true),
    ], next: 'A_B-37');
    final first = await service.getDocsAndLinks('friend-1', limit: 2);
    expect(first.items.map((row) => row.source), ['DIRECT', 'TICKET']);
    expect(first.items.first.content, 'report.pdf');
    expect(first.items.last.ticketId, 'ticket-2');
    expect(first.items.first.friendshipId, 'friend-1');
    expect(first.count, 2);
    expect(first.hasMore, isTrue);
    expect(first.nextCursor, 'A_B-37');
    expect(requests.single.url.path, endsWith('/friends/friend-1/docs-links'));
    expect(requests.single.headers['Authorization'], 'Bearer session-token');
    expect(requests.single.url.queryParameters, {'limit': '2'});
    answer = _page([_row('LINK')]);
    final last = await service.getDocsAndLinks(
      'friend-1',
      cursor: first.nextCursor,
    );
    expect(last.hasMore, isFalse);
    expect(last.nextCursor, isNull);
    expect(requests.last.url.queryParameters, {
      'cursor': 'A_B-37',
      'limit': '50',
    });
  });

  test(
    'media continuation carries the selected type and the expiry instant',
    () async {
      answer = _page([
        _row('VIDEO')..['expiresAt'] = '2099-12-25T02:00:00+02:00',
      ]);
      final media = await service.getMedia(
        'friend-1',
        type: 'video',
        cursor: 'A_B-37',
        limit: 100,
      );
      expect(requests.single.url.path, endsWith('/friends/friend-1/media'));
      expect(requests.single.url.queryParameters, {
        'limit': '100',
        'type': 'VIDEO',
        'cursor': 'A_B-37',
      });
      expect(media.items.single.expiresAt, DateTime.utc(2099, 12, 25));
      expect(media.items.single.isExpired, isFalse);
    },
  );

  test(
    'a legacy first page remains readable but cannot be appended as page two',
    () async {
      answer = {
        'success': true,
        'count': 1,
        'items': [_row('IMAGE')..remove('expiresAt')],
      };
      final page = await service.getMedia('friend-1');
      expect(page.hasMore, isFalse);
      expect(page.items.single.expiresAt, isNull);
      await expectLater(
        service.getMedia('friend-1', cursor: 'abc'),
        throwsFormatException,
      );
    },
  );

  test(
    'elapsed, deleted and sealed rows are hidden without losing a continuation',
    () async {
      answer = _page([
        _row('DOCUMENT')..['expiresAt'] = '2020-01-01T00:00:00Z',
        _row('DOCUMENT')..['deletedAt'] = '2025-12-25T00:00:00Z',
        _row('DOCUMENT')..['metadata'] = {'e2ee': {}},
      ], next: 'next-2');
      final page = await service.getDocsAndLinks('friend-1');
      expect(page.items, isEmpty);
      expect(page.count, 0);
      expect(page.nextCursor, 'next-2');
    },
  );

  test('unreadable expiry must never become permanent', () async {
    for (final bad in [
      '',
      false,
      0,
      '2099-02-30T12:00:00Z',
      '2099-11-06T12:00:00',
      '2099-11-06T24:00:00Z',
    ]) {
      answer = _page([_row('IMAGE')..['expiresAt'] = bad]);
      await expectLater(service.getMedia('friend-1'), throwsFormatException);
    }
    answer = _page([_row('IMAGE')..remove('expiresAt')]);
    await expectLater(service.getMedia('friend-1'), throwsFormatException);
  });

  test(
    'foreign, unidentified and wrong-category rows cannot enter the page',
    () async {
      for (final bad in [
        _row('VIDEO')..['friendshipId'] = 'friend-2',
        _row('VIDEO')..['senderId'] = null,
        _row('VIDEO')..['source'] = 'OTHER',
        _row('VIDEO')..['id'] = '',
        _row('VIDEO', ticket: true)..['ticketId'] = null,
        _row('VIDEO')..['ticketId'] = 'ticket',
        _row('IMAGE'),
        _row('LINK'),
      ]) {
        answer = _page([bad]);
        await expectLater(
          service.getMedia('friend-1', type: 'VIDEO'),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'links use only the current web address and matching preview text',
    () async {
      answer = _page([
        for (final bad in [
          'mailto:a@example.org',
          '//outside',
          'https://user@example.org',
          'https://one https://two',
        ])
          _row('LINK')..['content'] = bad,
        _row('LINK')
          ..['mediaUrl'] = 'https://example.org/old'
          ..['linkPreview'] = {
            'url': 'https://example.org/old',
            'title': 'Old',
          },
        _row('LINK', ticket: true)
          ..['linkPreview'] = {
            'url': 'https://example.org/new',
            'title': 'Current',
            'image': 'https://example.org/other',
          },
      ]);
      final page = await service.getDocsAndLinks('friend-1');
      expect(page.items, hasLength(2));
      expect(page.items.first.content, 'https://example.org/new');
      expect(page.items.first.mediaUrl, isNull);
      expect(page.items.first.linkPreview, isNull);
      expect(page.items.last.linkPreview, {
        'url': 'https://example.org/new',
        'title': 'Current',
      });
    },
  );

  test(
    'malformed pages and stuck cursors are failures, never false end-of-history',
    () async {
      for (final bad in [
        _page([])..['hasMore'] = true,
        _page([], next: 'abc'),
        _page([], next: 'ab=12'),
        _page([], next: 'abc')..['hasMore'] = false,
        _page([])..remove('nextCursor'),
        _page([])..['count'] = 42,
        _page([])..remove('items'),
      ]) {
        answer = bad;
        await expectLater(
          service.getMedia('friend-1', cursor: 'abc'),
          throwsFormatException,
        );
      }
    },
  );

  test('bad arguments never issue a request', () async {
    for (final n in [0, 101]) {
      await expectLater(
        service.getDocsAndLinks('friend-1', limit: n),
        throwsRangeError,
      );
    }
    await expectLater(
      service.getMedia('friend-1', type: 'LINK'),
      throwsArgumentError,
    );
    for (final bad in ['', '&limit=3', 'x' * 1025]) {
      await expectLater(
        service.getMedia('friend-1', cursor: bad),
        throwsA(
          isA<ChatProfileServiceException>().having(
            (e) => e.code,
            'code',
            'INVALID_CURSOR',
          ),
        ),
      );
    }
    expect(requests, isEmpty);
  });

  test(
    'a refused cursor preserves the API code without fetching the first page again',
    () async {
      status = 400;
      answer = {
        'success': false,
        'code': 'INVALID_CURSOR',
        'message': 'Refresh the shared files list.',
      };
      await expectLater(
        service.getMedia('friend-1', cursor: 'other-scope'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 400)
              .having((e) => e.code, 'code', 'INVALID_CURSOR'),
        ),
      );
      expect(requests, hasLength(1));
    },
  );
}
