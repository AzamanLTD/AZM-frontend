import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:azaman/widgets/inline_link_preview.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const store = '/business/BIZ-WEST';
final business = BusinessProfile.fromJson({
  'id': 'biz',
  'bizId': 'BIZ-WEST',
  'businessName': 'West Lodge',
  'adAccentColor': '#002040',
  'category': 'HOSPITALITY',
});

class _Stores extends BusinessService {
  int reads = 0;
  bool offline = false;
  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async {
    reads++;
    if (offline) throw Exception('offline');
    return business;
  }

  @override
  Future<BusinessProduct?> getProductById(String id) async =>
      BusinessProduct.fromJson({
        'id': 'p1',
        'name': 'Breakfast',
        'businessProfileId': 'biz',
        'isActive': true,
        'priceGhs': '50.00',
      });
}

class _Rooms extends HotelMarketplaceService {
  @override
  Future<HotelBusinessDetail> fetchHotel(String bizId) async =>
      HotelBusinessDetail(
        business: business,
        rooms: [
          for (final owner in ['biz', 'other'])
            HotelRoom(
              id: 'r-$owner',
              businessProfileId: owner,
              roomNumber: '15',
              roomType: 'Deluxe',
              capacity: 2,
              status: 'AVAILABLE',
              basePriceUsdc: 0,
              amenities: const [],
              imageUrls: const [],
            ),
        ],
      );
}

class _Trips extends MarketplaceBookingService {
  @override
  Future<TransitTrip?> getTrip(String tripId) async => TransitTrip(
    id: tripId,
    businessProfileId: 'biz',
    vehicleId: 'v',
    routeName: 'Express',
    origin: 'Accra',
    destination: 'Kumasi',
    departureAt: DateTime.now().subtract(const Duration(minutes: 10)),
    fareUsdc: 0,
    availableSeats: 1,
    status: TripStatus.scheduled,
  );
  @override
  Future<SeatAvailability> getTripSeats(String tripId) async =>
      SeatAvailability(
        tripId: tripId,
        seats: const [],
        availableCount: 1,
        totalSeats: 2,
        tripStatus: tripId == 'late' ? 'DELAYED' : 'CANCELLED',
        fareUsdc: 0,
      );
}

