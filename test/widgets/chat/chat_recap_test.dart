// The chat recap: real counts from what the phone has loaded, with a lower
// bound and a dash when the history is not all here, and never a made-up zero.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_recap.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

import '../../support/fixed_tier_support.dart';

int _n = 0;
ChatMessage _m(
  MessageKind kind, {
  DateTime? at,
  bool deleted = false,
  DateTime? expires,
}) {
  _n++;
  return ChatMessage(
    id: 'm$_n',
    localId: 'm$_n',
    senderId: '2',
    isMe: false,
    text: 'x',
    kind: kind,
    timestamp: at ?? DateTime(2026, 12, 1, 10).add(Duration(minutes: _n)),
    status: MessageStatus.read,
    isDeleted: deleted,
    expiresAt: expires,
  );
}

List<ChatMessage> _thread() => [
  _m(MessageKind.image),
  _m(MessageKind.video),
  _m(MessageKind.audio),
  _m(MessageKind.link),
  _m(MessageKind.text),
  _m(MessageKind.text),
  _m(MessageKind.image, deleted: true),
];

Widget _host(ChatRecap recap, {AzTier tier = AzTier.still}) => ProviderScope(
  overrides: [fixedTier(tier)],
  child: MaterialApp(
    home: Scaffold(
      body: Consumer(
        builder: (context, ref, _) => Stack(
          children: [
            Positioned.fill(
              child: ChatRecapPill(
                recap: recap,
                tone: ChatTone.of(ref.watch(themeProvider)),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ChatRecap.from', () {
    test(
      'complete history: exact counts, deleted messages left out, since set',
      () {
        final r = ChatRecap.from(_thread(), hasMore: false);
        expect([r.photos, r.voice, r.files, r.links], [2, 1, 0, 1]);
        expect(r.complete, isTrue);
        expect(
          r.since,
          DateTime(2026, 12, 1, 10).add(const Duration(minutes: _firstMinute)),
        );
        expect(r.loaded, 6);
        expect(r.label(r.files), '0');
      },
    );

    test('older messages still on the server: lower bounds and dashes', () {
      final r = ChatRecap.from(_thread(), hasMore: true);
      expect(r.label(r.photos), '2+');
      expect(r.label(r.files), '—');
      expect(r.since, isNull);
      expect(r.sinceLabel, '—');
    });

    test('expired messages are not counted', () {
      final r = ChatRecap.from([
        _m(MessageKind.image, expires: DateTime(2020)),
        _m(MessageKind.image),
      ], hasMore: false);
      expect(r.photos, 1);
    });

    test('a short thread is not worth a recap', () {
      expect(
        ChatRecap.from([_m(MessageKind.text)], hasMore: false).worthShowing,
        isFalse,
      );
      expect(ChatRecap.from(_thread(), hasMore: false).worthShowing, isTrue);
    });
  });

  group('pill', () {
    testWidgets('a short thread shows nothing', (tester) async {
      await tester.pumpWidget(
        _host(ChatRecap.from([_m(MessageKind.text)], hasMore: false)),
      );
      expect(find.byKey(const ValueKey('chat_recap_pill')), findsNothing);
    });

    testWidgets('opens to the counts and closes again', (tester) async {
      await tester.pumpWidget(_host(ChatRecap.from(_thread(), hasMore: false)));
      expect(find.byKey(const ValueKey('chat_recap_card')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('chat_recap_pill')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('chat_recap_card')), findsOneWidget);
      expect(find.text('2'), findsOneWidget); // photos
      expect(find.text('Photos'), findsOneWidget);
      expect(find.textContaining('Since 1 Dec 2026'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chat_recap_scrim')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('chat_recap_card')), findsNothing);
    });

    testWidgets('an incomplete history shows a bound and dashes, never 0', (
      tester,
    ) async {
      await tester.pumpWidget(_host(ChatRecap.from(_thread(), hasMore: true)));
      await tester.tap(find.byKey(const ValueKey('chat_recap_pill')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('2+'), findsOneWidget);
      expect(find.text('—'), findsOneWidget); // files: none loaded yet
      expect(find.text('Since —'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });

    Finder scaling() => find.descendant(
      of: find.byType(AnimatedSwitcher),
      matching: find.byType(ScaleTransition),
    );

    testWidgets('Still: it just appears', (tester) async {
      await tester.pumpWidget(_host(ChatRecap.from(_thread(), hasMore: false)));
      await tester.tap(find.byKey(const ValueKey('chat_recap_pill')));
      await tester.pump();
      expect(find.byKey(const ValueKey('chat_recap_card')), findsOneWidget);
      expect(scaling(), findsNothing);
    });

    testWidgets('Full: it springs open from the pill', (tester) async {
      await tester.pumpWidget(
        _host(ChatRecap.from(_thread(), hasMore: false), tier: AzTier.full),
      );
      await tester.tap(find.byKey(const ValueKey('chat_recap_pill')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaling(), findsWidgets);
    });
  });

  test('the demo thread with photos carries enough for a recap', () {
    final list = (DemoSeedData.friendMessages('103')['messages'] as List)
        .map(
          (j) => ChatMessage.fromJson(
            Map<String, dynamic>.from(j as Map),
            myUserId: '1',
          ),
        )
        .toList();
    final r = ChatRecap.from(list, hasMore: false);
    expect(r.worthShowing, isTrue);
    expect(r.photos, 2);
  });
}

const _firstMinute = 1;
