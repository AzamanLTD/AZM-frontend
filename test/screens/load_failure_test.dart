// A failed load says so and can be tried again; it is never shown as an empty
// list. And the small fixes that came with it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/chat/starred_messages_screen.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/screens/marketplace/business_products_screen.dart';
import 'package:azaman/screens/saved_wallets_screen.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/widgets/promo_banner_widget.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';

const _storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// Answers by path (JSON body), or null for no connection. The app's one API
/// client is made at its first use, so every test shares this one transport.
Object? Function(String path) _reply = (_) => null;

class _Transport extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = _reply(request.url.path);
    if (body == null) throw http.ClientException('off');
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget home) =>
    http.runWithClient(() async {
      await tester.pumpWidget(ProviderScope(child: MaterialApp(home: home)));
      await _settle(tester);
    }, _Transport.new);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_storage, (_) async => null);
  });

  for (final (name, screen, failed, empty) in [
    (
      'a store with no products',
      const BusinessProductsScreen(bizId: 'BIZ-1') as Widget,
      "Couldn't load the products",
      'No products yet',
    ),
    (
      'no starred messages',
      const StarredMessagesScreen(),
      "Couldn't load your starred messages",
      'No starred messages',
    ),
    (
      'no payout destinations',
      const SavedWalletsScreen(),
      "Couldn't load your payout destinations",
      null,
    ),
  ]) {
    testWidgets('a failed load is not shown as $name', (tester) async {
      _reply = (_) => null;
      await _pump(tester, screen);
      expect(find.text(failed), findsOneWidget);
      expect(find.text(noConnectionText), findsOneWidget);
      if (empty != null) expect(find.text(empty), findsNothing);

      _reply = (path) => {
        'success': true,
        'data': <Object>[],
        'products': <Object>[],
        'wallets': <Object>[],
        'accounts': <Object>[],
      };
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text(failed), findsNothing);
      if (empty != null) expect(find.text(empty), findsOneWidget);
    });
  }

  testWidgets('close friends are picked from the friend list', (tester) async {
    final asked = <String>[];
    _reply = (path) {
      asked.add(path);
      return path.endsWith('/friends')
          ? {
              'friends': [
                for (final (id, name) in [(7, 'Kofi'), (8, 'Esi')])
                  {
                    'friendshipId': 'f$id',
                    'friend': {'id': id, 'username': name},
                  },
              ],
            }
          : {'success': true, 'data': <Object>[]};
    };
    await _pump(tester, const CloseFriendsScreen());
    await tester.enterText(find.byType(TextField), 'kof');
    await _settle(tester);
    expect(find.text('Kofi'), findsOneWidget);
    expect(find.text('Esi'), findsNothing);
    expect(asked.where((p) => p.contains('contacts')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  group('documents', () {
    test('a caption that is a file name is the name; other text is not', () {
      expect(documentName('Invoice March 2026.pdf'), 'Invoice March 2026.pdf');
      expect(documentName('Menu: example.com/menu'), isNull);
      expect(documentName('see you at six'), isNull);
      expect(documentName(null), isNull);
    });

    testWidgets('the bubble shows the name it was sent with', (tester) async {
      await _pump(
        tester,
        const Scaffold(
          body: ChatMediaBubble(
            isMe: true,
            payload: ChatMediaPayload(
              type: 'DOCUMENT',
              url: 'https://media.example/9f8e7d.pdf',
              caption: 'Lease.pdf',
            ),
          ),
        ),
      );
      expect(find.text('Lease.pdf'), findsOneWidget);
      expect(find.textContaining('9f8e7d'), findsNothing);
    });
  });

  testWidgets('a promotion button opens the store\'s products', (tester) async {
    Future<void> show(String? bizId) => tester.pumpWidget(
      MaterialApp.router(
        key: ValueKey(bizId),
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: PromoBannerWidget(
                  props: const {'title': 'Sale', 'ctaText': 'See it'},
                  business: StorefrontBusinessInfo(bizId: bizId, name: 'Ama'),
                ),
              ),
            ),
            GoRoute(
              path: '/business/:bizId/products',
              builder: (_, state) =>
                  Text('products of ${state.pathParameters['bizId']}'),
            ),
          ],
        ),
      ),
    );
    await show(null);
    expect(find.text('See it'), findsNothing);
    await show('BIZ-1');
    await tester.tap(find.text('See it'));
    await tester.pumpAndSettle();
    expect(find.text('products of BIZ-1'), findsOneWidget);
  });
}
