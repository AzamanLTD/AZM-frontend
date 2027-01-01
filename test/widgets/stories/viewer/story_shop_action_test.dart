// What a shop's story leads to: one main button per vertical, the exact item,
// and the reason in place of a promise that cannot be kept.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/marketplace/share/shared_departure.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/widgets/stories/viewer/story_business_tray.dart';
import 'package:azaman/widgets/stories/viewer/story_shop_action.dart';

Map<String, dynamic> _answer(
  String? vertical, {
  String state = 'READY',
  Map<String, dynamic>? item,
  String? message,
  String? reopensAt,
  bool isOwner = false,
  bool following = false,
}) => {
  'success': true,
  'action': {
    'business': {
      'id': 'uuid-1',
      'bizId': 'BIZ-1',
      'name': 'Auntie Muni',
      'logoUrl': null,
      'vertical': vertical,
    },
    'state': state,
    'reopensAt': reopensAt,
    'item': item,
    'isOwner': isOwner,
    'following': following,
    'message': message,
  },
};

Map<String, dynamic> _item(String kind, {String? price = '45.50'}) => {
  'kind': kind,
  'id': 'item-1',
  'name': switch (kind) {
    'ROOM' => 'DELUXE',
    'TRIP' => 'Accra to Kumasi',
    _ => 'Jollof',
  },
  'imageUrl': null,
  'priceGhs': price,
};

class _Api extends ApiClient {
  _Api(this.answer);

  Object answer;
  int asked = 0;
  final changes = <String>[];
  Object? followFails;
  final follow = Completer<void>();

  static http.Response _json(Object body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json'},
  );

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (!endpoint.endsWith('/action')) {
      throw ApiException(message: 'x', statusCode: 404);
    }
    asked++;
    final body = answer;
    if (body is Exception) throw body;
    return _json(body);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    changes.add('$endpoint ${body['businessProfileId']}');
    await follow.future;
    if (followFails != null) throw followFails!;
    return _json({'success': true});
  }
}

