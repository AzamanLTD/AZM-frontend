// Links inside a message: what a tap opens, what stays as it was, and a card
// that shows the real host, asks once and never moves the chat.
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/link_previews.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';

ChatMessage _msg(
  String text, {
  String id = 'm1',
  bool me = false,
  MessageKind kind = MessageKind.text,
  String? mediaUrl,
  String? forwardedFrom,
}) => ChatMessage(
  id: id,
  localId: id,
  senderId: me ? '7' : '2',
  senderUsername: 'ama',
  isMe: me,
  text: text,
  kind: kind,
  timestamp: DateTime(2026, 12, 1, 10),
  status: MessageStatus.sent,
  mediaUrl: mediaUrl,
  forwardedFromUser: forwardedFrom,
);

class _Socket extends Fake implements io.Socket {
  final sent = <(String, dynamic)>[];
  final _handlers = <String, List<Function>>{};
  @override
  bool connected = true;
  @override
  void emit(String event, [dynamic data]) => sent.add((event, data));
  @override
  Function() on(String event, dynamic Function(dynamic) handler) {
    final handlers = _handlers.putIfAbsent(event, () => [])..add(handler);
    return () => handlers.remove(handler);
  }

  void receive(String event, dynamic data) {
    for (final handler in [...?_handlers[event]]) {
      handler(data);
    }
  }
}

