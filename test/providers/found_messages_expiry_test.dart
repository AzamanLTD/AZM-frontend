import 'dart:convert';

import 'package:azaman/providers/found_messages_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Search extends ApiClient {
  _Search(this.rows);
  final List<Map<String, dynamic>> rows;
  int calls = 0;
  String? lastEndpoint;

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    lastEndpoint = endpoint;
    calls++;
    return http.Response(jsonEncode({'data': rows}), 200);
  }
}

void main() {
  final start = DateTime.utc(2027, 1, 1);
  Map<String, dynamic> row(String id, {int? seconds}) => {
    'context': 'group',
    'conversationId': 'g1',
    'id': id,
    'content': 'a matching message',
    if (seconds != null)
      'expiresAt': start.add(Duration(seconds: seconds)).toIso8601String(),
  };

  test(
    'search drops expired, deleted and invalid hits while accepting legacy results',
    () {
      final original = row('ordinary');
      expect(FoundText.of(original, now: start), isNotNull);
      expect(
        FoundText.of({...original, 'expiresAt': null}, now: start),
        isNotNull,
      );
      expect(
        FoundText.of({...original, 'expiresAt': 'unknown'}, now: start),
        isNull,
      );
      expect(
        FoundText.of({
          ...original,
          'deletedAt': start.toIso8601String(),
        }, now: start),
        isNull,
      );
      expect(
        FoundText.of({...original, 'isDeleted': true}, now: start),
        isNull,
      );
      expect(FoundText.of(row('due', seconds: 0), now: start), isNull);
      expect(FoundText.of(row('gone', seconds: -1), now: start), isNull);
    },
  );

  for (final group in ['g1', null]) {
    testWidgets(
      'open ${group ?? "global"} search expires results without refetching',
      (tester) async {
        var now = start;
        final api = _Search([
          row('old', seconds: -1),
          row('first', seconds: 1),
          row('second', seconds: 3),
          row('same', seconds: 1),
          row('keep'),
        ]);
        MessageActionService.testClientOverride = api;
        addTearDown(() => MessageActionService.testClientOverride = null);
        final container = ProviderContainer(
          overrides: [foundMessageClockProvider.overrideWithValue(() => now)],
        );
        try {
          final query = foundMessagesProvider((
            words: 'matching',
            group: group,
            friendship: null,
          ));
          final sub = container.listen(query, (_, _) {});
          List<String> ids() =>
              sub.read().requireValue.map((hit) => hit.id).toList();
          await tester.pump(const Duration(milliseconds: 300));
          expect(ids(), ['first', 'second', 'same', 'keep']);
          now = start.add(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(ids(), ['second', 'keep']);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          now = start.add(const Duration(seconds: 4));
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
          expect(ids(), ['keep']);
          expect(api.calls, 1);
          expect(api.lastEndpoint, '/messages/search');
          sub.close();
          // Riverpod schedules auto-disposal for the next event turn.
          await tester.pump(const Duration(milliseconds: 1));
          expect(container.exists(query), isFalse);
        } finally {
          container.dispose();
        }
      },
    );
  }
}
