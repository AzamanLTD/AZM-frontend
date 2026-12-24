// A passenger asks a coach operator about a trip: the first message names the
// trip, the rest is the ordinary conversation, and every refusal is told.
import 'dart:async';
import 'dart:convert';

import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/marketplace/transit/ask_operator.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _message(String id, String text, String role) => {
  'id': id,
  'text': text,
  'senderType': role,
  'createdAt': '2026-12-20T10:00:00Z',
};

class _Api extends ApiClient {
  final events = StreamController<void>.broadcast();
  final posts = <(String, Map<String, dynamic>)>[];
  final messages = <Map<String, dynamic>>[];
  ApiException? refusal;

  http.Response _ok(Object body) => http.Response(jsonEncode(body), 200);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/direct-messages/my-thread?businessId=bp-1');
    return _ok({'success': true, 'messages': messages});
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    posts.add((endpoint, body));
    if (refusal != null) throw refusal!;
    return _ok({
      'success': true,
      'message': _message('m${posts.length}', 'sent ${body['text']}', 'user'),
    });
  }
}

ApiException _refused(int status, String? code, String message) =>
    ApiException(statusCode: status, code: code, message: message);

Future<void> _open(WidgetTester t, _Api api) async {
  addTearDown(api.events.close);
  SharedPreferences.setMockInitialValues({});
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopReplyEventsProvider.overrideWithValue(api.events.stream),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => askOperator(
              context,
              businessId: 'bp-1',
              tripId: 't-1',
              operatorName: 'VIP Jeoun',
              origin: 'Accra',
              destination: 'Kumasi',
              departureAt: DateTime(2026, 12, 24, 14, 30),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

Future<void> _send(WidgetTester t, String text) async {
  await t.enterText(find.byType(TextField), text);
  await t.pump();
  final question = find.byTooltip('Send question');
  await t.tap(
    question.evaluate().isEmpty ? find.byTooltip('Send reply') : question,
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the first message names the trip, the next ones do not', (
    t,
  ) async {
    final api = _Api();
    await _open(t, api);
    expect(find.text('VIP Jeoun'), findsOneWidget);
    expect(
      find.text('About Accra → Kumasi, Thu, Dec 24, 2:30 PM'),
      findsOneWidget,
    );
    expect(find.textContaining('pickup'), findsNothing);
    await _send(t, 'Where do you stop?');
    await _send(t, 'Thanks');
    expect(api.posts.map((p) => p.$1), [
      '/direct-messages/trip-question',
      '/direct-messages/my-thread',
    ]);
    expect(api.posts.first.$2, {
      'businessId': 'bp-1',
      'tripId': 't-1',
      'text': 'Where do you stop?',
    });
    expect(api.posts.last.$2, {'businessId': 'bp-1', 'text': 'Thanks'});
    expect(find.text('sent Thanks'), findsOneWidget);
  });

  for (final (name, refusal, words) in [
    (
      'a block, without saying who blocked whom',
      _refused(403, 'CANNOT_CONTACT', 'You cannot send this to them.'),
      'You cannot contact this operator.',
    ),
    (
      'a closed trip',
      _refused(
        409,
        'TRIP_CLOSED',
        'This trip is no longer open. Ask about another departure.',
      ),
      'This trip is no longer open. Ask about another departure.',
    ),
    (
      'a server without this yet',
      _refused(404, null, 'Request failed with status 404'),
      'Messages to operators are not available yet. Your question was not '
          'sent.',
    ),
  ]) {
    testWidgets('says plainly: $name', (t) async {
      final api = _Api()..refusal = refusal;
      await _open(t, api);
      await _send(t, 'Hello?');
      expect(find.text(words), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('You'), findsNothing);
      // Looking again does not lose the reason or offer a dead box.
      await t.tap(find.byTooltip('Refresh messages'));
      await t.pumpAndSettle();
      expect(find.text(words), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testWidgets('a closed trip leaves an open conversation usable', (t) async {
    final api = _Api()
      ..messages.add(_message('m0', 'We stop at Nkawkaw', 'business'))
      ..refusal = _refused(409, 'TRIP_CLOSED', 'This trip is no longer open.');
    await _open(t, api);
    await _send(t, 'I left a bag');
    expect(find.text('This trip is no longer open.'), findsOneWidget);
    api.refusal = null;
    await _send(t, 'I left a bag');
    expect(api.posts.last.$1, '/direct-messages/my-thread');
    expect(find.text('sent I left a bag'), findsOneWidget);
  });

  testWidgets('a booked trip offers it only when the operator is known', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final colors = ThemeProvider().colors;
    for (final (tripId, offered) in [('t-1', true), (null, false)]) {
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: RideTicketSheet(
                colors: colors,
                trip: TransitBookingSummary.fromJson({
                  'id': 'b1',
                  'status': 'CANCELLED',
                  'tripId': tripId,
                  'businessProfileId': 'bp-1',
                  'businessProfile': {'id': 'bp-1', 'businessName': 'VIP'},
                }),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      expect(
        find.byKey(const ValueKey('ride-ticket-ask')),
        offered ? findsOneWidget : findsNothing,
      );
    }
  });
}
