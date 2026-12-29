import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Member extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Ama',
    'email': 'ama@example.test',
    'role': 'USER',
  });
}

class _Api extends Fake implements ApiClient {
  final now = DateTime.now().toUtc();
  final pending = Completer<void>();
  final writes = <Map<String, dynamic>>[];
  final paths = <String>[];
  final reads = <String>[];
  bool liked = false;
  bool changed = false;

  Map<String, dynamic> event(int id, String title, int hours, int count) => {
    'hotel': {
      'id': 'h$id',
      'bizId': 'BIZ-$id',
      'businessName': 'Hotel $id',
      'category': 'HOSPITALITY',
    },
    'story': {
      'id': id,
      'businessProfileId': 'h$id',
      'caption': '$title #event',
      'mediaUrl': 'poster',
      'eventStartsAt': now.add(Duration(hours: hours)).toIso8601String(),
      'createdAt': now.subtract(const Duration(days: 2)).toIso8601String(),
      'expiresAt': now.add(const Duration(days: 1)).toIso8601String(),
      'likeCount': count,
      'liked': id == 1 && liked,
    },
  };

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    reads.add(endpoint);
    return http.Response(
      jsonEncode({
        'success': true,
        'events': [
          event(1, 'On the roof', -1, liked ? 2 : 1),
          event(2, 'Jazz', 8, 12),
          event(3, 'Cooking', 3, 0),
          {
            ...event(4, 'Mismatch', 6, 2),
            'story': event(3, 'Wrong hotel', 5, 5)['story'],
          },
        ],
      }),
      200,
    );
  }

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    paths.add(endpoint);
    writes.add(body);
    await pending.future;
    if (!changed) liked = body['liked'] == true;
    return http.Response(
      jsonEncode({
        'success': true,
        'storyId': changed ? 'other' : '1',
        'liked': body['liked'],
        'likeCount': liked ? 2 : 1,
      }),
      200,
    );
  }
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((_) => _Member()),
        apiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: Scaffold(body: StaySpotlight())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Stay preserves server ranking, uses one read and waits for a confirmed like',
    (tester) async {
      final api = _Api();
      await _pump(tester, api);
      expect(api.reads, ['/stories/events/discovery']);
      expect(find.text('ON NOW'), findsOneWidget);
      expect(find.text('Wrong hotel'), findsNothing);
      expect(
        tester.getCenter(find.text('Jazz')).dx,
        lessThan(tester.getCenter(find.text('Cooking')).dx),
      );
      final button = find.byKey(const ValueKey('stay-event-like-1'));
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button);
      expect(api.paths, ['/stories/1/like']);
      expect(api.writes.single, {
        'liked': true,
        'expectedStartsAt': api.now
            .subtract(const Duration(hours: 1))
            .toIso8601String(),
      });
      expect(find.byTooltip('Unlike event'), findsNothing);
      api.pending.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlike event'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(api.writes.last['liked'], isFalse);
      expect(find.byTooltip('Unlike event'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a receipt for a different poster does not change this heart', (
    tester,
  ) async {
    final api = _Api()..changed = true;
    await _pump(tester, api);
    api.pending.complete();
    await tester.tap(find.byKey(const ValueKey('stay-event-like-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not confirm your like'), findsOneWidget);
    expect(find.byTooltip('Unlike event'), findsNothing);
    expect(api.reads, [
      '/stories/events/discovery',
      '/stories/events/discovery',
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'old or inconsistent posters have no voting state and bad ids stay offline',
    () async {
      final api = _Api();
      final service = MarketplaceBookingService(apiClient: api);
      final raw = api.event(3, 'Show', 4, 0)['story'] as Map<String, dynamic>;
      for (final values in [
        {...raw, 'liked': true},
        {...raw, 'liked': null},
        {...raw, 'likeCount': -2},
      ]) {
        final story = BusinessStory.fromJson(values);
        expect(story.liked, isNull);
        expect(story.likeCount, isNull);
      }
      final bad = BusinessStory.fromJson({...raw, 'id': '1/other'});
      await expectLater(
        service.setStayEventLike(bad, true),
        throwsA(isA<MarketplaceBookingException>()),
      );
      expect(api.writes, isEmpty);
    },
  );
}
