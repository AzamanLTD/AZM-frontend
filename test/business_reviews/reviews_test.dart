// The reviews of a business: what waits for an answer first, the answer sent
// once with the exact words, a refusal said, a report, the rights, and what a
// customer sees of all that.

import 'package:azaman/business_reviews/reviews_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_reviews_section.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _review(String id, [Json more = const {}]) => {
  'id': id,
  'rating': 2,
  'comment': 'The rice was cold.',
  'photoUrls': <String>[],
  'createdAt': '2026-12-20T10:00:00Z',
  'customerName': 'Esi',
  'location': 'Osu',
  'ownerResponse': null,
  'ownerResponseAt': null,
  ...more,
};

class _Server extends BusinessServer {
  _Server({super.rights, super.owner});

  @override
  String get kind => 'FOOD_BEVERAGE';

  List<Json> reviews = [
    _review('b', {
      'rating': 5,
      'comment': 'Lovely place.',
      'customerName': 'Kojo',
      'photoUrls': ['https://x.test/1.jpg', 'https://x.test/2.jpg'],
      'ownerResponse': 'Thank you!',
    }),
    _review('a'),
  ];
  List<Json> older = [];
  bool down = false;
  final reads = <String>[];

  @override
  Answer read(String path, Map<String, String> query) {
    if (down) return (503, {'success': false, 'message': 'We are resting.'});
    if (path == '/business/reviews/stats') {
      return (
        200,
        {
          'total': reviews.length,
          'average': reviews.isEmpty ? 0 : 3.5,
          'distribution': {'5': 1, '4': 0, '3': 0, '2': 1, '1': 0},
        },
      );
    }
    reads.add('$path ${query['rating'] ?? 'all'} ${query['cursor'] ?? ''}');
    if (path == '/business/AZB-1/reviews') {
      final next = query['cursor'] == null && older.isNotEmpty;
      return (
        200,
        {
          'reviews': query['cursor'] == null ? reviews : older,
          'hasMore': next,
          'nextCursor': next ? 'c1' : null,
        },
      );
    }
    final stars = int.tryParse(query['rating'] ?? '');
    return (
      200,
      {
        'success': true,
        'reviews': [
          for (final r in reviews)
            if (stars == null || r['rating'] == stars) r,
        ],
        'hasMore': false,
        'nextCursor': null,
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) => path.endsWith('/flag')
      ? (200, {'ok': true, 'message': 'Review flagged for admin review'})
      : (
          200,
          {
            'data': {'id': 'a', 'businessResponse': body['response']},
          },
        );
}

Future<void> _show(
  WidgetTester tester,
  _Server server, {
  String? review,
  double text = 1,
  Size size = const Size(390, 1400),
}) => showPage(
  tester,
  server,
  ReviewsScreen(businessId: 'b1', reviewId: review),
  text: text,
  size: size,
);

double _top(WidgetTester tester, String key) =>
    tester.getTopLeft(byKey(key)).dy;

void main() {
  testWidgets('those nobody answered stand first', (tester) async {
    await _show(tester, _Server());
    expect(find.text('3.5'), findsOneWidget);
    expect(find.text('from 2 reviews'), findsOneWidget);
    expect(_top(tester, 'review-a'), lessThan(_top(tester, 'review-b')));
    expect(find.textContaining('You answered: Thank you!'), findsOneWidget);
    expect(find.text('Osu · 20 December 2026'), findsWidgets);
    expect(byKey('review-picture-b-1'), findsOneWidget);
  });

  testWidgets('the review a notice is about stands first', (tester) async {
    await _show(tester, _Server(), review: 'b');
    expect(_top(tester, 'review-b'), lessThan(_top(tester, 'review-a')));
  });

  testWidgets('an answer is sent once, and then stands under it', (
    tester,
  ) async {
    final server = _Server();
    await _show(tester, server);
    await tapKey(tester, 'review-do-a');
    expect(find.textContaining('The rice was cold.'), findsWidgets);
    await typeIn(tester, 'review-words', ' We are sorry, Esi. ');
    await settle(tester);
    await tester.ensureVisible(byKey('review-send'));
    await tester.pump();
    await tester.tap(byKey('review-send'));
    await tester.tap(byKey('review-send'));
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.path, '/marketing/reviews/a/respond');
    expect(server.last.body, {'response': 'We are sorry, Esi.'});
    expect(
      find.textContaining('You answered: We are sorry, Esi.'),
      findsOneWidget,
    );
  });

  testWidgets('a refusal stays on the page with the words', (tester) async {
    final server = _Server();
    await _show(tester, server);
    await tapKey(tester, 'review-do-a');
    await tapKey(tester, 'review-say-We are sorry. We will do better.');
    server.refuse = (404, 'NOT_FOUND', 'This review is gone.');
    await tapKey(tester, 'review-send');
    expect(find.text('This review is gone.'), findsOneWidget);
    expect(byKey('review-words'), findsOneWidget);
  });

  testWidgets('a review is reported with a reason', (tester) async {
    final server = _Server();
    await _show(tester, server);
    await tapKey(tester, 'review-report-a');
    await tapKey(tester, 'review-why-It is not about us');
    await tapKey(tester, 'review-report-send');
    expect(server.last.path, '/marketing/reviews/a/flag');
    expect(server.last.body, {'reason': 'It is not about us'});
    expect(find.text('Azaman has your report.'), findsOneWidget);
  });

  testWidgets('a number of stars shows only those', (tester) async {
    final server = _Server();
    await _show(tester, server);
    expect(byKey('reviews-chip-4'), findsNothing);
    await tapKey(tester, 'reviews-chip-5');
    expect(server.reads.last, '/marketing/reviews 5 ');
    expect(byKey('review-a'), findsNothing);
    expect(byKey('review-b'), findsOneWidget);
  });

  testWidgets('reading alone gives no buttons; no right gives no list', (
    tester,
  ) async {
    await _show(tester, _Server(owner: false, rights: ['reviews.view']));
    expect(byKey('review-a'), findsOneWidget);
    expect(byKey('review-do-a'), findsNothing);
    expect(byKey('review-report-a'), findsNothing);
  });

  testWidgets('somebody without the right is told', (tester) async {
    await _show(tester, _Server(owner: false, rights: ['pos.use']));
    expect(byKey('review-a'), findsNothing);
    expect(find.textContaining('Ask the owner'), findsOneWidget);
  });

  testWidgets('a failed read says so and can be tried again', (tester) async {
    final server = _Server()..down = true;
    await _show(tester, server);
    expect(find.text('Try again'), findsOneWidget);
    server.down = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(byKey('review-a'), findsOneWidget);
  });

  testWidgets('nothing yet says what comes', (tester) async {
    await _show(tester, _Server()..reviews = []);
    expect(find.textContaining('No reviews yet'), findsOneWidget);
  });

  testWidgets('a small phone with large text holds it all', (tester) async {
    await _show(tester, _Server(), text: 1.6, size: const Size(320, 1000));
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'review-do-a');
    expect(tester.takeException(), isNull);
  });

