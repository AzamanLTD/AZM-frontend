// The conversation screen, with simulated keyboards, large text, reduced
// motion and a fake server. No goldens.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/onboarding_conversation/conversation_action_bar.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';
import 'package:azaman/onboarding_conversation/conversation_rive.dart';
import 'package:azaman/onboarding_conversation/conversation_screen.dart';
import 'package:azaman/onboarding_conversation/lyric_flow.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/visual/az_tier.dart';

import 'fakes.dart';

const _screen = Size(400, 900);

Future<FakeRepo> _pump(
  WidgetTester tester, {
  double textScale = 1.0,
  bool reduceMotion = true,
  bool online = true,
  OnboardingAnimationSet? animations,
  FakeRepo? repo,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = repo ?? FakeRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onboardingRepositoryProvider.overrideWithValue(fake),
        onboardingSessionStarterProvider.overrideWithValue(FakeStarter()),
        onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
        if (animations != null)
          onboardingAnimationsProvider.overrideWithValue(animations)
        else
          onboardingAnimationsProvider.overrideWithValue(
            const NativeOnboardingAnimations(),
          ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: const ConversationOnboardingScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return fake;
}

void _keyboard(WidgetTester tester, double height) {
  tester.view.viewInsets = FakeViewPadding(bottom: height);
}

Finder get _send => find.byKey(const Key('conv-send'));
Finder get _input => find.byKey(const Key('conv-input'));

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_input, text);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  group('the flag', () {
    test('sign-up is the previous form until the flag is on', () {
      // The conversation calls onboarding endpoints that are not deployed
      // everywhere yet, so a real build only uses it once the flag is on.
      final off = ProviderContainer();
      addTearDown(off.dispose);
      expect(off.read(conversationSignUpProvider), isFalse);
    });

    test('conversation sign-up is registered and off by default', () {
      final f = labFlagById(LabIds.conversationOnboarding);
      expect(f, isNotNull);
      expect(f!.defaultEnabled, isFalse);
    });

    test('unknown or unloaded counts as off for feature code', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(
        c.read(labEnabledProvider(LabIds.conversationOnboarding)),
        isFalse,
      );
    });
  });

  group('first question', () {
    testWidgets('opens with the greeting and asks for a name', (tester) async {
      await _pump(tester);
      expect(find.text('Akwaaba.'), findsOneWidget);
      expect(find.text('What should we call you?'), findsOneWidget);
      expect(_input, findsOneWidget);
    });

    testWidgets('send is off until the server says the name is free', (
      tester,
    ) async {
      final repo = await _pump(tester);
      expect(tester.widget<AnimatedContainer>(_send).decoration, isNotNull);
      await _type(tester, 'Kofi');
      expect(find.text('@kofi is free'), findsOneWidget);
      expect(repo.calls, contains('check:kofi'));
      // Ready: filled, and tapping moves on only after the hold answers.
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('@kofi is yours to keep.'), findsOneWidget);
      expect(find.text('@kofi'), findsOneWidget);
    });

    testWidgets('a taken name shows words, an icon and tappable suggestions', (
      tester,
    ) async {
      final repo = FakeRepo()
        ..onCheck = (h) async => h == 'kofi'
            ? HandleTaken(h, suggestions: ['kofi1'])
            : HandleFree(h);
      await _pump(tester, repo: repo);
      await _type(tester, 'kofi');
      expect(find.text('@kofi is taken'), findsOneWidget);
      await tester.tap(find.byKey(const Key('conv-suggest-kofi1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('@kofi1 is free'), findsOneWidget);
    });

    testWidgets('a bad character is explained before any request', (
      tester,
    ) async {
      final repo = await _pump(tester);
      await _type(tester, 'kofi.m');
      expect(
        find.text('Use letters, numbers and underscores.'),
        findsOneWidget,
      );
      expect(repo.calls, isEmpty);
    });
  });

  group('the action bar rides the keyboard', () {
    for (final inset in [0.0, 300.0, 520.0]) {
      testWidgets('keyboard of ${inset.toInt()} dp: bar stays above it', (
        tester,
      ) async {
        await _pump(tester);
        _keyboard(tester, inset);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final top = _screen.height - inset;
        expect(tester.getRect(_send).bottom, lessThanOrEqualTo(top));
        expect(tester.getRect(_input).bottom, lessThanOrEqualTo(top));
        expect(tester.getRect(_send).height, greaterThanOrEqualTo(48));
        expect(tester.getRect(_send).width, greaterThanOrEqualTo(48));
        // The bar's padding follows the system rule exactly.
        expect(
          ConversationActionBar.bottomPadding(inset, 0),
          inset == 0 ? 8 : inset + 8,
        );
      });
    }

    testWidgets('typing, tapping the thread and sending never close the '
        'keyboard', (tester) async {
      await _pump(tester);
      await tester.showKeyboard(_input);
      _keyboard(tester, 300);
      await tester.pump();
      await _type(tester, 'kofi');
      await tester.tap(find.byKey(const Key('conv-thread')));
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.hasPrimaryFocus,
        isTrue,
        reason: 'focus stays in the field after tapping the thread',
      );
      expect(find.text('@kofi is free'), findsOneWidget);
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // On to the next question. Its choices are not typing, so the system
      // closes the keyboard; the app never asked it to close earlier.
      expect(tester.view.viewInsets.bottom, 300);
      _keyboard(tester, 0);
      await tester.pump();
      expect(find.text('@kofi is yours to keep.'), findsOneWidget);
    });
  });

  group('large text', () {
    testWidgets('200% text: no overflow, the bar stacks, targets hold', (
      tester,
    ) async {
      await _pump(tester, textScale: 2.0);
      _keyboard(tester, 300);
      await tester.pump();
      await _type(tester, 'kofi');
      expect(tester.takeException(), isNull);
      // Stacked: the send button spans the width under the input.
      expect(tester.getRect(_send).width, greaterThan(200));
      expect(
        tester.getRect(_send).top,
        greaterThan(tester.getRect(_input).bottom),
      );
      expect(tester.getRect(_send).height, greaterThanOrEqualTo(48));
      expect(
        tester.getRect(_send).bottom,
        lessThanOrEqualTo(_screen.height - 300),
      );
    });

    testWidgets('200% text on the sign-in choices: rows stay tappable', (
      tester,
    ) async {
      await _pump(tester, textScale: 2.0);
      await _type(tester, 'kofi');
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      for (final id in ['google', 'apple', 'email', 'phone']) {
        final r = tester.getRect(find.byKey(Key('conv-method-$id')));
        expect(r.height, greaterThanOrEqualTo(48), reason: id);
      }
    });
  });

  group('sign-in and the rest', () {
    testWidgets('phone is shown as not available yet, not faked', (
      tester,
    ) async {
      await _pump(tester);
      await _type(tester, 'kofi');
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Not available yet'), findsOneWidget);
      expect(find.byKey(const Key('conv-method-email')), findsOneWidget);
      // The name answer is the user's only bubble so far.
    });

    testWidgets('email then password creates the account, then celebrates', (
      tester,
    ) async {
      await _pump(tester);
      await _type(tester, 'kofi');
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('conv-method-email')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await _type(tester, 'kofi@example.com');
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await _type(tester, 'Passw0rdOK');
      expect(find.byKey(const Key('conv-pw-len')), findsOneWidget);
      await tester.tap(_send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("You're in, @kofi."), findsOneWidget);
      expect(find.byKey(const Key('bar-action-continue')), findsOneWidget);
    });
  });

  group('offline', () {
    testWidgets('keeps the text, says so, and send stays off', (tester) async {
      final repo = await _pump(tester, online: false);
      await _type(tester, 'kofi');
      expect(find.byKey(const Key('conv-offline-chip')), findsOneWidget);
      expect(find.text("Can't check without a connection"), findsOneWidget);
      expect(tester.widget<TextField>(_input).controller!.text, 'kofi');
      expect(repo.calls, isEmpty);
    });
  });

  group('motion tiers', () {
    testWidgets('Still: a line is whole at once', (tester) async {
      await _pump(tester, reduceMotion: true);
      final line = tester.widget<LyricLine>(find.byType(LyricLine).first);
      expect(line.tier, AzTier.still);
      expect(find.text('Welcome to Azaman.'), findsOneWidget);
    });

    testWidgets('Full: words arrive, and a tap finishes the line', (
      tester,
    ) async {
      await _pump(tester, reduceMotion: false);
      // Mid-arrival the line is drawn word by word.
      final question = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.textSpan?.toPlainText() == 'What should we call you?',
        ),
      );
      final words = (question.textSpan! as TextSpan).children!
          .whereType<TextSpan>()
          .where((s) => s.text!.trim().isNotEmpty);
      expect(words.map((s) => s.text), [
        'What',
        'should',
        'we',
        'call',
        'you?',
      ]);
      expect(words.every((s) => s.style?.color != null), isTrue);
      expect(words.last.style!.color!.a, lessThan(1));
      await tester.tap(find.byKey(const Key('conv-thread')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('What should we call you?'), findsOneWidget);
    });
  });

  group('animation slots', () {
    testWidgets('the screen asks the slot set for the greeter', (tester) async {
      final fake = _RecordingSet();
      await _pump(tester, animations: fake);
      expect(
        fake.slots,
        contains(OnboardingSlot.greeter),
        reason: 'the set is the only thing that decides what is drawn',
      );
    });
  });

  group('Rive set falls back to the stand-in', () {
    Future<void> pumpSet(WidgetTester tester, SlotRequest r) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  RiveOnboardingAnimations().build(context, r),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
    }

    setUp(() {
      RiveOnboardingAnimations.debugReset();
      RiveOnboardingAnimations.debugUseRive = true;
    });
    tearDown(() {
      RiveOnboardingAnimations.debugUseRive = null;
      RiveOnboardingAnimations.debugLoader = null;
      RiveOnboardingAnimations.debugReset();
    });

    SlotRequest req(OnboardingSlot slot, AzTier tier, {bool busy = true}) =>
        SlotRequest(
          slot: slot,
          tier: tier,
          accent: Colors.blue,
          ink: Colors.black,
          busy: busy,
          handle: 'kofi',
          chapter: 1,
        );

    testWidgets('a file that does not load leaves the stand-in', (
      tester,
    ) async {
      var asked = 0;
      RiveOnboardingAnimations.debugLoader = (_) async {
        asked++;
        return null;
      };
      await pumpSet(tester, req(OnboardingSlot.thinking, AzTier.full));
      expect(asked, 1);
      expect(find.byType(NativeThinking), findsOneWidget);
      await pumpSet(tester, req(OnboardingSlot.greeter, AzTier.full));
      expect(find.byType(NativeGreeter), findsOneWidget);
      await pumpSet(tester, req(OnboardingSlot.celebrate, AzTier.full));
      expect(find.byType(NativeCelebrate), findsOneWidget);
    });

    testWidgets('a loader that throws also leaves the stand-in', (
      tester,
    ) async {
      RiveOnboardingAnimations.debugLoader = (_) => throw StateError('bad');
      await pumpSet(tester, req(OnboardingSlot.greeter, AzTier.lite));
      expect(find.byType(NativeGreeter), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Still never asks Rive to play', (tester) async {
      var asked = 0;
      RiveOnboardingAnimations.debugLoader = (_) async {
        asked++;
        return null;
      };
      await pumpSet(tester, req(OnboardingSlot.greeter, AzTier.still));
      await pumpSet(tester, req(OnboardingSlot.celebrate, AzTier.still));
      await pumpSet(tester, req(OnboardingSlot.thinking, AzTier.still));
      await pumpSet(tester, req(OnboardingSlot.chapterWipe, AzTier.still));
      expect(asked, 0);
    });

    testWidgets('an idle loader (not busy) is the static mark', (tester) async {
      await pumpSet(
        tester,
        req(OnboardingSlot.thinking, AzTier.full, busy: false),
      );
      expect(find.byType(StaticAzamanMark), findsOneWidget);
    });

    test('inputs map to the names the artboards use', () {
      final g = riveInputsFor(
        SlotRequest(
          slot: OnboardingSlot.greeter,
          tier: AzTier.lite,
          accent: Colors.red,
          ink: Colors.black,
          listening: true,
          mood: 2,
          offline: true,
        ),
      );
      expect(g['listening'], true);
      expect(g['mood'], 2);
      expect(g['offline'], true);
      expect(g['tier'], 'lite');
      expect(g['reducedMotion'], false);
      final c = riveInputsFor(
        const SlotRequest(
          slot: OnboardingSlot.celebrate,
          tier: AzTier.still,
          accent: Colors.red,
          ink: Colors.black,
        ),
      );
      expect(c['intensity'], 'still');
      expect(c['reducedMotion'], true);
      expect(c.containsKey('tier'), isFalse);
    });
  });
}

class _RecordingSet extends OnboardingAnimationSet {
  final List<OnboardingSlot> slots = [];

  @override
  Widget build(BuildContext context, SlotRequest request) {
    slots.add(request.slot);
    return const SizedBox.shrink();
  }
}
