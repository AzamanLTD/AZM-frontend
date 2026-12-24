// A shop posting what it sells: from its own shelf, with a product's own
// picture or a photo, and never called posted before the server says so.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/pending_story.dart';
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/screens/story_editor_screen.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/store_shelf.dart';

import 'package:azaman/screens/story_camera_screen.dart';
import 'package:azaman/widgets/captured_media.dart';
import 'package:azaman/widgets/stories/product/story_product_frame.dart';

import '../support/chat_server_fake.dart';

const _photo = 'assets/visual/vehicles/van_hiace_albedo.png';

final _shop = BusinessProfile.fromJson({
  'id': 'uuid-1',
  'bizId': 'BIZ-1',
  'businessName': 'Corner shop',
  'category': 'RETAIL',
});

BusinessProduct _product(String id, {bool soldOut = false, int pictures = 1}) =>
    BusinessProduct.fromJson({
      'id': id,
      'businessProfileId': 'uuid-1',
      'name': 'Item $id',
      'priceGhs': '45.50',
      'soldOut': soldOut,
      'imageUrls': [
        for (var i = 0; i < pictures; i++) 'https://cdn.example/$id-$i.jpg',
      ],
    });

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

class _Api extends ApiClient {
  final posts = <Map<String, dynamic>>[];
  final uploads = <Map<String, String>>[];
  FutureOr<http.Response> Function() answer = () => _json({
    'success': true,
    'story': {'id': 9},
  }, 201);
  bool takesItems = true;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/stories/selling' && takesItems) {
      return _json({'success': true, 'maxItems': 5});
    }
    throw ApiException(message: 'x', statusCode: 404);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    posts.add(body);
    return answer();
  }

  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request,
  ) async {
    uploads.add({...request.fields});
    return answer();
  }
}

class _Shelf extends Fake implements BusinessService {
  List<BusinessProduct> products = [
    for (final id in ['mug', 'cap', 'bag', 'pen', 'hat', 'tie']) _product(id),
  ];
  Object? fails;

  @override
  Future<ProductPage> getBusinessProducts(
    String bizId, {
    int limit = 20,
    String? cursor,
  }) async {
    if (fails != null) throw fails!;
    // Two pages, as a long shelf comes.
    final first = cursor == null;
    return (
      products: first ? products.take(3).toList() : products.skip(3).toList(),
      hasMore: first && products.length > 3,
      nextCursor: first && products.length > 3 ? 'next' : null,
    );
  }

  @override
  Future<BusinessProfile?> getMyBusiness() async => _shop;
}