StoryShop _shop(Map<String, dynamic> answer) =>
    StoryShop.fromJson(answer['action'])!;

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_Api> show(
    WidgetTester tester,
    Object answer, {
    double textScale = 1,
    StoryShopBrand? eventVenue,
  }) async {
    final api = _Api(answer);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Align(
                alignment: Alignment.bottomCenter,
                child: StoryShopAction(
                  storyId: '10',
                  eventVenue: eventVenue,
                  bizId: 'uuid-1',
                  onPause: () {},
                  onResume: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return api;
  }

  final main = find.byKey(const ValueKey('story-shop-main'));

  testWidgets(
    'a matching event keeps server actions but does not imply ticket sales',
    (tester) async {
      const venue = StoryShopBrand(
        id: 'uuid-1',
        bizId: 'BIZ-1',
        name: 'Coast Lodge',
      );
      await show(
        tester,
        _answer('HOSPITALITY', message: 'THREAD'),
        eventVenue: venue,
      );
      expect(find.text('View venue'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Message'), findsOneWidget);
      expect(find.text('Book a room'), findsNothing);
    },
  );

  testWidgets('only a matching scheduled event has the RSVP entry', (
    tester,
  ) async {
    for (final id in ['10', '11']) {
      await show(
        tester,
        _answer('HOSPITALITY', message: 'THREAD'),
        eventVenue: ScheduledEventVenue(
          id: 'uuid-1',
          bizId: 'BIZ-1',
          name: 'Coast Lodge',
          storyId: id,
          title: 'Jazz',
          startsAt: DateTime.now().add(const Duration(days: 1)),
          endsAt: DateTime.now().add(const Duration(days: 2)),
        ),
      );
      expect(find.text('RSVP'), id == '10' ? findsOneWidget : findsNothing);
    }
  });

  testWidgets(
    'a conflicting response cannot expose actions from a different venue',
    (tester) async {
      const venue = StoryShopBrand(
        id: 'uuid-1',
        bizId: 'BIZ-2',
        name: 'Coast Lodge',
      );
      await show(
        tester,
        _answer('HOSPITALITY', message: 'THREAD'),
        eventVenue: venue,
      );
      expect(find.text('View venue'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
      expect(find.text('Message'), findsNothing);
      expect(find.text('Auntie Muni'), findsNothing);
    },
  );

  group('one main button per vertical', () {
    for (final (name, vertical, item, label, detail) in [
      ('Eat', 'FOOD_BEVERAGE', 'PRODUCT', 'Order', 'GH₵ 45.50'),
      ('Shop', 'RETAIL', 'PRODUCT', 'Buy', 'GH₵ 45.50'),
      ('Stay', 'HOSPITALITY', 'ROOM', 'Book a room', 'GH₵ 45.50 a night'),
      ('Ride', 'LOGISTICS', 'TRIP', 'Find a seat', 'from GH₵ 45.50'),
    ]) {
      testWidgets('$name: "$label", with the price in cedis', (tester) async {
        await show(tester, _answer(vertical, item: _item(item)));
        expect(
          find.descendant(of: main, matching: find.text(label)),
          findsOneWidget,
        );
        expect(find.text(detail), findsOneWidget);
        expect(tester.getSize(main).height, greaterThanOrEqualTo(44));
      });
    }

    testWidgets('Fuel: "Get fuel" opens the station', (tester) async {
      await show(tester, _answer('FUEL'));
      expect(find.text('Get fuel'), findsOneWidget);
      expect(find.text('Auntie Muni'), findsOneWidget);
    });

    test('it opens the exact product, room or trip', () {
      Widget page(String vertical, Map<String, dynamic>? item, [String? s]) =>
          storyShopPage(
            _shop(_answer(vertical, item: item, state: s ?? 'READY')),
          );
      final dish = page('FOOD_BEVERAGE', _item('PRODUCT'));
      expect((dish as BusinessProfileScreen).initialProductId, 'item-1');
      expect(dish.bizId, 'BIZ-1');
      final room = page('HOSPITALITY', _item('ROOM'));
      expect((room as BusinessProfileScreen).initialRoomId, 'item-1');
      final trip = page('LOGISTICS', _item('TRIP'));
      expect((trip as SharedDeparture).tripId, 'item-1');
      for (final plain in [
        page('FUEL', null),
        page('LOGISTICS', _item('TRIP'), 'SOLD_OUT'),
      ]) {
        final business = plain as BusinessProfileScreen;
        expect(business.bizId, 'BIZ-1');
        expect(
          (business.initialProductId, business.initialRoomId),
          (null, null),
        );
      }
    });
  });

  group('what cannot be finished is said, not offered', () {
    for (final (vertical, state, item, words) in [
      ('FOOD_BEVERAGE', 'CLOSED', null, 'Closed now'),
      ('RETAIL', 'SOLD_OUT', 'PRODUCT', 'Sold out'),
      ('RETAIL', 'ITEM_GONE', null, 'No longer on offer'),
      ('RETAIL', 'PAUSED', null, 'Not taking orders right now'),
      ('HOSPITALITY', 'NOTHING', null, 'No rooms on offer right now'),
      ('LOGISTICS', 'SOLD_OUT', 'TRIP', 'This trip is full'),
      ('LOGISTICS', 'ITEM_GONE', null, 'This trip is no longer on sale'),
      ('FUEL', 'NOTHING', null, 'No station details yet'),
    ]) {
      testWidgets('$vertical $state', (tester) async {
        await show(
          tester,
          _answer(
            vertical,
            state: state,
            item: item == null ? null : _item(item),
          ),
        );
        expect(find.text(words), findsOneWidget);
        expect(
          find.descendant(of: main, matching: find.text('View page')),
          findsOneWidget,
        );
      });
    }

    test('the opening time is said when it is known', () {
      final shop = _shop(
        _answer('RETAIL', state: 'CLOSED', reopensAt: '12:00'),
      );
      expect(shop.notice, 'Closed now, opens at 12:00');
    });

    test('a state this version does not know promises nothing', () {
      final shop = _shop(_answer('RETAIL', state: 'SOMETHING_NEW'));
      expect((shop.actionLabel, shop.notice), ('View page', null));
    });
  });

  testWidgets('an unknown price reads "—"', (tester) async {
    await show(tester, _answer('RETAIL', item: _item('PRODUCT', price: null)));
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('a failure is said and can be tried again', (tester) async {
    final api = await show(tester, TimeoutException('lost'));
    expect(find.text('We could not load this shop.'), findsOneWidget);
    expect(main, findsNothing);
    api.answer = _answer('RETAIL');
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Shop'), findsOneWidget);
  });

  testWidgets('an older server shows the earlier tray', (tester) async {
    await show(tester, ApiException(message: 'x', statusCode: 404));
    expect(find.byType(StoryBusinessTray), findsOneWidget);
    expect(main, findsNothing);
  });

  group('the second line', () {
    testWidgets('follows only once the server has', (tester) async {
      final api = await show(tester, _answer('RETAIL'));
      await tester.tap(find.text('Follow'));
      await settle(tester);
      expect(api.changes, ['/follows uuid-1']);
      expect(find.text('Following'), findsNothing);
      api.follow.complete();
      await settle(tester);
      expect(find.text('Following'), findsOneWidget);
    });

    testWidgets('a follow that failed says so', (tester) async {
      final api = await show(tester, _answer('RETAIL'));
      api
        ..followFails = TimeoutException('lost')
        ..follow.complete();
      await tester.tap(find.text('Follow'));
      await settle(tester);
      expect(find.text('Follow'), findsOneWidget);
      expect(
        find.text('We could not follow this business. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('has Message only where the server takes one', (tester) async {
      await show(tester, _answer('FOOD_BEVERAGE'));
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      await show(
        tester,
        _answer('RETAIL', item: _item('PRODUCT'), message: 'PRODUCT'),
      );
      expect(find.text('Message'), findsOneWidget);
    });

    test('Message opens the question about what the story shows', () {
      ProductQuestionScreen? open(String? message, [String? item]) =>
          storyShopConversation(
                _shop(
                  _answer(
                    'RETAIL',
                    message: message,
                    item: item == null ? null : _item(item),
                  ),
                ),
              )
              as ProductQuestionScreen?;
      expect(open('PRODUCT', 'PRODUCT')?.product?.id, 'item-1');
      expect(open('PRODUCT', 'PRODUCT')?.business?.id, 'uuid-1');
      expect(open('TRIP', 'TRIP')?.tripId, 'item-1');
      expect(open('THREAD')?.businessId, 'uuid-1');
      expect(open('PRODUCT'), isNull);
      expect(open(null, 'PRODUCT'), isNull);
    });

    testWidgets('is not offered to the shop\'s own owner', (tester) async {
      await show(tester, _answer('RETAIL', isOwner: true));
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
    });
  });

  testWidgets('it fits a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(
      tester,
      _answer(
        'RETAIL',
        item: _item('PRODUCT'),
        message: 'PRODUCT',
        state: 'PAUSED',
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(main, findsOneWidget);
  });

  test('a server answer without a business is no answer', () async {
    final actions = StoryActions(_Api({'success': true, 'action': {}}));
    expect(await actions.shop('10'), isNull);
  });
}
