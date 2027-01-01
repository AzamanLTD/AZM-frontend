// The chats of a business with its customers: who waits stands first, a
// colleague's answer carries their name, and a message counts as sent when the
// server has it, once.

import 'dart:async';

import 'package:azaman/business_chats/customer_chat_screen.dart';
import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_chats/customer_chats_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

final _now = DateTime(2026, 12, 25, 12);

class _Staff extends AuthProvider {
  void switchAccount() {
    user = User.fromJson({'id': 'other', 'username': 'other', 'role': 'USER'});
    notifyListeners();
  }

  @override
  User? user = User.fromJson({
    'id': 'staff',
    'username': 'staff',
    'role': 'USER',
  });
}

Json _line(
  String id,
  String text,
  DateTime at, {
  String? by,
  bool ours = false,
}) => {
  'id': id,
  'text': text,
  'createdAt': at.toUtc().toIso8601String(),
  'senderId': ours ? 'staff' : 'c1',
  'senderType': ours ? 'business' : 'user',
  'by': by,
};

class _Server extends BusinessServer {
  _Server({super.owner, super.rights});
  bool mayOffer = true;
  int? purchases = 4;
  bool wrongReceipt = false;
  bool wrongSelection = false;
  bool offline = false;
  Json? cart;
  final chats = <Json>[
    {
      'id': 'k1',
      'user': {'id': 'c1', 'name': 'Abena'},
      'lastMessagePreview': 'Is it\nopen?',
      'lastMessageTime': _now.toUtc().toIso8601String(),
      'unreadCount': 2,
    },
    {
      'id': 'k2',
      'user': {'id': 'c2', 'name': 'Kojo'},
      'lastMessagePreview': 'Thank you',
      'lastMessageTime': _now
          .subtract(const Duration(days: 2))
          .toUtc()
          .toIso8601String(),
      'unreadCount': 0,
    },
  ];

  List<Json> lines = [
    _line('m1', 'Hello', _now.subtract(const Duration(days: 1))),
    _line(
      'm2',
      'Good morning',
      _now.subtract(const Duration(hours: 3)),
      ours: true,
      by: 'Esi',
    ),
    _line('m3', 'Is it open?', _now.subtract(const Duration(hours: 1))),
  ];
  int status = 200;
  final asked = <Map<String, String>>[];

  @override
  String get kind => 'RETAIL';

  @override
  Answer read(String path, Map<String, String> query) {
    if (status != 200) {
      return (status, {'success': false, 'message': 'Not for you.'});
    }
    switch (path) {
      case '/direct-messages/cart-questions':
        if (offline) return (503, {'success': false});
        if (query['businessId'] != 'b1' || query['userId'] != 'c1') {
          return (403, {'success': false});
        }
        return (
          200,
          {
            'success': true,
            'canOffer': mayOffer,
            'completedPurchases': purchases,
            'carts': [if (cart != null) cart],
          },
        );
      case '/direct-messages/business-inbox':
        return (200, {'success': true, 'conversations': chats});
      case '/direct-messages/thread':
        asked.add(query);
        final before = query['before'];
        final limit = int.parse(query['limit']!);
        final all = [
          for (final l in lines)
            if (before == null ||
                DateTime.parse(
                  '${l['createdAt']}',
                ).isBefore(DateTime.parse(before)))
              l,
        ];
        final from = all.length > limit ? all.length - limit : 0;
        return (
          200,
          {'success': true, 'messages': all.sublist(from), 'more': from > 0},
        );
    }
    return (404, {'message': 'Not here'});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/direct-messages/cart-offer') {
      final saved = {
        ...cart!,
        'status': 'OFFERED',
        'offeredTotalGhs': body['offeredTotalGhs'],
      };
      if (!wrongReceipt && !wrongSelection) cart = saved;
      return (
        200,
        {
          'success': true,
          'cart': {
            ...saved,
            if (wrongReceipt) 'id': 'other',
            if (wrongSelection)
              'items': [
                {'name': 'Other'},
              ],
          },
        },
      );
    }
    final line = _line('s${said.length}', '${body['text']}', _now, ours: true);
    lines = [...lines, line];
    return (200, {'success': true, 'message': line});
  }
}

