// A product on a story: it stands there like any photo, and a tap on it opens
// the price, Buy, Message the shop, Save and Open shop, honest about what
// cannot be had now. The real viewer, gestures, feed models and services run;
// only the server, the pictures and the video player are stand-ins, and the
// clock is pinned.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
// ignore: depend_on_referenced_packages, only to stand in for the player
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show
        DataSource,
        VideoEvent,
        VideoEventType,
        VideoPlayerPlatform,
        VideoViewOptions;

import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/saved_products_row.dart';
import 'package:azaman/widgets/stories/product/story_product_now.dart';
import 'package:azaman/widgets/stories/product/story_product_photo.dart';
import 'package:azaman/widgets/stories/product/story_product_sheet.dart';
import 'package:azaman/widgets/stories/product/story_product_tones.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../../support/chat_server_fake.dart';

const _shop = {
  'id': 'uuid-1',
  'bizId': 'BIZ-1',
  'name': 'Adwoa Leather',
  'logoUrl': null,
  'accentColor': '#14513F',
  'vertical': 'RETAIL',
};

Map<String, dynamic> _item(
  String id, {
  String state = 'READY',
  int pictures = 3,
  int? left,
  String? was,
  String? until,
  bool? saved = false,
  String price = '180.00',
  String? about,
}) => {
  'kind': 'PRODUCT',
  'id': id,
  'name': 'Item $id',
  'priceGhs': price,
  'imageUrl': 'https://cdn.example/$id-0.jpg',
  'pictures': [
    for (var i = 0; i < pictures; i++) 'https://cdn.example/$id-$i.jpg',
  ],
  'state': state,
  'stockLeft': left,
  'wasGhs': was,
  'heldUntil': until,
  'saved': saved,
  'about': about,
};

StoryItem _story(
  String id,
  List<Map<String, dynamic>> offers, {
  String? at,
  String? words,
}) => StoryItem.fromJson({
  'id': id,
  'mediaUrl':
      at ?? 'https://cdn.example/${offers.firstOrNull?['id'] ?? 'photo'}-0.jpg',
  if (offers.isNotEmpty) 'linkedBizId': 'uuid-1',
  'caption': words,
  'createdAt': '2026-12-24T09:00:00Z',
  'offers': offers,
  'shop': offers.isEmpty ? null : _shop,
});

StoryGroup _group(int author, List<StoryItem> stories) => StoryGroup(
  authorId: author,
  authorUsername: 'user$author',
  hasUnseen: true,
  isBoosted: false,
  stories: stories,
);

class _Api extends ApiClient {
  List<Map<String, dynamic>> items = [_item('mug')];
  bool isOwner = false;
  int asked = 0;
  final changes = <String>[];
  Object? saveFails;
  Object? shopFails;
  Object savedList = {'success': true, 'products': <Object>[]};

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
    if (endpoint == '/bookmarks/products') {
      final answer = savedList;
      if (answer is ApiException) throw answer;
      return _json(answer);
    }
    if (!endpoint.endsWith('/action')) {
      throw ApiException(message: 'x', statusCode: 404);
    }
    asked++;
    if (shopFails != null) throw shopFails!;
    return _json({
      'action': {
        'business': _shop,
        'state': 'READY',
        'items': items,
        'isOwner': isOwner,
        'following': false,
        'message': isOwner ? null : 'PRODUCT',
        'reopensAt': '08:00',
      },
    });
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (saveFails != null) throw saveFails!;
    changes.add('save ${body['productId']}');
    return _json({'success': true, 'saved': true});
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    changes.add('remove ${endpoint.split('/').last}');
    return _json({'success': true, 'saved': false});
  }
}

class _Products extends Fake implements BusinessService {
  bool sizes = false;

  @override
  Future<BusinessProduct?> getProductById(String id) async =>
      BusinessProduct.fromJson({
        'id': id,
        'businessProfileId': 'uuid-1',
        'name': 'Item $id',
        'priceGhs': '180.00',
        if (sizes)
          'variants': [
            {
              'name': 'Size',
              'options': [
                {'name': '41', 'priceDelta': 0},
                {'name': '42', 'priceDelta': 0},
              ],
            },
          ],
      });
}

class _Feed extends StoryFeedNotifier {
  _Feed(List<StoryGroup> groups) {
    state = AsyncValue.data(groups);
  }
  @override
  Future<void> load() async {}
  @override
  Future<void> markViewed(String storyId) async {}
}