void main() {
  late _Api api;
  late _Shelf shelf;
  XFile? picked;

  setUp(() {
    useSecureStorage({});
    api = _Api();
    shelf = _Shelf();
    picked = null;
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> show(
    WidgetTester tester,
    Widget screen, {
    BusinessProfile? mine,
    Size size = const Size(400, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          businessServiceProvider.overrideWithValue(shelf),
          storePhotoPickerProvider.overrideWithValue(() async => picked),
          myBusinessProvider.overrideWith((ref) {
            final notifier = MyBusinessNotifier(shelf);
            if (mine != null) notifier.setProfile(mine);
            return notifier;
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push<void>(MaterialPageRoute(builder: (_) => screen)),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.text('OPEN', skipOffstage: false)),
    );
  }

  Widget compose([List<BusinessProduct> products = const []]) =>
      StoreStoryScreen(
        business: _shop,
        items: [for (final p in products) storySaleProduct(p)],
      );

  testWidgets('a product goes up with its own picture, and "posted" waits for '
      'the server', (tester) async {
    final answer = Completer<http.Response>();
    api.answer = () => answer.future;
    await show(tester, compose([_product('mug', pictures: 2)]));
    await tester.tap(key('store-story-picture-1'));
    await tester.enterText(key('store-story-words'), ' New in ');
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(api.posts.single, {
      'linkedBizId': 'uuid-1',
      'offers': [
        {'kind': 'PRODUCT', 'id': 'mug'},
      ],
      'picture': 'https://cdn.example/mug-1.jpg',
      'caption': 'New in',
    });
    expect(find.text('Story posted'), findsNothing);
    expect(find.text('Posting…'), findsOneWidget);

    answer.complete(
      _json({
        'success': true,
        'story': {'id': 9},
      }, 201),
    );
    await settle(tester);
    expect(find.text('Story posted'), findsOneWidget);
    expect(find.byType(StoreStoryScreen), findsNothing);
  });

  testWidgets('a refusal is said in the server\'s words and keeps the work', (
    tester,
  ) async {
    api.answer = () => throw ApiException(
      message: 'Something you chose is no longer offered. Choose again.',
      statusCode: 409,
      code: 'OFFER_NOT_AVAILABLE',
    );
    await show(tester, compose([_product('mug')]));
    await tester.enterText(key('store-story-words'), 'New in');
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(
      find.textContaining('Something you chose is no longer offered.'),
      findsOneWidget,
    );
    expect(find.text('New in'), findsOneWidget);
    // Still in the list, and still in the frame people will see.
    expect(find.widgetWithText(ListTile, 'Item mug'), findsOneWidget);
    expect(find.byType(StoryProductFrame), findsOneWidget);
    expect(find.text('Post story'), findsOneWidget);
  });

  testWidgets('with no answer it is not called posted, and trying again asks '
      'first', (tester) async {
    api.answer = () => throw TimeoutException('lost');
    await show(tester, compose([_product('mug')]));
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(find.textContaining('could not confirm'), findsOneWidget);
    expect(find.text('Story posted'), findsNothing);
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(api.posts, hasLength(1), reason: 'the member decides first');
  });

  testWidgets('up to five are chosen from the whole shelf', (tester) async {
    await show(tester, compose());
    expect(
      tester.widget<FilledButton>(key('store-story-post')).onPressed,
      isNull,
      reason: 'nothing to sell yet',
    );
    await tester.tap(key('store-story-choose'));
    await settle(tester);
    for (final id in ['mug', 'cap', 'bag', 'pen', 'hat']) {
      await tester.ensureVisible(key('sale-item-$id'));
      await tester.tap(key('sale-item-$id'));
      await tester.pump();
    }
    await tester.ensureVisible(key('sale-item-tie'));
    expect(
      tester.widget<CheckboxListTile>(key('sale-item-tie')).onChanged,
      isNull,
      reason: 'a sixth cannot be added',
    );
    await tester.tap(find.text('Use 5 of 5'));
    await settle(tester);
    await tester.ensureVisible(key('store-story-post'));
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(
      [for (final o in api.posts.single['offers'] as List) (o as Map)['id']],
      ['mug', 'cap', 'bag', 'pen', 'hat'],
    );
  });

  testWidgets('a shelf that failed to load is not shown as empty', (
    tester,
  ) async {
    shelf.fails = TimeoutException('lost');
    await show(tester, compose());
    await tester.tap(key('store-story-choose'));
    await settle(tester);
    expect(find.text('We could not load your shelf.'), findsOneWidget);
    expect(find.textContaining('nothing on your public shelf'), findsNothing);
    shelf.fails = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Item mug'), findsOneWidget);
  });

  testWidgets('it opens on the shop\'s own shelf, and the frame is made from '
      'the product chosen', (tester) async {
    shelf.products = [_product('mug'), _product('cap')];
    await show(tester, StoreStoryScreen(business: _shop, pickFirst: true));
    expect(find.text('Which product?'), findsOneWidget);
    // Adding a product is there, after the shelf.
    expect(
      tester.getTopLeft(key('sale-new-product')).dy,
      greaterThan(tester.getBottomLeft(key('sale-item-mug')).dy),
    );
    await tester.tap(key('sale-item-mug'));
    await tester.pump();
    await tester.tap(find.text('Use 1 of 5'));
    await settle(tester);
    final frame = find.byType(StoryProductFrame);
    for (final words in ['Item mug', 'GH₵ 45.50', 'Corner shop']) {
      expect(
        find.descendant(of: frame, matching: find.text(words)),
        findsOneWidget,
      );
    }
    await tester.ensureVisible(key('store-story-post'));
    await tester.tap(key('store-story-post'));
    await settle(tester);
    expect(api.uploads, isEmpty, reason: 'nothing had to be photographed');
    expect(api.posts.single['offers'], [
      {'kind': 'PRODUCT', 'id': 'mug'},
    ]);
  });

  testWidgets('a small phone shows the shelf, and nothing chosen cannot be '
      'used', (tester) async {
    await show(
      tester,
      StoreStoryScreen(business: _shop, pickFirst: true),
      size: const Size(360, 640),
    );
    for (final id in ['mug', 'cap', 'bag']) {
      expect(key('sale-item-$id').hitTestable(), findsOneWidget);
    }
    final done = key('sale-done');
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.tap(key('sale-item-mug'));
    await tester.pump();
    expect(tester.widget<FilledButton>(done).onPressed, isNotNull);
  });

  testWidgets('the picture chosen leads in the frame', (tester) async {
    await show(tester, compose([_product('mug', pictures: 2)]));
    await tester.tap(key('store-story-picture-1'));
    await settle(tester);
    expect(
      tester
          .widget<StoryProductFrame>(find.byType(StoryProductFrame))
          .firstPicture,
      'https://cdn.example/mug-1.jpg',
    );
  });

  testWidgets('the shelf that failed does not offer to add a product as if it '
      'were empty', (tester) async {
    shelf.fails = TimeoutException('lost');
    await show(tester, StoreStoryScreen(business: _shop, pickFirst: true));
    expect(find.text('We could not load your shelf.'), findsOneWidget);
    expect(key('sale-new-product'), findsNothing);
  });

  testWidgets('a photo of the shop\'s own leads in the same frame', (
    tester,
  ) async {
    picked = XFile(_photo);
    await show(tester, compose([_product('mug', pictures: 0)]));
    expect(find.byType(StoryProductFrame), findsNothing);
    await tester.tap(key('store-story-photo'));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(StoryProductFrame),
        matching: find.byType(CapturedMedia),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<FilledButton>(key('store-story-post')).onPressed,
      isNotNull,
    );
  });

  testWidgets('a product with no picture needs a photo', (tester) async {
    await show(tester, compose([_product('mug', pictures: 0)]));
    expect(find.text('Add a photo to post this'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(key('store-story-post')).onPressed,
      isNull,
    );
  });

  group('who is offered it', () {
    Future<Finder> editor(WidgetTester tester, BusinessProfile? mine) async {
      await show(
        tester,
        StoryEditorScreen(mediaFile: XFile(_photo), onPublish: () {}),
        mine: mine,
      );
      return key('story-sell');
    }

    testWidgets('a member with a shop, in the story editor', (tester) async {
      final sell = await editor(tester, _shop);
      expect(sell, findsOneWidget);
      await tester.tap(sell);
      await settle(tester);
      await tester.tap(key('sale-item-mug'));
      await tester.pump();
      await tester.tap(find.text('Use 1 of 5'));
      await settle(tester);
      expect(find.text('Selling 1 as Corner shop'), findsOneWidget);
    });

    testWidgets('first of all, where a story is started', (tester) async {
      await show(
        tester,
        StoryCameraScreen(onCaptured: (_, _, _) async => false),
        mine: _shop,
      );
      expect(
        tester.getTopLeft(find.text('Post a product')).dy,
        lessThan(tester.getTopLeft(find.text('Take a photo')).dy),
      );
      await tester.tap(find.text('Post a product'));
      await settle(tester);
      expect(find.text('Which product?'), findsOneWidget);
    });

    testWidgets('not there without a shop', (tester) async {
      await show(
        tester,
        StoryCameraScreen(onCaptured: (_, _, _) async => false),
      );
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('Post a product'), findsNothing);
    });

    testWidgets('nobody without one', (tester) async {
      expect(await editor(tester, null), findsNothing);
    });

    testWidgets('nobody on a server that would drop the items', (tester) async {
      api.takesItems = false;
      expect(await editor(tester, _shop), findsNothing);
    });
  });

  group('with a photo', () {
    const sale = StorySale(
      businessId: 'uuid-1',
      offers: [
        {'kind': 'PRODUCT', 'id': 'mug'},
      ],
    );

    test('the shop and the items go with the file', () async {
      final upload = StoryUpload(
        bytes: File(_photo).readAsBytesSync(),
        name: 'story.png',
        type: MediaType('image', 'png'),
      );
      await publishStory(api, upload.selling(sale), caption: 'New in');
      expect(api.uploads.single, {
        'caption': 'New in',
        'linkedBizId': 'uuid-1',
        'offers': '[{"kind":"PRODUCT","id":"mug"}]',
      });
      await publishStory(api, upload);
      expect(
        api.uploads.last,
        isEmpty,
        reason: 'a personal story is as before',
      );
    });

    test('an unposted one still knows them after a restart', () {
      final story = PendingStory(
        id: 'pending-1',
        name: 'story.png',
        mimeType: 'image/png',
        video: false,
        createdAt: DateTime.utc(2026, 12, 24),
        sale: sale,
      );
      final json = jsonDecode(jsonEncode(story.toJson()));
      final back = PendingStory.fromJson(json, path: 'x')!;
      expect(back.sale?.toJson(), sale.toJson());
      expect(
        back.copyWith(stage: PendingStoryStage.sending).sale?.businessId,
        'uuid-1',
      );
    });
  });

  test('what a shelf row says about an item', () {
    expect(storySaleProduct(_product('mug', soldOut: true)).detail, 'Sold out');
    expect(
      storySaleProduct(
        BusinessProduct.fromJson({'id': 'a', 'name': 'A'}),
      ).detail,
      'No cedi price yet',
    );
    expect(
      StorySale.of('b', const [
        StorySaleItem(kind: StoryShopItemKind.room, id: 'r', name: 'R'),
        StorySaleItem(kind: StoryShopItemKind.trip, id: 't', name: 'T'),
      ]).offers,
      [
        {'kind': 'ROOM', 'id': 'r'},
        {'kind': 'TRIP', 'id': 't'},
      ],
    );
  });
}
