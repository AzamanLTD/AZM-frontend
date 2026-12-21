import 'dart:convert';
import 'package:azaman/screens/friends/context_inbox.dart';
import 'package:azaman/screens/marketplace/order_comparison.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends ApiClient {
  bool allowed = true;
  final calls = <String>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('$endpoint ${headers?['x-azaman-business']}');
    final message = {
      'id': 'm',
      'text': 'Bring towels',
      'createdAt': '2026-12-21T08:00:00Z',
      'mine': false,
      'senderType': 'business',
    };
    return http.Response(
      jsonEncode({
        'success': true,
        'canChat': allowed,
        'messages': [message],
        'conversations': [
          {
            'businessId': 'b',
            'businessName': 'Bay Hotel',
            'member': {
              'id': 'p',
              'name': 'Jo',
              'role': 'Desk',
              'azamanId': 'AZM-123456789',
            },
            'lastMessage': message,
            'lastMessagePreview': 'Reception',
            'canReply': true,
          },
        ],
        'report': {
          'currency': 'GHS',
          'date': '2026-12-21',
          'previousDate': '2026-11-21',
          'orders': 2,
          'completed': 3,
          'revenueGhs': '100.10',
          'completedWithoutCedi': 1,
          'inProgress': true,
          'monthToDate': {
            'from': '2026-12-01',
            'previousFrom': '2026-11-01',
            'revenueGhs': '200.00',
            'previousRevenueGhs': '0.00',
          },
        },
      }),
      200,
    );
  }
}

Future<_Api> _open(WidgetTester t, Widget child, {bool allowed = true}) async {
  SharedPreferences.setMockInitialValues({});
  final api = _Api()..allowed = allowed;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        shopReplyEventsProvider.overrideWithValue(const Stream.empty()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(height: 580, child: child),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('Work inbox opens the right job without selecting it in Work', (
    t,
  ) async {
    final api = await _open(t, const ContextInbox(work: true));
    await t.tap(find.text('Jo'));
    await t.pumpAndSettle();
    expect(api.calls.last, '/business-os/employees/team/p/messages b');
    expect(find.textContaining('Add friend'), findsOneWidget);
    await t.tap(find.textContaining('Add friend'));
    await t.pumpAndSettle();
    expect(find.textContaining('Your work messages stay here'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
  });
  testWidgets('off duty hides all work previews even on a stale response', (
    t,
  ) async {
    await _open(t, const ContextInbox(work: true), allowed: false);
    expect(find.text('Jo'), findsNothing);
    expect(find.textContaining('Clock in'), findsOneWidget);
  });
  testWidgets('Marketplace opens support and never offers friendship', (
    t,
  ) async {
    final api = await _open(t, const ContextInbox(work: false));
    await t.tap(find.text('Bay Hotel'));
    await t.pumpAndSettle();
    expect(api.calls.last, '/direct-messages/my-thread?businessId=b null');
    expect(find.text('Bring towels'), findsOneWidget);
    expect(find.textContaining('Add friend'), findsNothing);
    expect(find.byTooltip('Send reply'), findsOneWidget);
  });
  testWidgets('Ghana periods preserve null, partial and zero sales', (t) async {
    final api = await _open(t, const OrderComparison('b'));
    expect(api.calls.single, '/business/order-report b');
    expect(find.text('GH₵ 100.10'), findsOneWidget);
    expect(find.textContaining('1 without cedi'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await t.tap(find.text('Month to date'));
    await t.pumpAndSettle();
    expect(find.text('GH₵ 0.00'), findsOneWidget);
    expect(find.text('GH₵ 200.00'), findsOneWidget);
  });
}
