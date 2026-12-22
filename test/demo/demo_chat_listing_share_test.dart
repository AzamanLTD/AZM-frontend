// Demo chats share real listings: each card names an item in the demo
// catalogue, lifts into the live preview, and opens that exact item in its
// shop. Money cards carry the server's word, so none reads "—".

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_money_card.dart';
import 'package:azaman/widgets/chat_product_preview.dart';

List<Map<String, dynamic>> _thread(String id) =>
    (DemoSeedData.friendMessages(id)['messages'] as List)
        .cast<Map<String, dynamic>>();

Iterable<Map<String, dynamic>> _everyMessage() => [
  for (final f in DemoSeedData.friends()) ..._thread('${f['friendshipId']}'),
];

Iterable<Map<String, dynamic>> _links() =>
    _everyMessage().where((m) => m['messageType'] == 'LINK');

Future<Map<String, dynamic>> _get(String path) async =>
    jsonDecode((await DemoServer.get(path))!.body) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every shared link opens a listing the demo server really has',
    () async {
      expect(_links(), hasLength(3));
      for (final m in _links()) {
        final id = m['id'];
        final location = marketplaceLocation(Uri.parse('${m['content']}'));
        expect(location, isNotNull, reason: '$id must open inside the app');
        expect(m['mediaUrl'], isNotEmpty, reason: '$id draws as a card');
        final preview = m['linkPreview'] as Map;
        final uri = Uri.parse(location!);
        final business =
            (await _get('/business/${uri.pathSegments.last}'))['business']
                as Map;
        expect(preview['image'], isNotEmpty);

        final ref = chatProductRef(location);
        if (ref == null) {
          expect(preview['title'], business['businessName']);
          continue;
        }
        final product =
            (await _get('/business/products/${ref.productId}'))['product']
                as Map;
        expect(product['businessProfileId'], business['id'], reason: '$id');
        expect(product['isActive'], isTrue);
        expect(preview['title'], product['name']);
        expect(preview['description'], contains('GH₵ ${product['priceGhs']}'));
        expect(
          preview['description'],
          contains('Sold by ${business['businessName']}'),
        );
        expect(preview['image'], (product['imageUrls'] as List).first);

        // The shop's own catalogue lists it too, so "Open in store" finds it.
        final menu = DemoMarketplaceSeed.publicMenu(ref.bizId);
        expect([
          for (final s in menu['sections'] as List)
            for (final p in s['products'] as List) p['id'],
        ], contains(ref.productId));
      }
    },
  );

  test('Ibrah shares a place and a product, not pictures of them', () {
    final thread = _thread('103');
    // The only pictures left are photos of the place itself.
    for (final m in thread.where((m) => m['messageType'] == 'IMAGE')) {
      expect(m['mediaUrl'], startsWith('art:stay:'));
    }
    expect(thread.where((m) => m['messageType'] == 'LINK'), hasLength(2));
    final latest = DemoSeedData.friends()[2]['latestMessage'] as Map;
    expect(latest['content'], thread.last['content']);
    expect(latest['messageType'], thread.last['messageType']);
  });

  test('demo money cards say what happened, to whom, and why', () {
    final references = <String>{};
    for (final raw in _everyMessage()) {
      final m = ChatMessage.fromJson(raw, myUserId: DemoSeedData.demoUserId);
      if (m.kind != MessageKind.peerTransfer &&
          m.kind != MessageKind.transferRequest) {
        continue;
      }
      final event = ChatMoneyEvent.of(m)!;
      expect(m.amount, greaterThan(0), reason: m.id);
      expect(m.currency, 'GHS', reason: m.id);
      expect(m.metadata!['memo'], isNotEmpty, reason: m.id);
      expect(m.senderAvatar, startsWith('art:person:'), reason: m.id);
      if (m.kind == MessageKind.transferRequest) {
        expect(event.status, 'Pending', reason: m.id);
        continue;
      }
      expect(event.status, 'Paid', reason: m.id);
      expect(m.metadata!['type'], m.isMe ? 'sent' : 'received', reason: m.id);
      expect(
        references.add('${m.metadata!['reference']}'),
        isTrue,
        reason: '${m.id} reuses the reference of another payment',
      );
    }
    expect(references, isNotEmpty);
  });

  testWidgets('tapping the tee lifts its preview and opens it in the shop', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    AppConfig.enableDemoMode();
    final container = ProviderContainer();
    container
        .read(authProvider)
        .setUser(
          User(
            id: DemoSeedData.demoUserId,
            username: DemoSeedData.demoUsername,
            email: 'demo@example.invalid',
            token: DemoSeedData.demoToken,
            role: 'USER',
          ),
        );
    String? opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const FriendChatScreen(
            friendshipId: '103',
            friendUsername: 'Ibrah',
            friendId: 4,
          ),
        ),
        GoRoute(
          path: '/business/:bizId',
          builder: (_, state) {
            opened = state.uri.toString();
            return const Scaffold(body: Text('the shop'));
          },
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await tester.tap(find.text('Cotton Crew Tee'));
    await settle();
    expect(find.text('Open in store'), findsOneWidget);
    expect(find.text(AzMoney.ghsExact('25.50')!), findsOneWidget);
    expect(find.text('before options'), findsOneWidget);
    // Its drawn photos swipe in the preview.
    expect(
      find.descendant(
        of: find.byType(PageView),
        matching: find.byType(AzamanNetworkImage),
      ),
      findsWidgets,
    );

    await tester.tap(find.text('Open in store'));
    await settle();
    expect(find.text('the shop'), findsOneWidget);
    expect(opened, '/business/BIZ-RETAIL-001?product=prod-tshirt');

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    router.dispose();
    expect(tester.takeException(), isNull);
  });
}
