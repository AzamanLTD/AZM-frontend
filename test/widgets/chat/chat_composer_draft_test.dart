import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fixed_tier_support.dart';

Widget _host({
  TextEditingController? controller,
  FocusNode? focus,
  ValueChanged<bool>? typing,
  ValueChanged<String>? send,
  ValueChanged<String>? sticker,
  AzTier tier = AzTier.still,
  bool reduce = false,
}) => ProviderScope(
  overrides: [fixedTier(tier)],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: child!,
    ),
    home: Scaffold(
      body: Center(
        child: PremiumChatInput(
          controller: controller,
          focusNode: focus,
          onSendText: send ?? (_) {},
          onSendSticker: sticker,
          onSendFile: (_) {},
          onTypingChanged: typing ?? (_) {},
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a pending press and guidance cannot follow a different chat', (
    tester,
  ) async {
    final first = TextEditingController();
    final second = TextEditingController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(_host(controller: first));
    final button = find.byKey(const ValueKey('chat_composer_mic'));
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Hold to record'), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pumpWidget(_host(controller: second));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pump();
    expect(find.text('Hold to record'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  for (final tier in AzTier.values) {
    testWidgets('empty tap teaches holding without recording in $tier', (
      tester,
    ) async {
      await tester.pumpWidget(_host(tier: tier));
      final button = find.byKey(const ValueKey('chat_composer_mic'));
      final hint = find.text('Hold to record');
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(hint, findsOneWidget);
      expect(
        tester.getBottomRight(hint).dy,
        lessThan(tester.getTopLeft(button).dy),
      );
      final motion = tester.widget<AnimatedScale>(
        find.byKey(const ValueKey('voice_logo_motion')),
      );
      expect(motion.scale, tier == AzTier.still ? 1 : lessThan(1));
      await tester.pump(const Duration(seconds: 2));
      expect(hint, findsNothing);
      await tester.tap(button);
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      expect(hint, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'the arches follow meaningful text and submit before the next animation frame',
    (tester) async {
      final sent = <String>[];
      final draft = TextEditingController();
      addTearDown(draft.dispose);
      await tester.pumpWidget(
        _host(controller: draft, tier: AzTier.full, send: sent.add),
      );
      final button = find.byKey(const ValueKey('chat_composer_send'));
      bool ready() => tester.widget<AzamanSendButton>(button).ready;
      expect(ready(), isFalse);
      expect(
        tester.widget<TextField>(find.byType(TextField)).textCapitalization,
        TextCapitalization.sentences,
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(ready(), isFalse);
      draft.text = '   ';
      await tester.pump();
      expect(ready(), isFalse);
      draft.text = 'First';
      await tester.pump();
      expect(ready(), isTrue);
      await tester.tap(button);
      expect(sent, ['First']);
      expect(draft.text, isEmpty);
      await tester.pump();
      expect(ready(), isFalse);
      draft.text = 'Next';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tap(button);
      expect(sent, ['First', 'Next']);
      await tester.pumpAndSettle();
      expect(ready(), isFalse);
      expect(sent, hasLength(2));
    },
  );

  testWidgets('a restored draft is sendable without broadcasting typing', (
    tester,
  ) async {
    final draft = TextEditingController(text: '  Saved draft  ');
    addTearDown(draft.dispose);
    final typing = <bool>[];
    final sent = <String>[];
    await tester.pumpWidget(
      _host(controller: draft, typing: typing.add, send: sent.add),
    );
    expect(typing, isEmpty);
    tester.widget<AzamanSendButton>(find.byType(AzamanSendButton)).onSend();
    await tester.pump();
    expect(sent, ['Saved draft']);
    expect(draft.text, isEmpty);
    expect(typing, [false]);
    expect(find.byKey(const ValueKey('chat_composer_mic')), findsOneWidget);
  });

  testWidgets('caret moves do not restart typing and send stops it once', (
    tester,
  ) async {
    final draft = TextEditingController();
    addTearDown(draft.dispose);
    final events = <bool>[];
    await tester.pumpWidget(_host(controller: draft, typing: events.add));
    draft.text = 'Hello';
    await tester.pump(const Duration(seconds: 2));
    draft.selection = const TextSelection.collapsed(offset: 1);
    expect(events, [true]);
    await tester.pump(const Duration(seconds: 1));
    expect(events, [true, false]);
    draft.text = 'Hello!';
    tester.widget<AzamanSendButton>(find.byType(AzamanSendButton)).onSend();
    await tester.pump(const Duration(seconds: 4));
    expect(events, [true, false, true, false]);
  });

  testWidgets(
    'replacing a draft detaches old listeners and respects ownership',
    (tester) async {
      final first = TextEditingController();
      final second = TextEditingController(text: 'Second draft');
      final focus = FocusNode();
      final nextFocus = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(focus.dispose);
      addTearDown(nextFocus.dispose);
      final oldEvents = <bool>[];
      final newEvents = <bool>[];
      await tester.pumpWidget(_host());
      TextField field() => tester.widget<TextField>(find.byType(TextField));
      final internal = field();
      await tester.pumpWidget(
        _host(controller: first, focus: focus, typing: oldEvents.add),
      );
      expect(() => internal.controller!.addListener(() {}), throwsFlutterError);
      expect(() => internal.focusNode!.addListener(() {}), throwsFlutterError);
      first.text = 'First';
      await tester.pumpWidget(
        _host(controller: second, focus: nextFocus, typing: newEvents.add),
      );
      expect(field().controller, same(second));
      expect(field().focusNode, same(nextFocus));
      expect(find.byType(AzamanSendButton), findsOneWidget);
      first.clear();
      await tester.pump(const Duration(seconds: 4));
      expect(oldEvents, [true, false]);
      expect(newEvents, isEmpty);
      second.clear();
      await tester.pump();
      expect(newEvents, [false]);
      await tester.pumpWidget(_host());
      expect(field().controller, isNot(same(second)));
      expect(field().focusNode, isNot(same(nextFocus)));
      second.text = 'Still usable';
      focus.addListener(() {});
      nextFocus.addListener(() {});
      expect(newEvents, [false]);
    },
  );

  for (final (tier, reduce, milliseconds) in [
    (AzTier.full, false, 180),
    (AzTier.lite, false, 120),
    (AzTier.still, false, 0),
    (AzTier.full, true, 0),
  ]) {
    testWidgets('composer switch uses $tier with reduced motion $reduce', (
      tester,
    ) async {
      await tester.pumpWidget(_host(tier: tier, reduce: reduce));
      final switcher = tester.widget<AnimatedSwitcher>(
        find.byKey(const ValueKey('chat_composer_switch')),
      );
      expect(switcher.duration, Duration(milliseconds: milliseconds));
      const child = SizedBox();
      final transition = switcher.transitionBuilder(
        child,
        kAlwaysCompleteAnimation,
      );
      if (milliseconds == 0) {
        expect(transition, same(child));
      } else if (tier == AzTier.full) {
        expect(transition, isA<ScaleTransition>());
      } else {
        expect(transition, isA<FadeTransition>());
      }
    });
  }

  testWidgets('a pending sticker cannot be delivered to a replacement draft', (
    tester,
  ) async {
    final first = TextEditingController();
    final second = TextEditingController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final sent = <String>[];
    await tester.pumpWidget(_host(controller: first, sticker: sent.add));
    await tester.tap(find.byTooltip('Stickers'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final sheet = find.byType(StickerSheet);
    await tester.pumpWidget(_host(controller: second, sticker: sent.add));
    tester.widget<StickerSheet>(sheet).onStickerSelected('selected', true);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent, isEmpty);
  });
}
