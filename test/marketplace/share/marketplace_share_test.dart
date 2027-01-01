// Sharing a Marketplace store, product or deal to an Azaman chat: only public
// facts go in, nothing sends without a chosen chat and a Send tap, and "Sent"
// waits for the server's message ID.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/widgets/chat_product_preview.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/chat_media_service.dart' show LinkPreview;
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';

const _productLink = '$_link?product=p1';
const _link = 'https://azaman.tech/business/BIZ-SHOP01';

BusinessProfile _store([Map<String, dynamic> extra = const {}]) =>
    BusinessProfile.fromJson({
      'id': 'biz-1',
      'bizId': 'BIZ-SHOP01',
      'businessName': 'Mr. Price',
      'category': 'RETAIL',
      'contactEmail': 'private@example.com',
      'phoneNumber': '0240000000',
      ...extra,
    });

BusinessProduct _product([Map<String, dynamic> extra = const {}]) =>
    BusinessProduct.fromJson({
      'id': 'p1',
      'businessProfileId': 'biz-1',
      'name': 'Cotton Crew Tee',
      'slug': 'p1',
      'priceUsdc': 2.0,
      'priceGhs': '25.50',
      'isActive': true,
      ...extra,
    });

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

class _Member extends AuthProvider {
  @override
  User? user;

  @override
  bool get isAuthenticated => user != null;

  @override
  bool sessionUnconfirmed = false;

  void signIn(String id) {
    user = User.fromJson({'id': id, 'username': 'member', 'role': 'USER'});
    notifyListeners();
  }
}

http.Response _receipt(
  ShareRecipient chat, {
  Map<String, Object?> patch = const {},
}) => _json({
  'success': true,
  'message': {
    'id': 'stored',
    'senderId': 42,
    if (chat.isGroup) 'groupId': chat.id else 'friendshipId': chat.id,
    if (chat.isGroup) 'type': 'LINK' else 'messageType': 'LINK',
    'content': _productLink,
    ...patch,
  },
}, 201);

/// Friends arrive in the server's nested shape, over two pages.
class _SharedStore extends BusinessService {
  @override
  Future<BusinessProduct?> getProductById(String id) async => _product();
  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async => _store();
}

class _Client extends ApiClient {
  final List<String> gets = [];
  final List<(String, Map<String, dynamic>)> posts = [];
  bool friendsFail = false;
  String? quietFlag;
  bool archived = false;
  Future<http.Response> Function() onSend = () async => _json({
    'success': true,
    'message': {'id': 'm1'},
  }, 201);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    gets.add(endpoint);
    if (endpoint == '/direct-messages/my-thread?businessId=biz-1') {
      return _json({'success': true, 'messages': []});
    }
    if (endpoint == '/friends?limit=100') {
      if (friendsFail) throw ApiException(message: 'down', statusCode: 500);
      return _json({
        'friends': [
          {
            'id': 'f1',
            'friendshipId': 'f1',
            'friend': {'id': 7, 'username': 'ama'},
            if (quietFlag != null) quietFlag!: true,
            if (archived) 'archived': true,
          },
        ],
        'hasMore': true,
        'nextCursor': 'f1',
      });
    }
    if (endpoint == '/friends?limit=100&cursor=f1') {
      return _json({
        'friends': [
          {
            'id': 'f2',
            'friendshipId': 'f2',
            'friend': {'id': 8, 'username': 'kofi'},
          },
        ],
        'hasMore': false,
        'nextCursor': null,
      });
    }
    if (endpoint == '/group-chats') {
      return _json({
        'groups': [
          {
            'id': 'g1',
            'name': 'Market Team',
            'status': 'ACTIVE',
            if (quietFlag != null) quietFlag!: true,
            if (archived) 'archived': true,
          },
          {'id': 'g2', 'name': 'Old Team', 'status': 'ARCHIVED'},
        ],
      });
    }
    throw ApiException(message: 'not found', statusCode: 404);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    posts.add((endpoint, body));
    return onSend();
  }
}

