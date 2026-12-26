// What the app asks the block and report routes, and what it says when they do
// not answer the way it needs.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/services/api_client.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late List<(String, Object?)> asked;
  late http.Response Function() answer;

  http.Response json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );

  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        final path = request.url.path;
        asked.add((
          '${request.method} ${path.substring(path.indexOf('/api') + 4)}',
          request.body.isEmpty ? null : jsonDecode(request.body),
        ));
        return answer();
      }),
    );
  });
  setUp(() => asked = []);

  const service = SafetyService();
  const message = ReportTarget(ReportTargetType.directMessage, 'm9');

  Future<String> refusalOf(Future<Object?> Function() work) async {
    try {
      await work();
    } on SafetyException catch (e) {
      return e.message;
    }
    fail('It should not have gone through');
  }

  test('a report carries the target, the reason and a trimmed note', () async {
    answer = () => json(201, {
      'success': true,
      'report': {'id': 'r1', 'status': 'OPEN'},
    });
    await service.report(
      message,
      reason: ReportReason.childSafety,
      details: '  please look  ',
    );
    await service.report(message, reason: ReportReason.spam, details: '   ');
    expect(asked.map((a) => a.$1), ['POST /reports', 'POST /reports']);
    expect(asked.map((a) => a.$2), [
      {
        'targetType': 'DIRECT_MESSAGE',
        'targetId': 'm9',
        'reason': 'CHILD_SAFETY',
        'details': 'please look',
      },
      {'targetType': 'DIRECT_MESSAGE', 'targetId': 'm9', 'reason': 'SPAM'},
    ]);
  });

  test('reporting the same thing again is still a sent report', () async {
    answer = () => json(200, {
      'success': true,
      'report': {'id': 'r1', 'status': 'OPEN'},
    });
    await service.report(message, reason: ReportReason.scam);
  });

  test('every target and reason has the word the server knows', () {
    expect(ReportTargetType.values.map((t) => t.wire).toSet(), {
      'USER',
      'DIRECT_MESSAGE',
      'GROUP_MESSAGE',
      'GROUP',
      'STORY',
      'BUSINESS_STORY',
      'BUSINESS',
      'PRODUCT',
      'REVIEW',
    });
    expect(ReportReason.values.map((r) => r.wire).toSet(), {
      'SPAM',
      'SCAM',
      'HARASSMENT',
      'HATE',
      'NUDITY',
      'VIOLENCE',
      'CHILD_SAFETY',
      'IMPERSONATION',
      'OTHER',
    });
  });

  test('a server without the routes: it could not be sent', () async {
    answer = () => json(404, {'success': false, 'message': 'Route not found'});
    expect(
      await refusalOf(() => service.report(message, reason: ReportReason.spam)),
      startsWith('Your report could not be sent.'),
    );
    expect(
      await refusalOf(() => service.block(2)),
      contains('This person is not blocked.'),
    );
    expect(
      await refusalOf(() => service.unblock(2)),
      contains('still blocked'),
    );
    expect(await refusalOf(service.blocks), contains('not available'));
  });

  test('an answer without the proof is not a success', () async {
    answer = () => json(200, {'success': true});
    expect(
      await refusalOf(() => service.report(message, reason: ReportReason.spam)),
      'Your report could not be sent. Try again.',
    );
    expect(
      await refusalOf(() => service.block(2)),
      'This person could not be blocked. Try again.',
    );
    expect(
      await refusalOf(() => service.unblock(2)),
      'This person could not be unblocked. Try again.',
    );
    expect(await refusalOf(service.blocks), contains('could not be loaded'));
  });

  test('no connection: it could not be sent', () async {
    answer = () => throw http.ClientException('offline');
    expect(
      await refusalOf(() => service.report(message, reason: ReportReason.spam)),
      'Your report could not be sent. Try again.',
    );
  });

  test('block, unblock and the list', () async {
    answer = () => json(200, {'success': true, 'blocked': true});
    await service.block(2);
    answer = () => json(200, {'success': true, 'blocked': false});
    await service.unblock(2);
    answer = () => json(200, {
      'success': true,
      'blocks': [
        {
          'user': {
            'id': 2,
            'username': 'ama',
            'displayName': 'Ama Owusu',
            'profilePictureUrl': null,
          },
          'blockedAt': '2026-12-20T10:00:00.000Z',
        },
        {
          'user': {'id': 3, 'username': 'kofi', 'displayName': ''},
          'blockedAt': null,
        },
        {'user': null},
      ],
    });
    final people = await service.blocks();
    expect(asked.map((a) => a.$1), [
      'POST /blocks',
      'DELETE /blocks/2',
      'GET /blocks',
    ]);
    expect(asked.first.$2, {'userId': 2});
    expect(people.map((p) => p.name), ['Ama Owusu', 'kofi']);
    expect(people.first.blockedAt, DateTime.utc(2026, 12, 20, 10));
    expect(people.last.blockedAt, isNull);
  });

  test('a refusal between two people never says who blocked whom', () {
    expect(
      cannotContactText(
        ApiException(message: 'x', statusCode: 403, code: 'CANNOT_CONTACT'),
      ),
      'You cannot send this to them.',
    );
    expect(
      cannotContactText(ApiException(message: 'x', statusCode: 403)),
      isNull,
    );
    expect(cannotContactText(StateError('x')), isNull);
  });
}