class _DelayedApi extends CustomerChatsApi {
  _DelayedApi(_Server server) : super(server.client, 'b1');

  Completer<void>? holdRead;
  Completer<void>? holdSend;
  Completer<void>? holdOffer;

  @override
  Future<Json> post(String path, [Json body = const {}, String? once]) async {
    final gate = holdOffer;
    holdOffer = null;
    final saved = await super.post(path, body, once);
    if (gate != null) await gate.future;
    return saved;
  }

  @override
  Future<ChatLine> send(String customer, String text, String localId) async {
    final gate = holdSend;
    holdSend = null;
    final line = await super.send(customer, text, localId);
    if (gate != null) await gate.future;
    return line;
  }

  @override
  Future<ChatPart> lines(String customer, {DateTime? before}) async {
    final gate = holdRead;
    holdRead = null;
    final part = await super.lines(customer, before: before);
    if (gate != null) await gate.future;
    return part;
  }
}

late StreamController<void> _signals;

Future<void> _open(
  WidgetTester tester,
  _Server server,
  Widget page, {
  _DelayedApi? delayed,
  _Staff? staff,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  _signals = StreamController<void>.broadcast();
  addTearDown(_signals.close);
  await showPage(
    tester,
    server,
    page,
    text: text,
    size: size,
    more: [
      authProvider.overrideWith((_) => staff ?? _Staff()),
      if (delayed != null)
        customerChatsApiProvider('b1').overrideWith((ref) => delayed),
      azClockProvider.overrideWithValue(() => _now),
      customerChatSignalsProvider.overrideWithValue(_signals.stream),
    ],
  );
}

const _chat = CustomerChatScreen(businessId: 'b1', customerId: 'c1');

void main() {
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
    testWidgets('a customer reply during a delayed read is $phase', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final server = _Server();
      final api = _DelayedApi(server);
      final gate = Completer<void>();
      if (phase == 'opening') api.holdRead = gate;
      await _open(tester, server, _chat, delayed: api);
      if (phase != 'opening') {
        api.holdRead = gate;
        _signals.add(null);
        await settle(tester);
      }
      expect(api.holdRead, isNull);
      server.lines.add(_line('new', 'Can I collect now?', _now));
      _signals.add(null);
      _signals.add(null);
      await tester.pump();
      expect(cues, isEmpty);
      if (phase == 'interrupted') {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      gate.complete();
      await settle(tester);
      expect(find.text('Can I collect now?'), findsOneWidget);
      expect(cues, phase == 'visible' ? [ChatCue.incoming] : isEmpty);
    });
  }

  testWidgets(
    'staff hear the customer once, never a colleague or a covered conversation',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final server = _Server();
      await _open(tester, server, _chat);
      expect(cues, isEmpty);
      server.lines.add(
        _line('colleague', 'I am here', _now, ours: true, by: 'Esi'),
      );
      _signals.add(null);
      await settle(tester);
      expect(cues, isEmpty);
      server.lines.add(
        _line('reply', 'Thank you', _now.add(const Duration(seconds: 1))),
      );
      _signals.add(null);
      await settle(tester);
      expect(cues, [ChatCue.incoming]);
      final nav = Navigator.of(tester.element(find.byType(CustomerChatScreen)));
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())),
      );
      await tester.pumpAndSettle();
      server.lines.add(
        _line('covered', 'One more', _now.add(const Duration(seconds: 2))),
      );
      _signals.add(null);
      await settle(tester);
      nav.pop();
      await tester.pumpAndSettle();
      expect(cues, [ChatCue.incoming]);
    },
  );

  Future<_Server> openCart(
    WidgetTester tester, {
    bool grant = true,
    bool wrong = false,
    _Staff? staff,
    Completer<void>? holdOffer,
  }) async {
    final server = _Server()
      ..mayOffer = grant
      ..wrongReceipt = wrong
      ..cart = {
        'id': 'cart1',
        'messageId': 'm3',
        'totalGhs': '490.00',
        'status': 'OPEN',
        'expiresAt': _now.add(const Duration(hours: 2)).toIso8601String(),
        'items': [
          {
            'name': 'Cotton shirt',
            'variants': {'Size': 'XL'},
            'quantity': 2,
            'unitGhs': '250.00',
          },
        ],
      };
    await _open(
      tester,
      server,
      _chat,
      staff: staff,
      delayed: holdOffer == null
          ? null
          : (_DelayedApi(server)..holdOffer = holdOffer),
    );
    await tapKey(tester, 'review-cart-m3');
    expect(find.textContaining('2 × Cotton shirt · XL'), findsOneWidget);
    expect(find.textContaining('Delivery is separate'), findsOneWidget);
    return server;
  }

  testWidgets(
    'a pending offer cannot display or refresh a cart across accounts',
    (tester) async {
      final staff = _Staff();
      final gate = Completer<void>();
      final server = await openCart(tester, staff: staff, holdOffer: gate);
      await typeIn(tester, 'cart-offer-total', '450');
      await tapKey(tester, 'send-cart-offer');
      expect(server.said, hasLength(1));
      expect(find.textContaining('Offer sent'), findsNothing);
      staff.switchAccount();
      await settle(tester);
      expect(byKey('cart-offer-total'), findsNothing);
      expect(find.textContaining('2 × Cotton shirt'), findsNothing);
      expect(find.textContaining('Completed purchases'), findsNothing);
      gate.complete();
      await settle(tester);
      expect(find.textContaining('Offer sent'), findsNothing);
      expect(byKey('send-cart-offer'), findsNothing);
      expect(find.text('Close'), findsOneWidget);
      expect(server.said, hasLength(1));
    },
  );

  testWidgets('the cart sheet hides customer details on access denial', (
    tester,
  ) async {
    final server = await openCart(tester);
    server.status = 403;
    _signals.add(null);
    await settle(tester);
    expect(byKey('cart-offer-total'), findsNothing);
    expect(find.textContaining('2 × Cotton shirt'), findsNothing);
    expect(find.textContaining('Completed purchases'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets(
    'a reviewed cart can receive one lower price with the same customer and store',
    (tester) async {
      final server = await openCart(tester);
      expect(find.text('Completed purchases here · 4'), findsOneWidget);
      for (final value in ['0', '490', '500', '4e2', '450.001']) {
        await typeIn(tester, 'cart-offer-total', value);
        await tapKey(tester, 'send-cart-offer');
        expect(server.said, isEmpty);
      }
      await typeIn(tester, 'cart-offer-total', '450');
      await tapKey(tester, 'send-cart-offer');
      expect(server.said.single.body, {
        'businessId': 'b1',
        'userId': 'c1',
        'cartId': 'cart1',
        'offeredTotalGhs': '450.00',
      });
      expect(find.textContaining('Offer sent'), findsOneWidget);
      expect(byKey('send-cart-offer'), findsNothing);
    },
  );
  testWidgets(
    'a cart reader sees the items without history or a price control',
    (tester) async {
      await openCart(tester, grant: false);
      expect(find.textContaining('Completed purchases here'), findsNothing);
      expect(byKey('cart-offer-total'), findsNothing);
    },
  );
  testWidgets('a receipt for another cart cannot confirm this one', (
    tester,
  ) async {
    await openCart(tester, wrong: true);
    await typeIn(tester, 'cart-offer-total', '450.30');
    await tapKey(tester, 'send-cart-offer');
    expect(find.textContaining('could not be confirmed'), findsOneWidget);
    expect(find.textContaining('Offer sent'), findsNothing);
  });

  testWidgets(
    'same cart ID with a different selection never confirms an offer',
    (tester) async {
      final server = await openCart(tester);
      server.wrongSelection = true;
      await typeIn(tester, 'cart-offer-total', '450');
      await tapKey(tester, 'send-cart-offer');
      expect(find.textContaining('could not be confirmed'), findsOneWidget);
      expect(find.textContaining('Offer sent'), findsNothing);
      expect(server.said, hasLength(1));
    },
  );

  for (final outcome in [
    'open',
    'saved',
    'changed',
    'revoked',
    'expired',
    'offline',
  ]) {
    testWidgets('check an uncertain offer without resending it: $outcome', (
      tester,
    ) async {
      final server = await openCart(tester, wrong: true);
      await typeIn(tester, 'cart-offer-total', '450');
      await tapKey(tester, 'send-cart-offer');
      expect(byKey('send-cart-offer'), findsNothing);
      if (outcome == 'offline') {
        server.offline = true;
        await tapKey(tester, 'check-cart-offer');
        expect(byKey('send-cart-offer'), findsNothing);
        expect(server.said, hasLength(1));
        server.offline = false;
      } else if (outcome == 'expired') {
        server.cart!['expiresAt'] = _now
            .subtract(const Duration(seconds: 1))
            .toIso8601String();
      } else if (outcome == 'saved') {
        server.cart!.addAll({'status': 'OFFERED', 'offeredTotalGhs': '450.00'});
      } else if (outcome == 'changed') {
        (server.cart!['items'] as List).first['productId'] = 'another';
      } else if (outcome == 'revoked') {
        server.mayOffer = false;
      }
      await tapKey(tester, 'check-cart-offer');
      expect(server.said, hasLength(1));
      if (outcome == 'open' || outcome == 'offline') {
        expect(byKey('cart-offer-total'), findsOneWidget);
        await tapKey(tester, 'send-cart-offer');
        expect(server.said, hasLength(1));
        server.wrongReceipt = false;
        await typeIn(tester, 'cart-offer-total', '440');
        await tapKey(tester, 'send-cart-offer');
        expect(server.said.last.body['offeredTotalGhs'], '440.00');
        expect(server.said, hasLength(2));
      } else {
        expect(byKey('send-cart-offer'), findsNothing);
        if (outcome == 'saved') {
          expect(find.textContaining('Offer sent'), findsOneWidget);
        }
        if (outcome == 'changed') {
          expect(find.textContaining('cart changed'), findsOneWidget);
        }
        if (outcome == 'expired') {
          expect(find.text('Cart expired'), findsOneWidget);
        }
      }
    });
  }

  testWidgets('a rejected inbox refresh never reveals stale rows', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, const CustomerChatsScreen(businessId: 'b1'));
    expect(byKey('chat-c1'), findsOneWidget);
    server.status = 403;
    _signals.add(null);
    await settle(tester);
    expect(byKey('chat-c1'), findsNothing);
    expect(find.text('Is it open?'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
    server.status = 200;
    server.chats.removeAt(0);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(byKey('chat-c1'), findsNothing);
    expect(byKey('chat-c2'), findsOneWidget);
  });

  testWidgets('a previous account cannot reopen the customer list', (
    tester,
  ) async {
    final staff = _Staff();
    await _open(
      tester,
      _Server(),
      const CustomerChatsScreen(businessId: 'b1'),
      staff: staff,
    );
    expect(byKey('chat-c1'), findsOneWidget);
    staff.switchAccount();
    _signals.add(null);
    await settle(tester);
    expect(byKey('chat-c1'), findsNothing);
    expect(find.text('Reopen customer chats from Work.'), findsOneWidget);
  });

  testWidgets('who waits stands first, and one answer settles it', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, const CustomerChatsScreen(businessId: 'b1'));
    expect(find.text('Waiting for an answer'), findsOneWidget);
    expect(find.text('Is it open?'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(
      tester.getTopLeft(byKey('chat-c1')).dy,
      lessThan(tester.getTopLeft(byKey('chat-c2')).dy),
    );

    // A colleague answered; the signal says look again.
    server.chats[0]['unreadCount'] = 0;
    _signals.add(null);
    await settle(tester);
    expect(find.text('Waiting for an answer'), findsNothing);
    expect(find.text('All answered'), findsOneWidget);
  });

  testWidgets('a notice opens its chat on top of the list', (tester) async {
    await _open(
      tester,
      _Server(),
      const CustomerChatsScreen(businessId: 'b1', customerId: 'c1'),
    );
    expect(find.byType(CustomerChatScreen), findsOneWidget);
    final seam = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
    expect(seam, findsOneWidget);
    expect(
      tester.getTopLeft(seam).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(byKey('chat-back')).dy),
    );
    expect(
      tester.getBottomLeft(seam).dy,
      lessThan(tester.getTopLeft(byKey('chat-text')).dy),
    );
    await tapKey(tester, 'chat-back');
    expect(find.byType(CustomerChatScreen), findsNothing);
    expect(byKey('chat-c1'), findsOneWidget);
  });

  testWidgets('a colleague’s answer is ours and says who', (tester) async {
    await _open(tester, _Server(), _chat);
    expect(find.text('Esi'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Good morning')).dx,
      greaterThan(tester.getCenter(find.text('Is it open?')).dx),
    );
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('sent when the server has it; a retry is the same message', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final server = _Server()..refuse = (500, 'OOPS', 'Try later.');
    await _open(tester, server, _chat);
    await typeIn(tester, 'chat-text', '  Yes, until eight ');
    await tapKey(tester, 'chat-send');
    expect(find.textContaining('Not sent.'), findsOneWidget);
    final first = server.last.body;
    expect(first['text'], 'Yes, until eight');
    expect(first['businessId'], 'b1');
    expect(first['userId'], 'c1');

    await tester.tap(find.text('Yes, until eight'));
    await settle(tester);
    expect(server.said, hasLength(2));
    expect(server.last.body['localId'], first['localId']);
    expect(find.textContaining('Not sent.'), findsNothing);
    expect(find.text('Yes, until eight'), findsOneWidget);
    expect(cues, isEmpty);

    // Another one is another message.
    await typeIn(tester, 'chat-text', 'Come in');
    await tapKey(tester, 'chat-send');
    expect(server.last.body['localId'], isNot(first['localId']));
    expect(find.text('Come in'), findsOneWidget);
    expect(cues, [ChatCue.sent]);
  });

  for (final phase in ['visible', 'interrupted', 'revoked']) {
    testWidgets('history beats the merchant send receipt while $phase', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final server = _Server();
      final gate = Completer<void>();
      final api = _DelayedApi(server)..holdSend = gate;
      await _open(tester, server, _chat, delayed: api);
      await typeIn(tester, 'chat-text', 'Ready for pickup');
      await tapKey(tester, 'chat-send');
      expect(api.holdSend, isNull);
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.waiting);
      expect(server.lines.last['text'], 'Ready for pickup');
      _signals.add(null);
      await settle(tester);
      expect(server.asked, hasLength(2));
      expect(cues, isEmpty);
      if (phase == 'interrupted') {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      if (phase == 'revoked') {
        server.status = 403;
        _signals.add(null);
        await settle(tester);
        expect(byKey('chat-text'), findsNothing);
      }
      gate.complete();
      await settle(tester);
      expect(server.said, hasLength(1));
      expect(cues, phase == 'visible' ? [ChatCue.sent] : isEmpty);
      expect(ChatSounds.lastOutcome(ChatCue.sent), switch (phase) {
        'visible' => CueOutcome.requested,
        'interrupted' => CueOutcome.quietChat,
        _ => CueOutcome.unconfirmed,
      });
      if (phase == 'revoked') {
        expect(byKey('chat-text'), findsNothing);
        expect(find.text('Ready for pickup'), findsNothing);
      } else {
        expect(find.text('Ready for pickup'), findsOneWidget);
        _signals.add(null);
        await settle(tester);
        expect(cues, phase == 'visible' ? [ChatCue.sent] : isEmpty);
      }
    });
  }

  testWidgets('nothing empty is sent', (tester) async {
    final server = _Server();
    await _open(tester, server, _chat);
    await typeIn(tester, 'chat-text', '   ');
    await tapKey(tester, 'chat-send');
    expect(server.said, isEmpty);
  });

  testWidgets('a long chat reads older parts as somebody scrolls', (
    tester,
  ) async {
    final server = _Server()
      ..lines = [
        for (var i = 0; i < 90; i++)
          _line('m$i', 'Line $i', _now.subtract(Duration(minutes: 90 - i))),
      ];
    await _open(tester, server, _chat);
    expect(find.text('Line 89'), findsOneWidget);
    expect(server.asked, hasLength(1));
    for (var i = 0; i < 14; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await settle(tester);
    }
    expect(find.text('Line 0'), findsOneWidget);
    // Two older parts, each asked for once.
    expect(server.asked.where((q) => q['before'] != null), hasLength(2));

    // What comes in later joins what is there.
    server.lines = [...server.lines, _line('new', 'One more', _now)];
    _signals.add(null);
    await settle(tester);
    expect(find.text('Line 0'), findsOneWidget);
  });

  testWidgets('somebody who may no longer read it keeps nothing of it', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, _chat);
    expect(find.text('Is it open?'), findsOneWidget);
    server.status = 403;
    _signals.add(null);
    await settle(tester);
    expect(find.text('Is it open?'), findsNothing);
    expect(byKey('chat-text'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
  });

  testWidgets('changing account retires the writer and a pending refresh', (
    tester,
  ) async {
    final staff = _Staff();
    final server = _Server();
    final api = _DelayedApi(server);
    await _open(tester, server, _chat, delayed: api, staff: staff);
    await typeIn(tester, 'chat-text', 'Private draft');
    final gate = Completer<void>();
    api.holdRead = gate;
    _signals.add(null);
    await settle(tester);
    expect(api.holdRead, isNull);
    staff.switchAccount();
    await settle(tester);
    expect(find.text('Private draft'), findsNothing);
    expect(find.text('Is it open?'), findsNothing);
    expect(find.text('Abena'), findsNothing);
    expect(byKey('chat-text'), findsNothing);
    gate.complete();
    _signals.add(null);
    await settle(tester);
    expect(server.asked, hasLength(2));
    expect(find.text('Hello'), findsNothing);
    expect(find.text('Reopen this chat from Work.'), findsOneWidget);
    expect(cues, isEmpty);
  });

  testWidgets('a permission change ends a delayed read and clears drafts', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final rights = ['customers.messages'];
    final server = _Server(owner: false, rights: rights);
    final api = _DelayedApi(server);
    await _open(tester, server, _chat, delayed: api);
    await typeIn(tester, 'chat-text', 'Never carry this over');
    final gate = Completer<void>();
    api.holdRead = gate;
    _signals.add(null);
    await settle(tester);
    expect(api.holdRead, isNull);
    rights.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Is it open?'), findsNothing);
    expect(byKey('chat-text'), findsNothing);
    rights.add('customers.messages');
    server.lines = [_line('new', 'Fresh', _now)];
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Fresh'), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.text('Is it open?'), findsNothing);
    expect(find.text('Never carry this over'), findsNothing);
    expect(find.text('Fresh'), findsOneWidget);
    expect(cues, isEmpty);
  });

  for (final code in [403, 404]) {
    testWidgets(
      'a refused send removes staff text and pending drafts ($code)',
      (tester) async {
        final server = _Server()..refuse = (500, 'OOPS', 'Try later.');
        await _open(tester, server, _chat);
        await typeIn(tester, 'chat-text', 'Failed earlier');
        await tapKey(tester, 'chat-send');
        expect(find.textContaining('Not sent.'), findsOneWidget);
        server.refuse = (code, 'DENIED', 'No access.');
        await typeIn(tester, 'chat-text', 'Rejected');
        await tapKey(tester, 'chat-send');
        expect(find.text('Is it open?'), findsNothing);
        expect(find.text('Abena'), findsNothing);
        expect(byKey('chat-text'), findsNothing);
        await tester.tap(find.text('Try again'));
        await settle(tester);
        expect(find.text('Is it open?'), findsOneWidget);
        expect(find.text('Failed earlier'), findsNothing);
        expect(find.text('Rejected'), findsNothing);
        expect(server.said, hasLength(2));
      },
    );
  }

  testWidgets('an older page denial clears the visible customer conversation', (
    tester,
  ) async {
    final server = _Server()
      ..lines = [
        for (var i = 0; i < 90; i++)
          _line('m$i', 'Line $i', _now.subtract(Duration(minutes: 90 - i))),
      ];
    await _open(tester, server, _chat);
    expect(find.text('Line 89'), findsOneWidget);
    server.status = 403;
    for (var i = 0; i < 10 && byKey('chat-text').evaluate().isNotEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await settle(tester);
    }
    expect(byKey('chat-text'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await _open(
      tester,
      _Server(),
      const CustomerChatsScreen(businessId: 'b1'),
      text: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'chat-c1');
    expect(tester.takeException(), isNull);
  });
}