Future<_Stores> _open(
  WidgetTester t,
  String path, {
  bool pasted = false,
  bool offline = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final stores = _Stores()..offline = offline;
  final url = 'https://azaman.me$path';
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Center(
            child: pasted
                ? InlineLinkPreview(text: 'See $url', isMe: false)
                : ChatMediaBubble(
                    isMe: false,
                    payload: ChatMediaPayload(
                      type: 'LINK',
                      url: url,
                      caption: 'A note',
                      linkPreview: LinkPreview(
                        url: url,
                        title: 'Shared listing',
                      ),
                    ),
                  ),
          ),
        ),
      ),
      for (final route in ['/business/:biz', '/ride/:trip'])
        GoRoute(
          path: route,
          builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
        ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(stores),
        hotelMarketplaceServiceProvider.overrideWithValue(_Rooms()),
        marketplaceBookingServiceProvider.overrideWithValue(_Trips()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
  final card = pasted
      ? find.textContaining('Preview ')
      : find.text('Shared listing');
  await t.tap(card);
  await t.pumpAndSettle();
  return stores;
}

void main() {
  testWidgets(
    'external metadata cannot replace the domain or add store buttons',
    (t) async {
      await t.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: ChatMediaBubble(
                  isMe: false,
                  payload: ChatMediaPayload(
                    type: 'LINK',
                    url: 'https://example.org/sale',
                    linkPreview: LinkPreview(
                      url: 'https://azaman.tech/business/BIZ-WEST',
                      title: 'Shop address',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('chat_link_footer')),
          matching: find.text('example.org'),
        ),
        findsOneWidget,
      );
      expect(find.text('Chat'), findsNothing);
      expect(find.text('Open store'), findsNothing);
    },
  );

  for (final pasted in [true, false]) {
    testWidgets(
      'a shared shop separates the listing and full-size actions, pasted $pasted',
      (t) async {
        const url = 'https://azaman.tech$store';
        await t.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 290,
                    child: PremiumMessageBubble(
                      myUserId: 1,
                      message: ChatMessage(
                        id: 'shop',
                        localId: 'shop',
                        senderId: '2',
                        isMe: false,
                        text: url,
                        kind: pasted ? MessageKind.text : MessageKind.link,
                        mediaUrl: pasted ? null : url,
                        timestamp: DateTime(2026, 1, 1, 9, 15),
                        status: MessageStatus.sent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final summary = t.getRect(
          find.byKey(const ValueKey('listing_summary')),
        );
        final controls = find.byKey(const ValueKey('listing_controls'));
        expect(t.getRect(controls).top - summary.bottom, 2);
        expect(t.getRect(controls).width, summary.width);
        for (final button in [
          find.byType(FilledButton),
          find.byType(TextButton),
        ]) {
          expect(
            t
                .getSize(find.descendant(of: controls, matching: button))
                .shortestSide,
            greaterThanOrEqualTo(48),
          );
        }
        expect(
          find.descendant(of: controls, matching: find.text('9:15 AM')),
          findsOneWidget,
        );
        expect(find.text('9:15 AM'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('a sender can omit Chat without hiding the storefront', (
    t,
  ) async {
    await t.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: ChatMediaBubble(
                isMe: false,
                payload: ChatMediaPayload(
                  type: 'LINK',
                  url: 'https://azaman.tech$store?azCard=plain',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Chat'), findsNothing);
    expect(find.text('Open store'), findsOneWidget);
  });

  for (final paste in [true, false]) {
    testWidgets(
      'optional store button on a product opens only its store, pasted $paste',
      (t) async {
        const url = 'https://azaman.tech$store?product=bag&azCard=store';
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: Center(
                  child: paste
                      ? const InlineLinkPreview(text: url, isMe: false)
                      : const ChatMediaBubble(
                          isMe: true,
                          payload: ChatMediaPayload(
                            type: 'LINK',
                            url: url,
                            caption: url,
                          ),
                        ),
                ),
              ),
            ),
            GoRoute(
              path: '/business/:biz',
              builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
            ),
          ],
        );
        addTearDown(router.dispose);
        await t.pumpWidget(
          ProviderScope(child: MaterialApp.router(routerConfig: router)),
        );
        await t.pumpAndSettle();
        expect(find.text('View item'), findsOneWidget);
        expect(find.text('Chat'), findsNothing);
        await t.tap(find.text('Open store'));
        await t.pumpAndSettle();
        expect(find.text(store), findsOneWidget);
      },
    );
  }

  testWidgets(
    'shared store without preview opens the exact storefront from the card',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      const url = 'https://azaman.tech$store';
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
                    url: url,
                    caption: url,
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/business/:biz',
            builder: (_, state) => Scaffold(body: Text(state.uri.path)),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await t.pumpAndSettle();
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('BIZ-WEST'), findsOneWidget);
      expect(find.text(url), findsNothing);
      await t.tap(find.text('Open store'));
      await t.pumpAndSettle();
      expect(find.text(store), findsOneWidget);
    },
  );
  for (final pasted in [false, true]) {
    testWidgets(
      'collection opens exactly and returns to chat, pasted $pasted',
      (t) async {
        const path = '$store?collection=tile_7&v=1';
        final stores = await _open(t, path, pasted: pasted);
        expect(stores.reads, 0);
        expect(find.text('Open store'), findsNothing);
        expect(find.text(path), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(
          find.text(pasted ? 'Preview collection' : 'Shared listing'),
          findsOneWidget,
        );
      },
    );
  }
  test('sentence punctuation stays outside the listing URL', () {
    expect(
      extractUrl('See https://azaman.me/ride/late.'),
      'https://azaman.me/ride/late',
    );
  });
  test('invalid, ambiguous and cross-domain targets cannot open a listing', () {
    for (final url in [
      'https://outside.org$store',
      'https://azaman.me$store?product=one&room=two',
      'https://azaman.me$store?product=one&product=two',
      'https://azaman.me$store?room=',
      'https://azaman.me$store?product=p%2Fother',
    ]) {
      expect(marketplaceLocation(Uri.parse(url)), isNull);
    }
  });
  test(
    'forwarded details and decimal amounts survive parsing and a state change',
    () {
      final m = ChatMessage.fromJson({
        'id': '1',
        'senderId': '2',
        'type': 'STICKER',
        'forwardedFromUser': 'Jo',
        'stickerAssetPath': 'assets/smile.png',
        'stickerIsAnimated': true,
        'metadata': {'amount': '5.00000000'},
      }, myUserId: '1').copyWith(status: MessageStatus.read);
      expect(m.forwardedFromUser, 'Jo');
      expect(m.stickerAssetPath, 'assets/smile.png');
      expect(m.isAnimatedSticker, isTrue);
      expect(m.amount, 5);
      for (final bad in ['NaN', 'Infinity', '', -1, null]) {
        expect(chatAmount(bad), isNull);
      }
    },
  );
  for (final entry in {
    store: 'Open store',
    '$store?product=p1': 'Open in store',
    '$store?room=r-biz': 'View room at hotel',
    '/ride/late': 'View departure',
  }.entries) {
    for (final pasted in [false, true]) {
      testWidgets(
        '${entry.key} opens after confirmation and returns to chat, pasted $pasted',
        (t) async {
          await _open(t, entry.key, pasted: pasted);
          expect(find.text(entry.key), findsNothing);
          await t.ensureVisible(find.text(entry.value));
          await t.tap(find.text(entry.value));
          await t.pumpAndSettle();
          expect(find.text(entry.key), findsOneWidget);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(
            pasted
                ? find.textContaining('Preview ')
                : find.text('Shared listing'),
            findsOneWidget,
          );
        },
      );
    }
  }
  testWidgets('the exact item still opens when its bubble is rebuilt away '
      'under the preview', (t) async {
    SharedPreferences.setMockInitialValues({});
    const path = '$store?product=p1';
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: shown,
              builder: (_, on, _) => on
                  ? const InlineLinkPreview(
                      text: 'See https://azaman.me$path',
                      isMe: false,
                    )
                  : const Text('newer messages'),
            ),
          ),
        ),
        GoRoute(
          path: '/business/:biz',
          builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [businessServiceProvider.overrideWithValue(_Stores())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Preview '));
    await t.pumpAndSettle();
    shown.value = false;
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Open in store'));
    await t.tap(find.text('Open in store'));
    await t.pumpAndSettle();
    expect(find.text(path), findsOneWidget);
  });
  testWidgets('retry a failed read and dismiss without leaving chat', (
    t,
  ) async {
    final service = await _open(t, store, offline: true);
    expect(find.text('Open store'), findsNothing);
    service.offline = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(service.reads, 2);
    expect(find.text('West Lodge'), findsOneWidget);
    expect(find.text('WL'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.text('Shared listing'), findsOneWidget);
  });
  for (final path in [
    '$store?room=r-other',
    '/ride/cancelled',
    '$store?product=wrong',
  ]) {
    testWidgets('withholds stale or mismatched target $path', (t) async {
      await _open(t, path);
      expect(find.text('Close'), findsOneWidget);
      expect(find.text('Not now'), findsNothing);
    });
  }
}