  group('the customer', () {
    Future<void> section(
      WidgetTester tester,
      _Server server, {
      double text = 1,
      Size size = const Size(390, 1400),
    }) => showPage(
      tester,
      server,
      Scaffold(
        body: ListView(
          children: [
            BusinessReviewsSection(
              business: BusinessProfile.fromJson(const {
                'id': 'b1',
                'bizId': 'AZB-1',
                'businessName': 'Ama Foods',
                'averageRating': '4.5',
                'reviewCount': 3,
              }),
              colors: ThemeProvider.getColors(AzamanTheme.light),
            ),
          ],
        ),
      ),
      text: text,
      size: size,
      more: [
        businessServiceProvider.overrideWithValue(
          BusinessService(apiClient: server.client),
        ),
      ],
    );

    Json public(String id, [Json more = const {}]) => {
      'id': id,
      'rating': 5,
      'comment': 'Lovely place.',
      'createdAt': '2026-12-20T10:00:00Z',
      'reviewerId': 7,
      'reviewer': {'id': 7, 'username': 'kojo'},
      ...more,
    };

    testWidgets('reads the pictures and what the business answered', (
      tester,
    ) async {
      final server = _Server()
        ..reviews = [
          public('a', {
            'photoUrls': ['https://x.test/1.jpg'],
            'businessResponse': 'Thank you!',
          }),
        ]
        ..older = [public('old')];
      await section(tester, server);
      expect(find.text('Ama Foods answered'), findsOneWidget);
      expect(find.text('Thank you!'), findsOneWidget);
      expect(byKey('review-picture-a-0'), findsOneWidget);
      expect(byKey('review-old'), findsNothing);
      await tapKey(tester, 'reviews-older');
      expect(byKey('review-old'), findsOneWidget);
      expect(byKey('reviews-older'), findsNothing);
    });

    testWidgets('is told when they did not come', (tester) async {
      final server = _Server()
        ..reviews = [public('a')]
        ..down = true;
      await section(tester, server);
      expect(find.text('No reviews yet'), findsNothing);
      server.down = false;
      await tapKey(tester, 'reviews-again');
      expect(byKey('review-a'), findsOneWidget);
    });

    testWidgets('a small phone with large text holds it', (tester) async {
      await section(
        tester,
        _Server()
          ..reviews = [
            public('a', {'businessResponse': 'Thank you. See you again.'}),
          ],
        text: 1.6,
        size: const Size(320, 900),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