/// A picture of a given shape that needs no server.
class _Drawn extends ImageProvider<_Drawn> {
  const _Drawn(this.url, this.size);

  final String url;
  final Size size;

  @override
  Future<_Drawn> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Drawn key, ImageDecoderCallback decode) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = Colors.brown);
    final image = recorder.endRecording().toImageSync(
      size.width.toInt(),
      size.height.toInt(),
    );
    return OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: image)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _Drawn && other.url == url && other.size == size;

  @override
  int get hashCode => Object.hash(url, size);
}

/// A phone's video player: one upright clip of eight seconds.
class _Videos extends VideoPlayerPlatform {
  bool playing = false;
  Duration at = const Duration(seconds: 3);

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 8),
      size: const Size(720, 1280),
    ),
  );
  @override
  Future<void> dispose(int playerId) async => playing = false;
  @override
  Future<void> play(int playerId) async => playing = true;
  @override
  Future<void> pause(int playerId) async => playing = false;
  @override
  Future<void> seekTo(int playerId, Duration position) async => at = position;
  @override
  Future<Duration> getPosition(int playerId) async => at;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.brown);
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  late _Api api;
  late _Products products;
  late DateTime now;

  /// The shape of a picture that is not upright, by its name ('mug-0').
  final shapes = <String, Size>{};

  /// The addresses pictures were asked for at.
  final asked = <String>{};

  setUp(() {
    shapes.clear();
    asked.clear();
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
    api = _Api();
    products = _Products();
    now = DateTime.utc(2026, 12, 24, 18);
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  final card = key('story-product');
  final buy = key('story-product-buy');

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    List<StoryGroup>? groups,
    Size size = const Size(390, 844),
    double textScale = 1,
    bool dark = false,
    bool less = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'azaman_theme': dark ? AzamanTheme.dark.index : AzamanTheme.light.index,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          businessServiceProvider.overrideWithValue(products),
          storyFeedProvider.overrideWith((ref) => _Feed(const [])),
          storyClockProvider.overrideWithValue(() => now),
          fetchLessProvider.overrideWithValue(less),
          storyPictureProvider.overrideWithValue((url, _, {less = false}) {
            asked.add(url);
            final name = url.split('/').last.split('.').first;
            return _Drawn(url, shapes[name] ?? const Size(400, 800));
          }),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => StoryViewerScreen.open(
                  context,
                  groups:
                      groups ??
                      [
                        _group(2, [
                          _story('1', api.items),
                          _story('2', const []),
                        ]),
                      ],
                ),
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
      tester.element(find.byType(StoryViewerScreen)),
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(card);
    await settle(tester);
    expect(find.byType(StoryProductSheet), findsOneWidget);
  }

  group('on the story', () {
    testWidgets('a product stands there like a photo: no price, no button and '
        'nothing around it', (tester) async {
      api.items = [_item('mug', was: '220.00', about: 'Thrown by hand')];
      await open(tester);
      expect(key('story-product-fills'), findsOneWidget);
      expect(tester.getSize(key('story-product-fills')), const Size(390, 844));
      expect(find.text('Item mug'), findsOneWidget);
      expect(find.text('Thrown by hand'), findsOneWidget);
      expect(find.text('Adwoa Leather'), findsOneWidget);
      expect(find.textContaining('GH₵'), findsNothing);
      expect(find.textContaining('Buy'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.text('1 of 2'), findsNothing);
      expect(key('story-shop-main'), findsNothing);
      await tester.tapAt(const Offset(385, 420)); // beside the product
      await settle(tester);
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.byType(StoryProductPhoto), findsNothing);
    });

    testWidgets('the shop\'s own words stand in place of the name', (
      tester,
    ) async {
      await open(
        tester,
        groups: [
          _group(2, [_story('1', api.items, words: 'Back in the shop today')]),
        ],
      );
      expect(find.text('Back in the shop today'), findsOneWidget);
      expect(key('story-product-words'), findsNothing);
      expect(find.text('Item mug'), findsNothing);
    });

    testWidgets('how many are left is said only when the server says so', (
      tester,
    ) async {
      api.items = [_item('mug', left: 3)];
      await open(tester);
      expect(find.text('Adwoa Leather · 3 left'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      api.items = [_item('mug')];
      await open(tester);
      expect(find.textContaining('left'), findsNothing);
    });

    testWidgets('a wide picture is whole, over a ground made from itself', (
      tester,
    ) async {
      shapes['mug-0'] = const Size(420, 280);
      await open(tester);
      expect(key('story-product-fills'), findsNothing);
      final whole = tester.getRect(key('story-product-whole'));
      expect((whole.width, whole.height, whole.center.dy), (390, 260, 422));
      expect(
        find.descendant(
          of: find.byType(StoryProductPhoto),
          matching: find.byType(Image),
        ),
        findsNWidgets(2),
      );
    });

    testWidgets('without a picture there is a quiet mark, and it still opens', (
      tester,
    ) async {
      await open(
        tester,
        groups: [
          _group(2, [_story('1', api.items, at: '')]),
        ],
      );
      expect(key('story-product-no-picture'), findsOneWidget);
      await openSheet(tester);
    });

    testWidgets('the middle of the picture opens the product; beside it, above '
        'it and below it go on or back as everywhere', (tester) async {
      shapes['mug-0'] = const Size(420, 280); // stands from 292 to 552
      Future<void> tapAt(double x, double y) async {
        await tester.tapAt(Offset(x, y));
        await settle(tester);
      }

      await open(
        tester,
        groups: [
          _group(2, [
            _story('0', const []),
            _story('1', api.items),
            _story('2', const []),
          ]),
        ],
      );
      bool at(int story) => find.text('$story of 3').evaluate().isNotEmpty;
      bool product() => card.evaluate().isNotEmpty;
      for (final (x, y, ahead) in [
        (385.0, 420.0, true), // right of it
        (195.0, 200.0, true), // the ground above
        (195.0, 640.0, true), // the ground below
        (20.0, 420.0, false), // left of it
        (20.0, 200.0, false),
      ]) {
        while (!product()) {
          await tapAt(at(1) ? 385 : 20, 200);
        }
        await tapAt(x, y);
        expect(at(ahead ? 3 : 1), isTrue, reason: '$x, $y');
        expect(find.byType(StoryProductSheet), findsNothing);
      }
      while (!product()) {
        await tapAt(385, 200);
      }
      for (final x in [110.0, 280.0]) {
        await tapAt(x, 420);
        expect(find.byType(StoryProductSheet), findsOneWidget);
        await tapAt(195, 40); // off the sheet
        expect(find.byType(StoryProductSheet), findsNothing);
        expect(product(), isTrue);
      }
    });

    testWidgets('the words of a product open it too', (tester) async {
      await open(tester);
      await tester.tap(key('story-product-words'));
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsOneWidget);
    });

    testWidgets('holding the product stops the story and opens nothing', (
      tester,
    ) async {
      await open(tester);
      final finger = await tester.startGesture(tester.getCenter(card));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(card, findsOneWidget, reason: 'it did not go on');
      await finger.up();
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsNothing);
      expect(card, findsOneWidget);
    });

    testWidgets('pulling the product down still closes the story', (
      tester,
    ) async {
      await open(tester);
      await tester.drag(card, const Offset(0, 420));
      await settle(tester);
      expect(find.byType(StoryViewerScreen), findsNothing);
    });

    testWidgets('swiping on the product still goes to the next person', (
      tester,
    ) async {
      api.items = [_item('mug'), _item('cap')];
      await open(
        tester,
        groups: [
          _group(2, [_story('1', api.items)]),
          _group(3, [_story('9', const [])]),
        ],
      );
      await tester.fling(card, const Offset(-250, 0), 1200);
      await settle(tester);
      expect(find.text('user3'), findsOneWidget);
      expect(find.byType(StoryProductSheet), findsNothing);
    });

    group('that sells several', () {
      List<StoryGroup> several({String? at}) => [
        _group(2, [_story('1', api.items, at: at), _story('2', const [])]),
      ];
      List<double> pieces(WidgetTester tester) => [
        for (final piece in tester.widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        ))
          piece.value == 1 ? 1 : 0,
      ];

      testWidgets('shows them one after another, with a piece of the line for '
          'each, and back again', (tester) async {
        api.items = [_item('mug'), _item('cap'), _item('jug')];
        await open(tester, groups: several());
        expect(find.text('Item mug'), findsOneWidget);
        expect(pieces(tester), [0, 0, 0, 0]);
        await tester.tapAt(const Offset(385, 420));
        await settle(tester);
        expect(find.text('Item cap'), findsOneWidget);
        expect(pieces(tester), [1, 0, 0, 0]);
        // Left alone it goes on to the third, and then to the next story.
        await tester.pump(const Duration(milliseconds: 4500));
        await settle(tester);
        expect(find.text('Item jug'), findsOneWidget);
        await tester.tapAt(const Offset(385, 420));
        await settle(tester);
        expect(find.text('2 of 2'), findsOneWidget);
        // Back to the last thing it sells, not to the first.
        await tester.tapAt(const Offset(20, 420));
        await settle(tester);
        expect(find.text('Item jug'), findsOneWidget);
        await tester.tapAt(const Offset(20, 420));
        await settle(tester);
        expect(find.text('Item cap'), findsOneWidget);
      });

      testWidgets('the picture the shop chose leads', (tester) async {
        api.items = [_item('mug'), _item('cap', price: '95.00')];
        await open(
          tester,
          groups: several(at: 'https://cdn.example/cap-2.jpg'),
        );
        expect(find.text('Item cap'), findsOneWidget);
        expect(asked, contains('https://cdn.example/cap-2.jpg'));
        await tester.tapAt(const Offset(385, 420));
        await settle(tester);
        expect(find.text('Item mug'), findsOneWidget);
      });

      testWidgets('the next picture is fetched before it is shown', (
        tester,
      ) async {
        api.items = [_item('mug'), _item('cap')];
        await open(tester, groups: several());
        expect(find.text('Item mug'), findsOneWidget);
        expect(asked, contains('https://cdn.example/cap-0.jpg'));
      });

      testWidgets('can be gone through without a tap beside the picture', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        api.items = [_item('mug'), _item('cap')];
        await open(tester, groups: several());
        final node = tester.getSemantics(
          find.bySemanticsLabel('Item mug, product 1 of 2, from Adwoa Leather'),
        );
        tester.binding.performSemanticsAction(
          SemanticsActionEvent(
            type: SemanticsAction.customAction,
            nodeId: node.id,
            viewId: tester.view.viewId,
            arguments: CustomSemanticsAction.getIdentifier(
              const CustomSemanticsAction(label: 'Next product'),
            ),
          ),
        );
        await settle(tester);
        expect(find.text('Item cap'), findsOneWidget);
        handle.dispose();
      });
    });

    testWidgets('what the server says now replaces what the feed said', (
      tester,
    ) async {
      final feed = [
        _group(2, [_story('1', api.items)]),
      ];
      api.items = [_item('mug', state: 'SOLD_OUT', price: '150.00')];
      await open(tester, groups: feed);
      expect(find.text('Adwoa Leather · Sold out'), findsOneWidget);
      await openSheet(tester);
      expect(find.text('GH₵ 150.00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      api.items = [];
      await open(tester, groups: feed);
      expect(find.text('Adwoa Leather · No longer on offer'), findsOneWidget);
    });

    testWidgets('it reads as one button to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      api.items = [_item('mug', left: 2, was: '220.00')];
      await open(tester);
      final product = find.bySemanticsLabel(
        'Item mug, 2 left, from Adwoa Leather',
      );
      expect(product, findsOneWidget);
      expect(
        tester.getSemantics(product),
        isSemantics(
          isButton: true,
          hasTapAction: true,
          hint: 'Opens the price and choices',
        ),
      );
      tester.semantics.tap(find.semantics.byLabel(RegExp('^Item mug, 2')));
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsOneWidget);
      handle.dispose();
    });
  });

  group('the dot that shows it can be tapped', () {
    final dot = key('story-tap-dot');

    testWidgets('comes once each time the stories are opened, without motion '
        'when motion is reduced', (tester) async {
      api.items = [_item('mug'), _item('cap')];
      await open(tester);
      expect(dot, findsOneWidget);
      expect(
        tester.widget<StoryTapDot>(find.byType(StoryTapDot)).tier,
        AzTier.still,
      );
      // Not on the next product, nor on the first one again.
      await tester.tapAt(const Offset(385, 420));
      await settle(tester);
      expect(find.text('Item cap'), findsOneWidget);
      expect(dot, findsNothing);
      await tester.tapAt(const Offset(20, 420));
      await settle(tester);
      expect(find.text('Item mug'), findsOneWidget);
      expect(dot, findsNothing);
      // The next time, it is there again.
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expect(dot, findsOneWidget);
    });

    testWidgets('is not on a photo', (tester) async {
      await open(
        tester,
        groups: [
          _group(2, [_story('1', const [])]),
        ],
      );
      expect(dot, findsNothing);
    });

    testWidgets('moves once in Full and Lite, and not at all in Still', (
      tester,
    ) async {
      for (final tier in AzTier.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: StoryTapDot(key: ValueKey(tier), tier: tier),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.hasRunningAnimations, tier != AzTier.still);
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse);
      }
    });
  });

  group('a video that sells', () {
    late _Videos videos;
    late VideoPlayerPlatform before;
    setUp(() {
      before = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = videos = _Videos();
    });
    tearDown(() => VideoPlayerPlatform.instance = before);

    List<StoryGroup> clip() => [
      _group(2, [
        _story('1', api.items, at: 'https://cdn.example/clip.mp4'),
        _story('2', const []),
      ]),
    ];

    testWidgets('keeps the screen, and a tap on it opens the product', (
      tester,
    ) async {
      await open(tester, groups: clip());
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(find.text('Item mug'), findsOneWidget);
      expect(find.textContaining('GH₵'), findsNothing);
      expect(key('story-shop-main'), findsNothing);
      await openSheet(tester);
      expect(videos.playing, isFalse, reason: 'it waits with the story');
      await tester.tapAt(const Offset(195, 40));
      await settle(tester);
      expect(videos.playing, isTrue);
      await tester.tapAt(const Offset(385, 420));
      await settle(tester);
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testWidgets('leads, stops for the picture after it, and starts again when '
        'somebody goes back', (tester) async {
      api.items = [_item('mug'), _item('cap')];
      await open(tester, groups: clip());
      expect(videos.playing, isTrue);
      await tester.tapAt(const Offset(385, 420));
      await settle(tester);
      expect(find.text('Item cap'), findsOneWidget);
      expect(find.byType(VideoPlayer), findsNothing);
      expect(videos.playing, isFalse);
      await tester.tapAt(const Offset(20, 420));
      await settle(tester);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(videos.playing, isTrue);
      expect(videos.at, Duration.zero);
    });

    testWidgets('that waits on mobile data plays when tapped, and the story '
        'does not go on instead', (tester) async {
      await open(tester, groups: clip(), less: true);
      expect(find.byType(VideoPlayer), findsNothing);
      await tester.tap(find.text('Tap to play'));
      await settle(tester);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(find.text('2 of 2'), findsNothing);
    });
  });

  group('the choices', () {
    testWidgets('a tap opens them over the paused story, which goes on after', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      for (final name in ['buy', 'message', 'save', 'shop']) {
        expect(key('story-product-$name').hitTestable(), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 20));
      expect(card, findsOneWidget);
      expect(find.text('2 of 2'), findsNothing);
      await tester.tapAt(const Offset(195, 40));
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testWidgets('size and number are chosen there, then the checkout', (
      tester,
    ) async {
      products.sizes = true;
      final container = await open(tester);
      await openSheet(tester);
      expect(tester.widget<FilledButton>(buy).onPressed, isNull);
      expect(find.text('Choose your size'), findsOneWidget);
      await tester.tap(key('option-Size-42'));
      await tester.pump();
      await tester.tap(key('story-product-more'));
      await tester.pump();
      expect(find.textContaining('360.00'), findsOneWidget);
      await tester.tap(buy);
      await settle(tester);
      expect(find.byType(CartScreen), findsOneWidget);
      final line = container.read(cartProvider).items.single;
      expect(
        (line.productId, line.quantity, line.variants['Size']),
        ('mug', 2, '42'),
      );
    });

    testWidgets('no more can be chosen than are left', (tester) async {
      api.items = [_item('mug', left: 2)];
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-more'));
      await tester.pump();
      expect(
        tester.widget<IconButton>(key('story-product-more')).onPressed,
        isNull,
      );
    });

    testWidgets(
      'sold between opening and buying: said, and nothing is bought',
      (tester) async {
        final container = await open(tester);
        await openSheet(tester);
        api.items = [_item('mug', state: 'SOLD_OUT')];
        await tester.tap(buy);
        await settle(tester);
        expect(find.text('Item mug has just sold out.'), findsOneWidget);
        expect(key('story-product-state-soldOut'), findsOneWidget);
        expect(buy, findsNothing);
        expect(container.read(cartProvider).items, isEmpty);
      },
    );

    for (final (state, words) in [
      ('SOLD_OUT', 'Sold out'),
      ('CLOSED', 'Closed now, opens at 08:00'),
      ('PAUSED', 'Not taking orders right now'),
    ]) {
      testWidgets('$state says so, and offers the rest', (tester) async {
        api.items = [_item('mug', state: state)];
        await open(tester);
        await openSheet(tester);
        expect(
          find.descendant(
            of: find.byType(StoryProductSheet),
            matching: find.text(words),
          ),
          findsOneWidget,
        );
        expect(buy, findsNothing);
        expect(key('story-product-save'), findsOneWidget);
        expect(key('story-product-shop'), findsOneWidget);
      });
    }

    testWidgets('held by somebody else: the time that is left, then it is '
        'asked again', (tester) async {
      api.items = [
        _item(
          'mug',
          state: 'HELD',
          until: now
              .add(const Duration(minutes: 3, seconds: 12))
              .toIso8601String(),
        ),
      ];
      await open(tester);
      await openSheet(tester);
      expect(find.textContaining('Their time ends in 3:12'), findsOneWidget);
      expect(buy, findsNothing);
      now = now.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Their time ends in 3:02'), findsOneWidget);

      api.items = [_item('mug')];
      now = now.add(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(buy, findsOneWidget);
      expect(find.textContaining('Their time'), findsNothing);
    });

    testWidgets('Message opens the conversation about this product', (
      tester,
    ) async {
      api.items = [_item('mug'), _item('cap')];
      await open(tester);
      await tester.tapAt(const Offset(385, 420));
      await settle(tester);
      expect(find.text('Item cap'), findsOneWidget);
      await openSheet(tester);
      await tester.tap(key('story-product-message'));
      await settle(tester);
      final chat = tester.widget<ProductQuestionScreen>(
        find.byType(ProductQuestionScreen),
      );
      expect((chat.product?.id, chat.business?.id), ('cap', 'uuid-1'));
    });

    testWidgets('Save is said only once the server has it', (tester) async {
      api.saveFails = TimeoutException('lost');
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('It was not saved. Try again.'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      api.saveFails = null;
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('Saved'), findsOneWidget);
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('Save'), findsOneWidget);
      expect(api.changes, ['save mug', 'remove mug']);
    });

    testWidgets('a server that cannot say leaves Save out', (tester) async {
      api.items = [_item('mug', saved: null)];
      await open(tester);
      await openSheet(tester);
      expect(key('story-product-save'), findsNothing);
      expect(key('story-product-shop'), findsOneWidget);
    });

    testWidgets('Open shop opens the shop', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-shop'));
      await settle(tester);
      expect(
        tester
            .widget<BusinessProfileScreen>(find.byType(BusinessProfileScreen))
            .bizId,
        'BIZ-1',
      );
    });

    testWidgets('the shop\'s own owner is offered only the shop', (
      tester,
    ) async {
      api.isOwner = true;
      await open(tester);
      await openSheet(tester);
      expect(buy, findsNothing);
      expect(key('story-product-message'), findsNothing);
      expect(key('story-product-save'), findsNothing);
      expect(key('story-product-shop'), findsOneWidget);
    });

    testWidgets('a check that failed is not called sold out', (tester) async {
      api.shopFails = TimeoutException('lost');
      await open(tester);
      await openSheet(tester);
      expect(find.text('We could not check this item.'), findsOneWidget);
      expect(find.text('Sold out'), findsNothing);
      expect(buy, findsNothing);
      api.shopFails = null;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(buy, findsOneWidget);
    });
  });

  group('it can be read', () {
    for (final dark in [false, true]) {
      testWidgets('small phone, 1.5x text, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        api.items = [_item('mug', left: 1, was: '220.00'), _item('cap')];
        await open(
          tester,
          size: const Size(360, 640),
          textScale: 1.5,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        await openSheet(tester);
        expect(tester.takeException(), isNull);
        expect(buy.hitTestable(), findsOneWidget);
        // The three others are whole rows, one under another.
        await tester.ensureVisible(key('story-product-shop'));
        await tester.pump();
        expect(
          tester.getTopLeft(key('story-product-shop')).dy,
          greaterThan(tester.getBottomLeft(key('story-product-save')).dy),
        );
      });

      test('any shop colour, ${dark ? 'dark' : 'light'}', () {
        for (final hex in [
          '#14513F', '#FFFFFF', '#000000', '#FFE600', '#7B5CD6', '#808080', //
        ]) {
          final t = StoryProductTones.of(
            accent: storyShopColor(hex),
            dark: dark,
          );
          expect(_contrast(t.shop, t.shopInk), greaterThan(4.5), reason: hex);
          expect(
            _contrast(t.shop, dark ? Colors.black : Colors.white),
            greaterThan(1.25),
            reason: hex,
          );
        }
      });
    }

    testWidgets('a small phone shows the sizes and Buy together', (
      tester,
    ) async {
      products.sizes = true;
      await open(tester, size: const Size(360, 640));
      await openSheet(tester);
      expect(key('option-Size-41').hitTestable(), findsOneWidget);
      expect(buy.hitTestable(), findsOneWidget);
    });
  });

  testWidgets('the story row marks who has something for sale', (tester) async {
    Future<void> row(List<StoryGroup> groups) => tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => _Feed(groups)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StoryRailStrip(onOpenGroup: (_, _) {}, onCreate: () {}),
          ),
        ),
      ),
    );
    await row([
      _group(2, [_story('1', api.items)]),
      _group(3, [_story('2', const [])]),
    ]);
    await settle(tester);
    expect(key('story-selling-mark'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^user2, something for sale, story')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^user3 story')), findsOneWidget);
  });

  group('saved products', () {
    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: const MaterialApp(home: Scaffold(body: SavedProductsRow())),
        ),
      );
      await settle(tester);
    }

    testWidgets('are found again, each as it is now', (tester) async {
      api.savedList = {
        'success': true,
        'products': [
          {'item': _item('mug'), 'shop': _shop},
          {
            'item': {
              'kind': 'PRODUCT',
              'id': 'cap',
              'name': 'Cap',
              'state': 'GONE',
            },
            'shop': null,
          },
        ],
      };
      await show(tester);
      expect(find.text('GH₵ 180.00'), findsOneWidget);
      expect(find.text('No longer on offer'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Cap from saved'));
      await settle(tester);
      expect(api.changes, ['remove cap']);
    });

    testWidgets('a failure is said; an older server shows nothing', (
      tester,
    ) async {
      api.savedList = ApiException(message: 'x', statusCode: 500);
      await show(tester);
      expect(find.text('Your saved products did not load.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      api.savedList = ApiException(message: 'x', statusCode: 404);
      await show(tester);
      expect(find.byType(Text), findsNothing);
    });
  });

  test('a story that sells nothing, or could not say, is a photo', () {
    expect(_story('1', const []).isProduct, isFalse);
    expect(
      StoryItem.fromJson({'id': 1, 'mediaUrl': 'x', 'offers': null}).isProduct,
      isFalse,
    );
    expect(
      StoryItem.fromJson({
        'id': 1,
        'mediaUrl': 'x.mp4',
        'mediaType': 'VIDEO',
        'offers': [_item('mug')],
      }).isProduct,
      isTrue,
      reason: 'a video sells as a picture does',
    );
  });

  test('a picture fills the screen unless too much of it would be lost', () {
    const box = Size(390, 844);
    for (final (aspect, fills) in [
      (9 / 16, true),
      (0.4, true),
      (3 / 4, false),
      (1.0, false),
      (1.5, false),
      (0.2, false),
      (null, true), // not known yet
    ]) {
      final at = storyPictureRect(box, aspect);
      expect(at.size == box, fills, reason: '$aspect');
      if (aspect != null && !fills) {
        expect(at.width / at.height, moreOrLessEquals(aspect, epsilon: 0.001));
        expect(at.center, box.center(Offset.zero));
      }
    }
  });

  test('where a tap means the product is never too small, and keeps off the '
      'header and the words', () {
    const box = Size(360, 640);
    for (final aspect in [0.5625, 1.5, 4.0, null]) {
      final area = StoryProductTap.area(box, aspect, top: 76, bottom: 64);
      expect((area.left, area.right), (90, 270));
      expect(area.height, greaterThanOrEqualTo(120));
      expect(area.top, greaterThanOrEqualTo(76));
      expect(area.bottom, lessThanOrEqualTo(576));
    }
  });
}