class _Me extends AuthProvider {
  @override
  User? get user => User(
    id: '7',
    username: 'me',
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final opened = <String>[];
  var canOpen = true;

  /// Requests to the server, and the answer to the next preview.
  final asked = <(String, Map<String, dynamic>)>[];
  late Completer<Map<String, dynamic>?> preview;

  Iterable<String> previewsAsked() => asked
      .where((r) => r.$1.endsWith('/chat/link-preview'))
      .map((r) => r.$2['url'] as String);

  setUpAll(() {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        asked.add(('${request.method} ${request.url.path}', body));
        if (request.url.path.endsWith('/chat/link-preview')) {
          return http.Response(
            jsonEncode({'success': true, 'preview': await preview.future}),
            200,
          );
        }
        return http.Response(jsonEncode({'messages': <Object>[]}), 200);
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    opened.clear();
    asked.clear();
    canOpen = true;
    LinkPreviews.instance.clearForTest();
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch') {
          opened.add((call.arguments as Map)['url'] as String);
        }
        return canOpen;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// A test that ends with the chat closed and no request left waiting.
  void linkTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      preview = Completer();
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 31));
    });
  }

  Future<void> show(
    WidgetTester tester,
    List<ChatMessage> messages, {
    bool group = false,
    TextDirection direction = TextDirection.ltr,
    double textScale = 1,
    bool noPictures = false,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: ListView(
                  children: [
                    for (final m in messages)
                      PremiumMessageBubble(
                        key: ValueKey(m.id),
                        message: m,
                        myUserId: 7,
                        showAvatar: group,
                        showSenderName: group,
                        onReply: (_) {},
                      ),
                    const Text('after', key: ValueKey('after')),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (final path in ['/storefront/:id', '/susu/invite/:token'])
          GoRoute(
            path: path,
            builder: (_, state) => Scaffold(body: Text('page ${state.uri}')),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fixedTier(AzTier.still),
          if (noPictures) ...[
            chatPicturesLoadProvider.overrideWithValue(false),
            cachedChatPictureProvider.overrideWith((ref, url) async => null),
          ],
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
  }

  /// Taps the words [shown] inside the message text.
  Future<void> tapWords(WidgetTester tester, String shown) async {
    TapGestureRecognizer? tap;
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      text.text.visitChildren((span) {
        if (span is TextSpan &&
            span.text == shown &&
            span.recognizer is TapGestureRecognizer) {
          tap = span.recognizer! as TapGestureRecognizer;
        }
        return tap == null;
      });
    }
    expect(tap, isNotNull, reason: '"$shown" is not a link');
    tap!.onTap!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  final card = find.byKey(const ValueKey('chat_link_card'));

  testWidgets(
    'editing a nickname uses native emoji without changing cursor offsets',
    (tester) async {
      const name = 'Ama \u2764';
      final input = PersonNameController(text: name);
      addTearDown(input.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TextField(controller: input)),
        ),
      );
      final span = input.buildTextSpan(
        context: tester.element(find.byType(TextField)),
        withComposing: false,
      );
      expect(span.toPlainText(), name);
      expect(
        span.children!.last.style?.fontFamilyFallback,
        contains('Noto Color Emoji'),
      );
      expect(input.text.length, name.length);
    },
  );

  test('count whole emoji without treating ordinary symbols as pictures', () {
    for (final symbol in [
      '❤️',
      '❤',
      '👍🏿',
      '👩‍👩‍👧‍👦',
      '🇬🇭',
      '1️⃣',
      '❤️‍🔥',
    ]) {
      expect(standaloneEmojiSize(symbol), 54, reason: symbol);
    }
    expect(standaloneEmojiSize('😂 😂'), 44);
    expect(standaloneEmojiSize('🔥❤️👏'), 36);
    for (final text in [
      '❤︎',
      '1',
      '©',
      'Hello ❤️',
      '😂😂😂😂',
      '',
      '🇬🇭\n❤️',
    ]) {
      expect(standaloneEmojiSize(text), isNull, reason: text);
    }
    expect(chatGlyphs('❤︎').toPlainText(), '❤︎');
    expect(chatGlyphs('❤').toPlainText(), '❤️');
  });

  linkTest('emoji stay intact beside a tappable link', (tester) async {
    preview.complete(null);
    final message = _msg('❤ example.com/menu 👩‍👩‍👧‍👦');
    await show(tester, [message]);
    expect(
      find.text('❤️ example.com/menu 👩‍👩‍👧‍👦', findRichText: true),
      findsOneWidget,
    );
    expect(message.text, '❤ example.com/menu 👩‍👩‍👧‍👦');
    await tapWords(tester, 'example.com/menu');
    expect(opened, ['https://example.com/menu']);
  });

  linkTest('preview and address meet without an enclosing frame', (
    tester,
  ) async {
    preview.complete(null);
    await show(tester, [_msg('https://example.com/menu')]);
    final address = tester.getRect(
      find.byKey(const ValueKey('message_bubble_body')),
    );
    final top = tester.getRect(card);
    expect(top.width, closeTo(address.width, 1));
    expect(top.bottom, closeTo(address.top, 2));
    expect(
      (tester.widget<Container>(card).decoration! as BoxDecoration).border,
      isNull,
    );
  });

  for (final me in [false, true]) {
    linkTest(
      'a forwarded message has one joined attribution on the ${me ? "right" : "left"}',
      (tester) async {
        await show(tester, [
          _msg('Meet by the station', me: me, forwardedFrom: 'Original author'),
        ], group: true);
        final cap = find.byKey(const ValueKey('chat_forward_cap'));
        final body = find.byKey(const ValueKey('message_bubble_body'));
        expect(
          find.descendant(of: cap, matching: find.text('Forwarded')),
          findsOneWidget,
        );
        expect(find.text('Original author'), findsNothing);
        expect(
          find.descendant(of: body, matching: find.text('Forwarded')),
          findsNothing,
        );
        final top = tester.getRect(cap);
        final bottom = tester.getRect(body);
        expect(bottom.top - top.bottom, closeTo(2, 0.1));
        expect(
          me ? top.right : top.left,
          closeTo(me ? bottom.right : bottom.left, 0.1),
        );
        expect(
          (tester.widget<Container>(cap).decoration! as BoxDecoration).border,
          isNull,
        );
      },
    );
  }

  for (final native in [true, false]) {
    linkTest(
      'shared items replace the raw address in a narrow conversation, native $native',
      (tester) async {
        tester.view.physicalSize = const Size(960, 2700);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        const url =
            'https://azaman.tech/business/BIZ-SHOP01?product=p1&azCard=save';
        await show(
          tester,
          [
            _msg(
              url,
              kind: native ? MessageKind.link : MessageKind.text,
              mediaUrl: native ? url : null,
              forwardedFrom: 'Ama',
            ),
          ],
          group: true,
          textScale: 1.6,
          noPictures: true,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Forwarded'), findsOneWidget);
        expect(find.text('View item'), findsOneWidget);
        expect(find.text('Save'), findsOneWidget);
        expect(find.text(url, findRichText: true), findsNothing);
      },
    );
  }
  linkTest(
    'a forwarded link keeps two pieces even with larger text and pictures off',
    (tester) async {
      tester.view.physicalSize = const Size(960, 2700);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      const url = 'https://example.com/menu';
      preview.complete({
        'url': url,
        'title': 'Weekend menu',
        'image': 'https://example.com/photo.jpg',
        'status': 'OK',
      });
      await show(
        tester,
        [_msg(url, forwardedFrom: 'Original author')],
        group: true,
        textScale: 1.6,
        noPictures: true,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(of: card, matching: find.text('Forwarded')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('chat_forward_cap')), findsNothing);
      expect(
        find.descendant(of: card, matching: find.byType(AzamanNetworkImage)),
        findsNothing,
      );
      expect(find.text('Weekend menu'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      final body = find.byKey(const ValueKey('message_bubble_body'));
      expect(
        tester.getRect(card).width,
        closeTo(tester.getRect(body).width, 1),
      );
      expect(tester.getRect(card).bottom, closeTo(tester.getRect(body).top, 2));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(opened, [url]);
    },
  );

  linkTest('a single red heart uses large native emoji type in chat', (
    tester,
  ) async {
    await show(tester, [_msg('❤️')]);
    final rich = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == '❤️',
      ),
    );
    expect(rich.text.style?.fontSize, 54);
    expect(
      rich.text
          .getSpanForPosition(const TextPosition(offset: 0))
          ?.style
          ?.fontFamilyFallback,
      contains('Noto Color Emoji'),
    );
  });

  linkTest('links, emails and numbers open in the right app', (tester) async {
    preview.complete(null);
    await show(tester, [
      _msg('See example.com/menu, ama@example.com or 024 123 4567'),
    ]);
    await tapWords(tester, 'example.com/menu');
    await tapWords(tester, 'ama@example.com');
    await tapWords(tester, '024 123 4567');
    expect(opened, [
      'https://example.com/menu',
      'mailto:ama@example.com',
      'tel:0241234567',
    ]);
  });

  linkTest('a real tap on the words opens, holding shows the menu', (
    tester,
  ) async {
    preview.complete(null);
    await show(tester, [_msg('https://example.com/a')]);
    final words = find.text('https://example.com/a');
    await tester.tap(words);
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, ['https://example.com/a']);

    await tester.longPress(words);
    // The bubble is captured with the engine, which needs real time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, hasLength(1));
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
  });

  linkTest('our own pages open inside the app', (tester) async {
    preview.complete(null);
    await show(tester, [
      _msg('azaman.me/storefront/s1 and https://azaman.tech/susu/invite/t1'),
    ]);
    await tapWords(tester, 'azaman.me/storefront/s1');
    await tester.pumpAndSettle();
    expect(find.text('page /storefront/s1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapWords(tester, 'https://azaman.tech/susu/invite/t1');
    await tester.pumpAndSettle();
    expect(find.text('page /susu/invite/t1'), findsOneWidget);
    expect(opened, isEmpty);
  });

  linkTest('our other pages open in the browser; an invite is explained', (
    tester,
  ) async {
    preview.complete(null);
    await show(tester, [_msg('azaman.me/about or azaman.me/invite/ABC')]);
    await tapWords(tester, 'azaman.me/about');
    expect(opened, ['https://azaman.me/about']);
    await tapWords(tester, 'azaman.me/invite/ABC');
    expect(opened, hasLength(1));
    expect(find.textContaining('new to Azaman'), findsOneWidget);
  });

  linkTest('an address that hides its host is shown before it opens', (
    tester,
  ) async {
    const text = 'https://azaman.me@evil.com/pay';
    await show(tester, [_msg(text)]);
    // The message keeps the sender's words, the card says the real host.
    expect(find.text(text), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('evil.com')),
      findsOneWidget,
    );
    expect(previewsAsked(), isEmpty);

    await tapWords(tester, text);
    expect(opened, isEmpty);
    expect(find.text('Check this address'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open anyway'));
    await tester.pumpAndSettle();
    expect(opened, ['https://azaman.me@evil.com/pay']);
  });

  linkTest('a long host is never cut', (tester) async {
    preview.complete(null);
    final host = 'azaman.me.${'secure-login-'.padRight(60, 'x')}.evil-site.com';
    await show(tester, [_msg('https://$host/a')]);
    final shown = tester.widget<Text>(
      find.descendant(of: card, matching: find.text(host)),
    );
    expect(shown.maxLines, isNull);
    expect(shown.overflow, isNull);
    expect(tester.takeException(), isNull);
  });

  linkTest('no app for the link is said, not hidden', (tester) async {
    preview.complete(null);
    canOpen = false;
    await show(tester, [_msg('Call 0241234567')]);
    await tapWords(tester, '0241234567');
    expect(find.text('This device cannot make calls.'), findsOneWidget);
  });

  linkTest('a message without links is drawn as before', (tester) async {
    await show(tester, [_msg('See you at six')]);
    expect(find.text('See you at six'), findsOneWidget);
    expect(card, findsNothing);
    expect(asked, isEmpty);
  });

  linkTest('a photo caption has its links too', (tester) async {
    await show(tester, [
      _msg(
        'Menu: example.com/menu',
        kind: MessageKind.document,
        mediaUrl: 'https://media.example/a.pdf',
      ),
    ]);
    await tapWords(tester, 'example.com/menu');
    expect(opened, ['https://example.com/menu']);
  });

  for (final direction in TextDirection.values) {
    linkTest('mixed scripts and emoji keep every character, $direction', (
      tester,
    ) async {
      preview.complete(null);
      const text = '👩🏾‍🍳 شوف example.com/قائمة 🎉 הנה 0241234567 👍🏾';
      await show(tester, [_msg(text)], direction: direction);
      expect(find.text(text), findsOneWidget);
      await tapWords(tester, 'example.com/قائمة');
      expect(opened.single, startsWith('https://example.com/%D9%82'));
      await tapWords(tester, '0241234567');
      expect(opened.last, 'tel:0241234567');
      expect(tester.takeException(), isNull);
    });
  }

  for (final scale in [1.0, 2.0]) {
    for (final group in [false, true]) {
      linkTest('the card asks once and never moves the chat '
          '(group $group, text $scale)', (tester) async {
        tester.view.physicalSize = const Size(1200, 4200);
        addTearDown(tester.view.reset);
        await show(
          tester,
          [
            _msg('example.com/menu', id: 'a'),
            _msg('Again: https://example.com/menu', id: 'b'),
          ],
          group: group,
          textScale: scale,
        );
        expect(card, findsNWidgets(2));
        final after = find.byKey(const ValueKey('after'));
        final place = tester.getTopLeft(after);
        final size = tester.getSize(card.first);

        preview.complete({
          'url': 'https://example.com/menu',
          // The page says it is somebody else.
          'siteName': 'AZAMAN.ME',
          'title': 'A very long menu title ' * 6,
          'description': 'Everything on the menu ' * 10,
          'status': 'OK',
        });
        await settle(tester);
        expect(find.textContaining('A very long menu title'), findsNWidgets(2));
        expect(find.text('example.com'), findsNWidgets(2));
        expect(find.textContaining('AZAMAN.ME'), findsNothing);
        expect(tester.getTopLeft(after), place);
        expect(tester.getSize(card.first), size);
        expect(previewsAsked(), ['https://example.com/menu']);
        expect(tester.takeException(), isNull);
      });
    }
  }

  linkTest('a page with nothing to say keeps its host and its place', (
    tester,
  ) async {
    await show(tester, [_msg('example.com/menu')]);
    final place = tester.getTopLeft(find.byKey(const ValueKey('after')));
    preview.complete({
      'url': 'https://example.com/menu',
      'title': null,
      'status': 'FAILED',
    });
    await settle(tester);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('Open this link'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('after'))), place);
  });

  for (final kind in [ChatContext.friend, ChatContext.group]) {
    linkTest('sending a link in a ${kind.name} chat asks once and stores '
        'the preview only where the server keeps it', (tester) async {
      final socket = _Socket();
      SocketService.instance.rawSocketForTesting = socket;
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Me()),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );
      final params = ChatContextParams(context: kind, contextId: 'c1');
      final chat = container.listen(premiumChatProvider(params), (_, __) {});
      await settle(tester);

      container
          .read(premiumChatProvider(params).notifier)
          .sendTextMessage('Look: example.com/menu');
      preview.complete({
        'url': 'https://example.com/menu',
        'title': 'Menu',
        'status': 'OK',
      });
      LinkPreviews.instance.of(Uri.parse('https://example.com/menu'));
      await settle(tester);
      expect(previewsAsked(), ['https://example.com/menu']);
      final sent = chat.read().messages.single;
      expect(sent.linkPreview?['title'], 'Menu');

      // The preview was here before the server confirmed the message.
      Iterable<String> stored() =>
          asked.map((r) => r.$1).where((r) => r.startsWith('PATCH'));
      expect(stored(), isEmpty);
      socket.receive('message_ack', {
        'localId': sent.localId,
        'id': 's1',
        'createdAt': DateTime(2026, 12, 1, 11).toIso8601String(),
      });
      await settle(tester);
      if (kind == ChatContext.friend) {
        expect(
          stored().single,
          endsWith('/friends/chat/messages/s1/link-preview'),
        );
      } else {
        expect(stored(), isEmpty);
      }
      chat.close();
      container.dispose();
      await tester.pump(const Duration(seconds: 30));
    });
  }
}