const _ama = ShareRecipient(id: 'f1', name: 'ama', isGroup: false);
const _team = ShareRecipient(id: 'g1', name: 'Market Team', isGroup: true);

void main() {
  test('chat buttons cannot change the store, product or external share', () {
    final item = MarketplaceShare.product(_store(), _product())!;
    final store = MarketplaceShare.store(_store())!;
    for (final original in [item, store]) {
      for (final enabled in [
        ListingShortcut.none,
        if (original.isProduct) ...[
          ListingShortcut.store,
          ListingShortcut.save,
        ] else
          ListingShortcut.chat,
      ]) {
        final share = original.forChat(shortcut: enabled);
        final card = ListingCard.parse(
          mediaUrl: share.link,
          content: share.link,
          previewUrl: share.preview.url,
        )!;
        expect(card.url, original.link);
        expect(card.shortcut, enabled);
        expect(card.bizId, 'BIZ-SHOP01');
        expect(card.product, original.isProduct);
      }
      expect(original.text, isNot(contains('azCard')));
    }
    for (final bad in [
      '$_link?azCard=store',
      '$_productLink&azCard=plain',
      '$_productLink&azCard=store&azCard=store',
      '$_link?azCard=plain#other',
      '$_link?room=3',
      '$_link?product=p1&next=other',
      'https://azaman.tech.example/business/BIZ-FAKE',
    ]) {
      expect(ListingCard.parse(content: bad), isNull, reason: bad);
    }
    expect(ListingCard.parse(content: _link, mediaUrl: _productLink), isNull);
    expect(ListingCard.parse(content: _link, previewUrl: _productLink), isNull);
    expect(ListingCard.parse(previewUrl: _link), isNull);
  });

  test('only a consistent plain store link grants chat card actions', () {
    final share = MarketplaceShare.store(_store())!;
    expect(
      MarketplaceShare.storeTarget(
        mediaUrl: share.link,
        content: share.link,
        previewUrl: share.preview.url,
      ),
      'BIZ-SHOP01',
    );
    expect(MarketplaceShare.storeTarget(content: share.link), 'BIZ-SHOP01');
    expect(MarketplaceShare.storeTarget(previewUrl: share.link), isNull);
    expect(
      MarketplaceShare.storeTarget(mediaUrl: share.link, content: _productLink),
      isNull,
    );
    expect(
      MarketplaceShare.storeTarget(
        mediaUrl: share.link,
        previewUrl: '$_link-2',
      ),
      isNull,
    );
    for (final link in [
      _productLink,
      '$_link#payment',
      '$_link?room=2',
      'https://azaman.tech.example/business/BIZ-WEST',
      'https://azaman.tech/business/BIZ-X%2Fmore',
      'https://example.com@azaman.tech/business/BIZ-X',
      'http://azaman.tech/business/BIZ-X',
    ]) {
      expect(
        MarketplaceShare.storeTarget(mediaUrl: link),
        isNull,
        reason: link,
      );
    }
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  for (final switched in [true, false]) {
    testWidgets(
      'saving from a product card waits for confirmation, switched $switched',
      (t) async {
        final client = _Client();
        final member = _Member()..signIn('42');
        final answer = Completer<http.Response>();
        client.onSend = () => answer.future;
        const url = '$_productLink&azCard=save';
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(client),
              businessServiceProvider.overrideWithValue(_SharedStore()),
              authProvider.overrideWith((_) => member),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: Center(
                  child: ChatMediaBubble(
                    isMe: false,
                    payload: ChatMediaPayload(
                      type: 'LINK',
                      url: url,
                      caption: url,
                      linkPreview: LinkPreview(
                        url: url,
                        title: 'Studio headphones',
                        description:
                            'GH₵ 25.50 when shared · Sold by Mr. Price',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('GH₵ 25.50'), findsOneWidget);
        expect(find.text('Mr. Price'), findsOneWidget);
        expect(find.text(url), findsNothing);
        expect(client.posts, isEmpty);
        await t.tap(find.text('Save'));
        await t.pump();
        expect(client.posts.single.$1, '/bookmarks/products');
        expect(client.posts.single.$2, {'productId': 'p1'});
        expect(find.text('Saving…'), findsOneWidget);
        expect(find.text('Saved to your products'), findsNothing);
        if (switched) member.signIn('53');
        answer.complete(_json({'success': true, 'saved': true}));
        await t.pumpAndSettle();
        expect(
          find.text('Saved to your products'),
          switched ? findsNothing : findsOneWidget,
        );
        expect(find.text('Remove'), switched ? findsNothing : findsOneWidget);
      },
    );
  }
  testWidgets(
    'store chat checks the live identity and never sends a first message',
    (t) async {
      final client = _Client();
      final member = _Member()..signIn('42');
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: Center(
                child: ChatMediaBubble(
                  isMe: false,
                  payload: ChatMediaPayload(
                    type: 'LINK',
                    url: _link,
                    caption: _link,
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/business/:code',
            builder: (_, state) =>
                Scaffold(body: Text('Viewing ${state.pathParameters['code']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => member),
            businessServiceProvider.overrideWithValue(_SharedStore()),
            apiClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      expect(client.gets, isEmpty);
      await t.tap(find.text('Chat'));
      await t.pumpAndSettle();
      expect(client.gets, ['/direct-messages/my-thread?businessId=biz-1']);
      expect(client.posts, isEmpty);
      expect(find.textContaining('ask about an item'), findsOneWidget);
      await t.tap(find.text('Browse'));
      await t.pumpAndSettle();
      expect(find.text('Viewing BIZ-SHOP01'), findsOneWidget);
      expect(client.posts, isEmpty);
    },
  );

  testWidgets(
    'a verified item opens its exact shop question and returns without sending',
    (t) async {
      final client = _Client();
      final member = _Member()..signIn('42');
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => member),
            businessServiceProvider.overrideWithValue(_SharedStore()),
            apiClientProvider.overrideWithValue(client),
            shopReplyEventsProvider.overrideWithValue(
              const Stream<void>.empty(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showChatProductPreview(
                    context,
                    const ChatProductRef(
                      bizId: 'BIZ-SHOP01',
                      productId: 'p1',
                      listing: '/business/BIZ-SHOP01?product=p1',
                    ),
                  ),
                  child: const Text('Preview'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Preview'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Ask the shop'));
      await t.tap(find.text('Ask the shop'));
      await t.pumpAndSettle();
      final page = t.widget<ProductQuestionScreen>(
        find.byType(ProductQuestionScreen),
      );
      expect(page.product?.id, 'p1');
      expect(page.business?.id, 'biz-1');
      expect(client.posts, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Open in store'), findsOneWidget);
      expect(client.posts, isEmpty);
    },
  );

  group('what is shared', () {
    test(
      'only a public store code and stable tile id identify a collection',
      () {
        MarketplaceShare? make({
          String bizId = 'BIZ-SHOP01',
          String id = 'tile_1',
          String title = 'Back to school',
        }) => MarketplaceShare.collection(
          bizId: bizId,
          businessName: 'Mr. Price',
          collectionId: id,
          title: title,
        );
        final share = make()!;
        expect(share.link, '$_link?collection=tile_1&v=1');
        expect(share.title, 'Back to school');
        expect(share.isProduct, isFalse);
        expect(share.canAddToStory, isFalse);
        expect(share.preview.url, share.link);
        expect(make(title: 'A new title')!.link, share.link);
        expect(make(title: '  '), isNull);
        expect(make(bizId: 'internal'), isNull);
        expect(make(id: 'tile&product=one'), isNull);
        expect(make(id: ''), isNull);
      },
    );
    test('a product carries its cedi price, store and public link', () {
      final share = MarketplaceShare.product(_store(), _product())!;
      expect(share.title, 'Cotton Crew Tee');
      expect(share.summary, 'GH₵ 25.50 when shared · Sold by Mr. Price');
      expect(share.link, _productLink);
      expect(
        share.text,
        'Cotton Crew Tee\n'
        'GH₵ 25.50 when shared · Sold by Mr. Price\n'
        '$_productLink',
      );
    });

    test('room cards contain only one public target', () {
      final room = MarketplaceShare.deal(
        bizId: 'BIZ-SHOP01',
        businessName: 'Hotel',
        title: 'Suite',
        roomId: 'r1',
      )!;
      expect(room.link, '$_link?room=r1');
      expect(
        MarketplaceShare.deal(
          bizId: 'BIZ-SHOP01',
          businessName: 'Hotel',
          title: 'Suite',
          roomId: 'r1',
          productId: 'p1',
        ),
        isNull,
      );
    });

    test('local illustrations do not travel in a message', () {
      final p = MarketplaceShare.product(
        _store(),
        _product({
          'imageUrls': ['art:goods:fashion:6'],
        }),
      )!;
      expect(p.localArtwork, 'art:goods:fashion:6');
      expect(jsonEncode(p.preview.toJson()), isNot(contains('art:')));
    });

    test('no USDC and no contact details', () {
      for (final share in [
        MarketplaceShare.store(_store())!,
        MarketplaceShare.product(_store(), _product())!,
      ]) {
        final sent = '${share.text}${jsonEncode(share.preview.toJson())}';
        expect(sent, isNot(contains('USDC')));
        expect(sent, isNot(contains('private@example.com')));
        expect(sent, isNot(contains('0240000000')));
      }
    });

    test('an unset price is left out, never zero', () {
      for (final price in [null, '0.00']) {
        final share = MarketplaceShare.product(
          _store(),
          _product({'priceGhs': price}),
        )!;
        expect(share.summary, 'Sold by Mr. Price');
      }
    });

    test('only secure public photos are used', () {
      final share = MarketplaceShare.product(
        _store(),
        _product({
          'imageUrls': ['/uploads/a.png', 'https://img.example.com/tee.jpg'],
        }),
      )!;
      expect(share.imageUrl, 'https://img.example.com/tee.jpg');
    });

    test('what a customer could not open cannot be shared', () {
      expect(MarketplaceShare.store(_store({'bizId': ''})), isNull);
      expect(MarketplaceShare.store(_store({'isSuspended': true})), isNull);
      expect(
        MarketplaceShare.product(_store(), _product({'isActive': false})),
        isNull,
      );
      expect(
        MarketplaceShare.product(
          _store(),
          _product({'businessProfileId': 'biz-2'}),
        ),
        isNull,
      );
    });

    test('a product with a public photo can be added to your own story', () {
      final withPhoto = MarketplaceShare.product(
        _store(),
        _product({
          'imageUrls': ['https://img.example.com/tee.jpg'],
        }),
      )!;
      expect(withPhoto.isProduct, isTrue);
      expect(withPhoto.productId, 'p1');
      expect(withPhoto.canAddToStory, isTrue);
      // A story is a visual post, so a product with no public photo cannot go.
      expect(
        MarketplaceShare.product(_store(), _product())!.canAddToStory,
        isFalse,
      );
      // A store is not a product share.
      final store = MarketplaceShare.store(_store())!;
      expect(store.isProduct, isFalse);
      expect(store.canAddToStory, isFalse);
    });

    test('a deal keeps its own terms', () {
      final share = MarketplaceShare.deal(
        bizId: 'BIZ-SHOP01',
        businessName: 'Mr. Price',
        title: 'Two for one',
        detail: 'Ends 24 Dec',
      )!;
      expect(share.summary, 'Ends 24 Dec · Sold by Mr. Price');
      expect(share.link, _link);
    });
  });

  group('sending', () {
    final share = MarketplaceShare.product(_store(), _product())!;

    test('every friend page loads; archived groups do not', () async {
      final client = _Client();
      final loaded = await MarketplaceShareService(client).recipients();
      expect(loaded.incomplete, isFalse);
      expect(loaded.chats.map((c) => c.name), ['ama', 'kofi', 'Market Team']);
    });

    test('one failed list still offers the other, marked incomplete', () async {
      final client = _Client()..friendsFail = true;
      final loaded = await MarketplaceShareService(client).recipients();
      expect(loaded.incomplete, isTrue);
      expect(loaded.chats.map((c) => c.name), ['Market Team']);
    });

    test(
      'receipts must confirm the exact button choice for friends and groups',
      () async {
        for (final who in [_team, _ama]) {
          for (final original in [share, MarketplaceShare.store(_store())!]) {
            final customized = original.forChat(
              shortcut: original.isProduct
                  ? ListingShortcut.store
                  : ListingShortcut.none,
            );
            final api = _Client();
            final service = MarketplaceShareService(api);
            final ids = <String>[];
            Future<ShareSendResult> send(String returned) {
              api.onSend = () async =>
                  _receipt(who, patch: {'content': returned});
              return service.send(
                customized,
                who,
                senderId: '42',
                onConfirmed: ids.add,
              );
            }

            expect(await send(original.link), ShareSendResult.unconfirmed);
            expect(ids, isEmpty);
            expect(await send(customized.link), ShareSendResult.sent);
            expect(ids, ['stored']);
          }
        }
      },
    );

    test('a friend and a group each get a link card', () async {
      final client = _Client();
      final service = MarketplaceShareService(client);
      expect(await service.send(share, _ama), ShareSendResult.sent);
      expect(await service.send(share, _team), ShareSendResult.sent);
      final preview = share.preview.toJson();
      expect(client.posts[0].$1, '/friends/chat/f1/messages');
      expect(client.posts[0].$2, {
        'messageType': 'LINK',
        'content': _productLink,
        'mediaUrl': _productLink,
        'mediaType': 'LINK',
        'linkPreview': preview,
      });
      expect(client.posts[1].$1, '/group-chats/g1/messages');
      expect(client.posts[1].$2, {
        'type': 'LINK',
        'content': _productLink,
        'media': {'url': _productLink, 'type': 'LINK', 'linkPreview': preview},
      });
    });

    test(
      'collection links retain their version in direct and group chats',
      () async {
        final client = _Client();
        final service = MarketplaceShareService(client);
        final card = MarketplaceShare.collection(
          bizId: 'BIZ-SHOP01',
          businessName: 'Mr. Price',
          collectionId: 'tile_7',
          title: 'Back to school',
        )!;
        for (final chat in [_ama, _team]) {
          expect(await service.send(card, chat), ShareSendResult.sent);
        }
        const url = '$_link?collection=tile_7&v=1';
        expect(client.posts[0].$2, {
          'messageType': 'LINK',
          'content': url,
          'mediaUrl': url,
          'mediaType': 'LINK',
          'linkPreview': card.preview.toJson(),
        });
        expect(client.posts[1].$2, {
          'type': 'LINK',
          'content': url,
          'media': {
            'url': url,
            'type': 'LINK',
            'linkPreview': card.preview.toJson(),
          },
        });
      },
    );

    test('a refusal, a lost answer and a missing ID are not "sent"', () async {
      Future<ShareSendResult> result(Future<http.Response> Function() answer) =>
          MarketplaceShareService(_Client()..onSend = answer).send(share, _ama);
      expect(
        await result(
          () async => throw ApiException(message: 'no', statusCode: 403),
        ),
        ShareSendResult.refused,
      );
      expect(
        await result(() async => throw TimeoutException('slow')),
        ShareSendResult.unconfirmed,
      );
      expect(
        await result(
          () async => throw ApiException(message: 'error', statusCode: 500),
        ),
        ShareSendResult.unconfirmed,
      );
      expect(
        await result(() async => _json({'success': true})),
        ShareSendResult.unconfirmed,
      );
    });

    test(
      'a different sender, chat, message type or link cannot confirm a share',
      () async {
        final client = _Client();
        final service = MarketplaceShareService(client);
        final receipts = <String>[];
        for (final chat in [_ama, _team]) {
          for (final patch in <Map<String, Object?>>[
            {'id': '  '},
            {'id': 7},
            {'senderId': 8},
            {if (chat.isGroup) 'groupId': 'g8' else 'friendshipId': 'f8'},
            {if (chat.isGroup) 'type': 'TEXT' else 'messageType': 'TEXT'},
            {'content': '$_link?product=another'},
          ]) {
            client.onSend = () async => _receipt(chat, patch: patch);
            expect(
              await service.send(
                share,
                chat,
                senderId: '42',
                onConfirmed: receipts.add,
              ),
              ShareSendResult.unconfirmed,
            );
          }
        }
        expect(receipts, isEmpty);
      },
    );
  });

  group('adding a product to your story', () {
    final share = MarketplaceShare.product(
      _store(),
      _product({
        'imageUrls': ['https://img.example.com/tee.jpg'],
      }),
    )!;

    http.Response storyOk() => _json({
      'success': true,
      'story': {'id': 42},
    }, 201);

    test('publishes the product id and an optional note to /stories', () async {
      final client = _Client()..onSend = () async => storyOk();
      final service = MarketplaceShareService(client);
      expect(
        await service.addProductToMyStory(share, note: '  love it  '),
        StoryShareResult.added,
      );
      expect(client.posts.single.$1, '/stories');
      expect(client.posts.single.$2, {'productId': 'p1', 'caption': 'love it'});
    });

    test('an empty note is left out of the request', () async {
      final client = _Client()..onSend = () async => storyOk();
      await MarketplaceShareService(
        client,
      ).addProductToMyStory(share, note: '   ');
      expect(client.posts.single.$2, {'productId': 'p1'});
    });

    test('a refusal, a lost answer and a missing id are not "added"', () async {
      Future<StoryShareResult> result(
        Future<http.Response> Function() answer,
      ) => MarketplaceShareService(
        _Client()..onSend = answer,
      ).addProductToMyStory(share);
      expect(
        await result(
          () async => throw ApiException(message: 'no', statusCode: 400),
        ),
        StoryShareResult.refused,
      );
      expect(
        await result(() async => throw TimeoutException('slow')),
        StoryShareResult.unconfirmed,
      );
      expect(
        await result(
          () async => throw ApiException(message: 'error', statusCode: 500),
        ),
        StoryShareResult.unconfirmed,
      );
      expect(
        await result(() async => _json({'success': true})),
        StoryShareResult.unconfirmed,
      );
    });

    test('a non-product share is refused without any call', () async {
      final client = _Client();
      expect(
        await MarketplaceShareService(
          client,
        ).addProductToMyStory(MarketplaceShare.store(_store())!),
        StoryShareResult.refused,
      );
      expect(client.posts, isEmpty);
    });
  });

  group('the sheet', () {
    late _Client client;
    late List<String> systemShares;

    Future<void> pump(
      WidgetTester t, {
      BusinessProduct? product,
      _Member? member,
    }) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      client = _Client();
      systemShares = [];
      await t.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(client),
            if (member != null) authProvider.overrideWith((_) => member),
            marketplaceSystemShareProvider.overrideWithValue(
              (text) async => systemShares.add(text),
            ),
          ],
          child: MaterialApp(
            home: ShopProductPage(
              business: _store(),
              product: product ?? _product(),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 50));
    }

    Future<void> open(WidgetTester t) async {
      await t.tap(find.byKey(const Key('shop-product-share')));
      await t.pumpAndSettle();
    }

    final send = find.byKey(const Key('market-share-send'));
    final ama = find.byKey(const ValueKey('market-share-to-friend-f1'));

    testWidgets('a sender adds a store button to a product for one chat', (
      t,
    ) async {
      await pump(t);
      await open(t);
      await t.ensureVisible(ama);
      await t.tap(ama);
      await t.pumpAndSettle();
      final button = find.byKey(const Key('market-share-shortcut'));
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(client.posts, isEmpty);
      await t.tap(send);
      await t.pumpAndSettle();
      final payload = client.posts.single.$2;
      expect(payload['content'], '$_productLink&azCard=store');
      expect(payload['mediaUrl'], payload['content']);
      expect(payload['linkPreview']['url'], payload['content']);
    });

    for (final archived in [false, true]) {
      for (final chat in [_ama, _team]) {
        testWidgets(
          'a confirmed share to ${chat.key} plays once, including a duplicate receipt (archived=$archived)',
          (t) async {
            final heard = <ChatCue>[];
            ChatSounds.resetForTesting();
            addTearDown(ChatSounds.resetForTesting);
            ChatSounds.debugPlayer = (cue) async => heard.add(cue);
            await pump(t, member: _Member()..signIn('42'));
            client.archived = archived;
            await open(t);
            final target = find.byKey(ValueKey('market-share-to-${chat.key}'));
            await t.ensureVisible(target);
            await t.tap(target);
            await t.pumpAndSettle();
            final answer = Completer<http.Response>();
            client.onSend = () => answer.future;
            final before = List.of(client.gets);
            await t.tap(send);
            await t.pump();
            expect(heard, isEmpty);
            answer.complete(_receipt(chat));
            await t.pumpAndSettle();
            expect(heard, [ChatCue.sent]);
            expect(client.posts, hasLength(1));
            expect(client.gets, before);
            expect(find.text('Sent to ${chat.name}'), findsOneWidget);
            ChatSounds.sent(
              threadKey: '${chat.isGroup ? 'group' : 'friend'}:${chat.id}',
              messageId: 'stored',
            );
            expect(heard, [ChatCue.sent]);
            expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.requested);
          },
        );
      }
    }
    for (final scenario in [
      'muted',
      'archived and muted',
      'blockedByMe',
      'group mute',
      'switched',
      'returned',
      'unverified',
      'closed',
      'disabled',
      'timeout',
    ]) {
      testWidgets('a $scenario share stays quiet', (t) async {
        final heard = <ChatCue>[];
        final previous = AzSensory.soundEnabled;
        ChatSounds.resetForTesting();
        addTearDown(() {
          ChatSounds.resetForTesting();
          AzSensory.soundEnabled = previous;
        });
        ChatSounds.debugPlayer = (cue) async => heard.add(cue);
        final member = _Member()..signIn('42');
        await pump(t, member: member);
        final chat = scenario == 'group mute' ? _team : _ama;
        if (chat.isGroup) client.quietFlag = 'muted';
        if (scenario == 'archived and muted') {
          client.archived = true;
          client.quietFlag = 'muted';
        }
        if (['muted', 'blockedByMe'].contains(scenario)) {
          client.quietFlag = scenario;
        }
        await open(t);
        final target = find.byKey(ValueKey('market-share-to-${chat.key}'));
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
        final answer = Completer<http.Response>();
        client.onSend = () => answer.future;
        await t.tap(send);
        await t.pump();
        if (scenario == 'switched' || scenario == 'returned') {
          member.signIn('43');
          await t.pump();
          if (scenario == 'returned') member.signIn('42');
        }
        if (scenario == 'disabled') AzSensory.soundEnabled = false;
        if (scenario == 'unverified') member.sessionUnconfirmed = true;
        if (scenario == 'closed') {
          Navigator.of(t.element(send)).pop();
          await t.pumpAndSettle();
        }
        if (scenario == 'timeout') {
          answer.completeError(TimeoutException('No receipt'));
        } else {
          answer.complete(_receipt(chat));
        }
        await t.pumpAndSettle();
        expect(client.posts, hasLength(1));
        expect(heard, isEmpty);
        if (scenario == 'switched' || scenario == 'returned') {
          expect(find.text('Sent to ama'), findsNothing);
        }
        if (scenario == 'timeout') {
          expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.unconfirmed);
        }
      });
    }

    testWidgets('sends only after a chat is chosen and Send is tapped', (
      t,
    ) async {
      await pump(t);
      await open(t);
      expect(find.text('Opens the current product listing.'), findsOneWidget);
      expect(t.widget<FilledButton>(send).onPressed, isNull);

      await t.tap(ama);
      await t.pumpAndSettle();
      expect(client.posts, isEmpty);
      expect(find.text('Send to ama'), findsOneWidget);

      final answer = Completer<http.Response>();
      client.onSend = () => answer.future;
      await t.tap(send);
      await t.pump();
      expect(t.widget<FilledButton>(send).onPressed, isNull);
      expect(find.text('Sent to ama'), findsNothing);

      answer.complete(
        _json({
          'message': {'id': 'm1'},
        }, 201),
      );
      await t.pumpAndSettle();
      expect(client.posts, hasLength(1));
      expect(find.text('Sent to ama'), findsOneWidget);
      expect(send, findsNothing);
      expect(find.byKey(const Key('shop-product-page')), findsOneWidget);
    });

    testWidgets('an unconfirmed send stays open and says so', (t) async {
      await pump(t);
      client.onSend = () async => throw TimeoutException('slow');
      await open(t);
      await t.tap(ama);
      await t.pumpAndSettle();
      await t.tap(send);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('market-share-problem')), findsOneWidget);
      expect(find.text('Sent to ama'), findsNothing);
      expect(client.posts, hasLength(1));
    });

    testWidgets('search narrows the chats', (t) async {
      await pump(t);
      await open(t);
      await t.enterText(find.byKey(const Key('market-share-search')), 'team');
      await t.pumpAndSettle();
      expect(find.text('Market Team'), findsOneWidget);
      expect(ama, findsNothing);
    });

    testWidgets('other apps get the same public text, not a chat', (t) async {
      await pump(t);
      await open(t);
      await t.tap(find.byKey(const Key('market-share-other-apps')));
      await t.pumpAndSettle();
      expect(systemShares, [
        MarketplaceShare.product(_store(), _product())!.text,
      ]);
      expect(client.posts, isEmpty);
    });

    testWidgets('a product off the shelf has no share button', (t) async {
      await pump(t, product: _product({'isActive': false}));
      expect(find.byKey(const Key('shop-product-share')), findsNothing);
    });

    testWidgets('a product with a photo can be added to the story, with '
        'preview and an explicit publish', (t) async {
      await pump(
        t,
        product: _product({
          'imageUrls': ['https://img.example.com/tee.jpg'],
        }),
      );
      client.onSend = () async => _json({
        'success': true,
        'story': {'id': 42},
      }, 201);
      await open(t);

      final storyBtn = find.byKey(const Key('market-share-to-story'));
      expect(storyBtn, findsOneWidget);
      await t.tap(storyBtn);
      await t.pumpAndSettle();

      // The preview + publish confirmation: nothing posts before confirming.
      final publish = find.byKey(const Key('market-share-story-publish'));
      expect(publish, findsOneWidget);
      expect(client.posts, isEmpty);

      await t.enterText(
        find.byKey(const Key('market-share-story-note')),
        'new drop',
      );
      await t.tap(publish);
      await t.pumpAndSettle();

      expect(client.posts.single.$1, '/stories');
      expect(client.posts.single.$2, {
        'productId': 'p1',
        'caption': 'new drop',
      });
      expect(find.text('Added to your story'), findsOneWidget);
    });

    testWidgets('a product without a photo offers no add-to-story action', (
      t,
    ) async {
      await pump(t); // default product carries no public photo
      await open(t);
      expect(find.byKey(const Key('market-share-to-story')), findsNothing);
    });
  });
}
