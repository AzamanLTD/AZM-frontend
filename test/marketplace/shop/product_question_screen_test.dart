import 'dart:async';
import 'dart:convert';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

http.Response _ok(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json'},
);
Map<String, dynamic> _message(String text, String role) => {
  'text': text,
  'senderType': role,
  'createdAt': '2026-12-20T10:00:00Z',
  'id': role,
};

class _Auth extends AuthProvider {
  @override
  User? user;

  void switchTo(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'token',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _Api extends ApiClient {
  final events = StreamController<void>.broadcast();
  final sent = Completer<http.Response>();
  final posts = <Map<String, dynamic>>[];
  final opened = <String>[];
  String orderStore = 'internal';
  int? refusal;
  int reads = 0;
  Completer<void>? holdRead;
  final messages = <Map<String, dynamic>>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.startsWith('/me/shop-orders/')) {
      opened.add(endpoint);
      return _ok({
        'success': true,
        'order': {
          'id': 'receipt-1',
          'orderRef': 'AZ-125',
          'status': 'COMPLETED',
          'store': {'id': orderStore, 'name': 'North'},
          'fulfilment': 'PICKUP',
        },
      });
    }
    expect(endpoint, '/direct-messages/my-thread?businessId=internal');
    if (refusal != null) {
      throw ApiException(message: 'Rejected', statusCode: refusal!);
    }
    final snapshot = _ok({'success': true, 'messages': messages});
    final gate = holdRead;
    holdRead = null;
    if (gate != null) await gate.future;
    return snapshot;
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    if (endpoint == '/direct-messages/my-thread/read') {
      reads++;
      return Future.value(_ok({'success': true}));
    }
    expect(endpoint, '/direct-messages/product-question');
    posts.add(body);
    return sent.future;
  }
}

class _Phone {
  final rows = Completer<List<CustomerText>>();
  final saved = <List<CustomerText>>[];
  final forgotten = <String>[];
  Future<List<CustomerText>> read(String owner, String shop, {String? before}) {
    expect((owner, shop), ('first', 'internal'));
    return rows.future;
  }

  Future<void> save(
    String owner,
    String shop,
    List<CustomerText> texts, {
    bool append = false,
  }) async {
    saved.add(texts);
  }

  Future<void> forget(String owner, String shop) async {
    forgotten.add(shop);
  }
}

Future<void> _open(
  WidgetTester t,
  _Api api, {
  _Auth? auth,
  _Phone? phone,
}) async {
  addTearDown(api.events.close);
  SharedPreferences.setMockInitialValues({});
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 640);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        if (phone != null)
          shopTextHistoryProvider.overrideWithValue((
            read: phone.read,
            save: phone.save,
            forget: phone.forget,
          )),
        if (auth != null) authProvider.overrideWith((ref) => auth),
        shopReplyEventsProvider.overrideWithValue(api.events.stream),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: ShopProductPage(
          business: BusinessProfile.fromJson({
            'id': 'internal',
            'bizId': 'BIZ-SHOP01',
            'businessName': 'North',
            'category': 'RETAIL',
          }),
          product: BusinessProduct.fromJson({
            'id': 'p1',
            'businessProfileId': 'internal',
            'name': 'Tee',
            'priceGhs': '25.50',
            'isActive': true,
          }),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  final button = find.byKey(const Key('shop-product-question'));
  await Scrollable.ensureVisible(t.element(button), alignment: .45);
  await t.pumpAndSettle();
  final loading = api.holdRead != null;
  await t.tap(button);
  if (loading) {
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  } else {
    await t.pumpAndSettle();
  }
}

