import 'dart:async';

import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fixed_tier_support.dart';

void main() {
  const field = ValueKey('friend-private-text');
  const retry = ValueKey('friend-private-retry');
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'keeps the draft on uncertain delivery and only retries the saved packet',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final attempts = <String>[];
      final result = Completer<bool>();
      var retries = 0;
      Future<void> render(bool pending) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [fixedTier(AzTier.still)],
            child: MaterialApp(
              home: Scaffold(
                body: PrivateTextBar(
                  focus: focus,
                  pending: pending,
                  send: (text) async {
                    attempts.add(text);
                    return result.future;
                  },
                  retry: () async {
                    retries++;
                    return true;
                  },
                  review: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render(false);
      final input = find.byKey(field);
      expect(
        tester.widget<TextField>(input).textCapitalization,
        TextCapitalization.sentences,
      );
      final draft = tester.widget<TextField>(input).controller!;
      expect(find.byKey(const ValueKey('chat_composer_sticker')), findsNothing);
      expect(find.byKey(const ValueKey('chat_composer_mic')), findsNothing);
      await tester.enterText(input, 'my text');
      await tester.pump();
      final send = tester
          .widget<AzamanSendButton>(find.byType(AzamanSendButton))
          .onSend;
      send();
      send();
      await tester.pump();
      expect(attempts, ['my text']);
      expect(draft.text, 'my text');
      expect(tester.widget<TextField>(input).readOnly, isTrue);
      result.complete(false);
      await tester.pumpAndSettle();
      expect(draft.text, 'my text');
      expect(find.byKey(retry), findsNothing);
      await render(true);
      expect(tester.widget<TextField>(input).readOnly, isTrue);
      await tester.tap(find.byKey(retry));
      await tester.pumpAndSettle();
      expect(attempts, ['my text']);
      expect(retries, 1);
      expect(draft.text, isEmpty);
    },
  );

  testWidgets(
    'approval is not delivery and a refused send keeps review available',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var reviewed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fixedTier(AzTier.still)],
          child: MaterialApp(
            home: Scaffold(
              body: PrivateTextBar(
                focus: focus,
                pending: false,
                send: (text) async => false,
                retry: () async => throw StateError('No pending delivery'),
                review: () => reviewed = true,
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byKey(field), 'unsent');
      await tester.pump();
      await tester.tap(find.byType(AzamanSendButton));
      await tester.pumpAndSettle();
      expect(find.byKey(retry), findsNothing);
      await tester.tap(find.byKey(const ValueKey('friend-private-check')));
      expect(reviewed, isTrue);
      expect(
        tester.widget<TextField>(find.byKey(field)).controller!.text,
        'unsent',
      );
    },
  );
}
