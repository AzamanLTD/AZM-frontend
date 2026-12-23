import 'dart:convert';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/team_chat.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Api extends ApiClient {
  final posts = <String>[];
  final stores = <String?>[];
  bool fail = true;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    stores.add(headers?['x-azaman-business']);
    if (endpoint.endsWith('/team')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'canChat': true,
          'members': [
            for (final id in ['one', 'two'])
              {
                'name': 'Same name',
                'id': id,
                'role': 'FRONT_DESK',
                'onDuty': id == 'one',
              },
          ],
        }),
        200,
      );
    }
    expect(endpoint, endsWith('/team/two/messages'));
    return http.Response('{"success":true,"messages":[]}', 200);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    stores.add(headers?['x-azaman-business']);
    expect(endpoint, endsWith('/team/two/messages'));
    posts.add(body['requestId']);
    if (fail) return http.Response('{"success":true}', 200);
    return http.Response(
      jsonEncode({
        'success': true,
        'message': {
          'id': 'ok',
          'text': body['text'],
          'mine': true,
          'createdAt': '2026-12-21T12:00:00Z',
        },
      }),
      200,
    );
  }
}

void main() {
  test(
    'missing workplace is never silently replaced by the first job',
    () async {
      final api = _Api();
      await expectLater(TeamChat(api, '').members(), throwsFormatException);
      expect(api.stores, isEmpty);
    },
  );
  testWidgets('off-duty chat uses a stable identity and retries only on tap', (
    tester,
  ) async {
    final api = _Api();
    const job = Workplace(
      id: 'shop2',
      businessName: 'Second store',
      vertical: 'Shop',
      roleLabel: 'Cashier',
      highestRole: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          currentWorkplaceProvider.overrideWithValue(job),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: WorkTeamTab(
              workplace: job,
              tone: WorkTone.of(job),
              bottomInset: 0,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Same name'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('message-two')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Can you cover Friday?');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Send not confirmed'), findsOneWidget);
    expect(api.posts, hasLength(1));
    api.fail = false;
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(api.posts, hasLength(2));
    expect(api.posts.first, api.posts.last);
    expect(api.stores, everyElement('shop2'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('Can you cover Friday?'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
}