void main() {
  const link = {
    'orderId': 'receipt-1',
    'orderRef': 'AZ-125',
    'businessProfileId': 'internal',
  };
  final savedText = (
    id: 'old',
    text: 'Saved greeting',
    mine: false,
    at: DateTime.utc(2026),
  );
  testWidgets(
    'saved shop texts are read-only and silent until the live chat answers',
    (t) async {
      final gate = Completer<void>();
      final api = _Api()..holdRead = gate;
      api.messages.add(_message('Current answer', 'business'));
      final phone = _Phone()..rows.complete([savedText]);
      await _open(t, api, auth: _Auth()..switchTo('first'), phone: phone);
      expect(find.text('Saved greeting'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(api.reads, 0);
      expect(api.posts, isEmpty);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Saved greeting'), findsNothing);
      expect(find.text('Current answer'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(phone.saved.single.single.text, 'Current answer');
    },
  );
  for (final denied in [false, true]) {
    testWidgets(
      'late phone read loses to live empty or denied shop chat, denied $denied',
      (t) async {
        final api = _Api();
        if (denied) api.refusal = 403;
        final phone = _Phone();
        await _open(t, api, auth: _Auth()..switchTo('first'), phone: phone);
        phone.rows.complete([savedText]);
        await t.pumpAndSettle();
        expect(find.text('Saved greeting'), findsNothing);
        expect(phone.forgotten, denied ? ['internal'] : isEmpty);
        if (!denied) expect(phone.saved.single, isEmpty);
      },
    );
  }
  testWidgets(
    'a saved conversation cannot cross accounts or restore an order action',
    (t) async {
      final phone = _Phone();
      final api = _Api()
        ..messages.add({..._message('My basket', 'user'), 'cartOrder': link});
      final auth = _Auth()..switchTo('first');
      await _open(t, api, auth: auth, phone: phone);
      expect(phone.saved.single, isEmpty);
      auth.switchTo('second');
      phone.rows.complete([savedText]);
      await t.pumpAndSettle();
      expect(find.text('Saved greeting'), findsNothing);
      expect(find.text('My basket'), findsNothing);
    },
  );

  for (final mismatch in [false, true]) {
    testWidgets(
      'a consumed cart opens its exact order, different store $mismatch',
      (t) async {
        final api = _Api();
        if (mismatch) api.orderStore = 'different';
        api.messages.add({
          ..._message('Can you offer a better price?', 'user'),
          'cartOrder': link,
        });
        await _open(t, api, auth: _Auth()..switchTo('first'));
        expect(api.opened, isEmpty);
        await t.tap(find.text('View order AZ-125'));
        await t.pumpAndSettle();
        expect(api.opened, ['/me/shop-orders/receipt-1']);
        expect(
          find.text('This order did not load.'),
          mismatch ? findsOneWidget : findsNothing,
        );
        expect(find.byKey(const ValueKey('shop-order-title')), findsOneWidget);
      },
    );
  }
  testWidgets(
    'typed references, business replies and mismatched cart links stay ordinary messages',
    (t) async {
      final api = _Api();
      api.messages.addAll([
        _message('View order AZ-125', 'user'),
        {..._message('A reply', 'business'), 'cartOrder': link},
        {
          ..._message('Other shop', 'user'),
          'id': 'other',
          'cartOrder': {...link, 'businessProfileId': 'elsewhere'},
        },
        {
          ..._message('Request', 'user'),
          'id': 'path',
          'cartOrder': {...link, 'orderId': '../orders'},
        },
      ]);
      await _open(t, api, auth: _Auth()..switchTo('first'));
      expect(
        find.byWidgetPredicate((w) => w.key.toString().contains('cart-order-')),
        findsNothing,
      );
      expect(api.opened, isEmpty);
    },
  );

  final cues = <ChatCue>[];
  setUp(() {
    cues.clear();
    ChatSounds.resetForTesting();
    ChatSounds.debugPlayer = (cue) async {
      cues.add(cue);
    };
  });
  tearDown(ChatSounds.resetForTesting);

  for (final phase in ['visible', 'interrupted', 'opening']) {
    testWidgets('a shop reply during a delayed read is $phase', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api();
      final gate = Completer<void>();
      if (phase == 'opening') api.holdRead = gate;
      await _open(t, api, auth: _Auth()..switchTo('first'));
      if (phase != 'opening') {
        api.holdRead = gate;
        api.events.add(null);
        await t.pump();
      }
      expect(api.holdRead, isNull);
      api.messages.add(_message('Ready tomorrow', 'business'));
      api.events.add(null);
      api.events.add(null);
      await t.pump();
      expect(cues, isEmpty);
      if (phase == 'interrupted') {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Ready tomorrow'), findsOneWidget);
      expect(cues, phase == 'visible' ? [ChatCue.incoming] : isEmpty);
    });
  }

  testWidgets(
    'a store reply just before our send receipt is still a new arrival',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api();
      await _open(t, api, auth: _Auth()..switchTo('first'));
      await t.enterText(find.byType(TextField), 'Size?');
      await t.pump();
      await t.tap(find.byTooltip('Send question'));
      await t.pump();
      expect(api.posts, hasLength(1));
      api.messages.add(_message('We have medium', 'business'));
      api.events.add(null);
      await t.pump();
      final mine = {
        ..._message('About Tee: Size?', 'user'),
        'createdAt': '2026-12-20T10:00:01Z',
      };
      api.messages.add(mine);
      api.sent.complete(_ok({'success': true, 'message': mine}));
      await t.pumpAndSettle();
      expect(find.text('We have medium'), findsOneWidget);
      expect(cues, [ChatCue.sent, ChatCue.incoming]);
      api.events.add(null);
      await t.pumpAndSettle();
      expect(cues, [ChatCue.sent, ChatCue.incoming]);
    },
  );

  testWidgets('only a new business reply while visible is audible', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Api();
    api.messages.add(_message('History', 'user'));
    await _open(t, api, auth: _Auth()..switchTo('first'));
    expect(cues, isEmpty);
    api.messages.add({
      ..._message('Older', 'business'),
      'id': 'b1',
      'createdAt': '2026-12-20T09:59:00Z',
    });
    api.events.add(null);
    await t.pumpAndSettle();
    expect(cues, isEmpty);
    api.messages.add({
      ..._message('Here now', 'business'),
      'id': 'b2',
      'createdAt': '2026-12-20T10:01:00Z',
    });
    api.events.add(null);
    await t.pumpAndSettle();
    expect(cues, [ChatCue.incoming]);
    api.events.add(null);
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    api.messages.add({
      ..._message('While away', 'business'),
      'id': 'b3',
      'createdAt': '2026-12-20T10:02:00Z',
    });
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('While away'), findsOneWidget);
    expect(cues, [ChatCue.incoming]);
  });

  testWidgets(
    'an account switch hides history and draft, and ignores an old send',
    (t) async {
      final auth = _Auth()..switchTo('first');
      final api = _Api();
      api.messages.add(_message('Old message', 'user'));
      await _open(t, api, auth: auth);
      expect(find.text('Old message'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Old draft');
      await t.pump();
      await t.tap(find.byTooltip('Send question'));
      await t.pump();
      expect(api.posts, hasLength(1));
      auth.switchTo('second');
      await t.pump();
      expect(find.text('Old message'), findsNothing);
      expect(find.text('Old draft'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(api.events.hasListener, isFalse);
      api.sent.complete(
        _ok({'success': true, 'message': _message('Delayed reply', 'user')}),
      );
      await t.pumpAndSettle();
      expect(cues, isEmpty);
      expect(find.text('Delayed reply'), findsNothing);
      expect(find.textContaining('Account changed'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'incoming support activity reloads this shop and preserves a draft',
    (t) async {
      final api = _Api();
      await _open(t, api);
      await t.enterText(find.byType(TextField), 'Which sizes?');
      api.messages.add(_message('We have two left', 'business'));
      api.events.add(null);
      await t.pumpAndSettle();
      expect(find.text('We have two left'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Which sizes?',
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(api.events.hasListener, isFalse);
    },
  );
  testWidgets(
    'a prompt only drafts and an explicit send waits for server text',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api();
      await _open(t, api, auth: _Auth()..switchTo('first'));
      await t.tap(find.text('Is this available for pickup?'));
      await t.pump();
      expect(api.posts, isEmpty);
      await t.enterText(find.byType(TextField), '  Size?  ');
      await t.pump();
      await t.tap(find.byTooltip('Send question'));
      await t.pump();
      await t.tap(find.byTooltip('Send question'));
      expect(api.posts, [
        {'businessId': 'internal', 'productId': 'p1', 'text': 'Size?'},
      ]);
      expect(find.text('You'), findsNothing);
      expect(cues, isEmpty);
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.waiting);
      api.sent.complete(
        _ok({'success': true, 'message': _message('About Tee: Size?', 'user')}),
      );
      await t.pumpAndSettle();
      expect(find.text('About Tee: Size?'), findsOneWidget);
      expect(cues, [ChatCue.sent]);
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.requested);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );
  testWidgets(
    'uncertain delivery locks resend until the customer checks the thread',
    (t) async {
      final api = _Api();
      await _open(t, api);
      await t.enterText(find.byType(TextField), 'Stock?');
      await t.pump();
      await t.tap(find.byTooltip('Send question'));
      api.sent.complete(_ok({'success': true}));
      await t.pumpAndSettle();
      expect(find.textContaining('Delivery unknown'), findsOneWidget);
      await t.tap(find.byTooltip('Send question'));
      expect(api.posts, hasLength(1));
      api.messages.add(_message('Yes, available', 'business'));
      await t.tap(find.byTooltip('Refresh messages'));
      await t.pumpAndSettle();
      expect(find.text('Yes, available'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Stock?',
      );
    },
  );
  testWidgets('ambiguous support history cannot start another thread', (
    t,
  ) async {
    await _open(t, _Api()..refusal = 409);
    expect(find.textContaining('older conversation'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
