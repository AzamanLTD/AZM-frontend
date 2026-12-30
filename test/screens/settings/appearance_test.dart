// Appearance: every control really changes what it names, says what is true
// now, and is still there after a restart.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/launcher_habits.dart';
import 'package:azaman/providers/movement_choice.dart';
import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/text_size_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/visual/az_tier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AzSensory.apply(const SensoryPreferences());
  });
  tearDown(() => AzSensory.apply(const SensoryPreferences()));

  Future<ThemeProvider> loadedTheme() async {
    final p = ThemeProvider();
    for (var i = 0; i < 100 && !p.isLoaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return p;
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    ThemeProvider? theme,
    double phoneText = 1,
    bool phoneStill = false,
  }) async {
    tester.view
      ..physicalSize = const Size(390 * 2, 1500 * 2)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final p = theme ?? (await tester.runAsync(loadedTheme))!;
    final container = ProviderContainer(
      overrides: [themeProvider.overrideWith((ref) => p)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 1500),
            textScaler: TextScaler.linear(phoneText),
            disableAnimations: phoneStill,
          ),
          child: MaterialApp(
            builder: (context, child) => AzTextSizeScope(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: phoneStill,
                  textScaler: container.read(textSizeProvider) == null
                      ? TextScaler.linear(phoneText)
                      : null,
                ),
                child: child!,
              ),
            ),
            home: const AppearanceScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    return container;
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  bool chosen(WidgetTester tester, String label) => tester
      .getSemantics(find.text(label).first)
      .getSemanticsData()
      .flagsCollection
      .isChecked
      .toString()
      .contains('isTrue');

  group('light, dark, match phone', () {
    testWidgets('picking one applies and keeps it', (tester) async {
      final handle = tester.ensureSemantics();
      final p = (await tester.runAsync(loadedTheme))!;
      await open(tester, theme: p);
      expect(chosen(tester, 'Light'), isTrue);

      await tap(tester, find.text('Dark'));
      expect(p.currentTheme, AzamanTheme.dark);
      expect(chosen(tester, 'Dark'), isTrue);
      expect(chosen(tester, 'Light'), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('azaman_theme'), AzamanTheme.dark.index);
      handle.dispose();
    });

    testWidgets('match phone follows the phone as it changes', (tester) async {
      final phone = tester.platformDispatcher;
      phone.platformBrightnessTestValue = Brightness.dark;
      addTearDown(phone.clearPlatformBrightnessTestValue);
      final p = (await tester.runAsync(loadedTheme))!;
      await open(tester, theme: p);
      expect(p.currentTheme, AzamanTheme.light);

      await tap(tester, find.text('Match phone'));
      expect(p.matchesPhone, isTrue);
      expect(p.currentTheme, AzamanTheme.dark);

      phone.platformBrightnessTestValue = Brightness.light;
      await tester.pump();
      expect(p.currentTheme, AzamanTheme.light);

      // It is still following after a restart.
      phone.platformBrightnessTestValue = Brightness.dark;
      final again = (await tester.runAsync(loadedTheme))!;
      expect(again.matchesPhone, isTrue);
      expect(again.currentTheme, AzamanTheme.dark);
      again.dispose();

      // Picking one by hand stops following.
      await tap(tester, find.text('Light'));
      expect(p.matchesPhone, isFalse);
      phone.platformBrightnessTestValue = Brightness.light;
      phone.platformBrightnessTestValue = Brightness.dark;
      await tester.pump();
      expect(p.currentTheme, AzamanTheme.light);
    });
  });

  testWidgets('a card colour paints the app and is named', (tester) async {
    final p = (await tester.runAsync(loadedTheme))!;
    await open(tester, theme: p);
    for (final card in BalanceCardVariant.values) {
      expect(find.byKey(ValueKey('card-colour-${card.name}')), findsOneWidget);
    }
    await tap(tester, find.byKey(const ValueKey('card-colour-plum')));
    expect(p.cardVariant, BalanceCardVariant.plum);
    expect(find.text('Plum'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kBalanceCardVariantPrefKey), 'azaplum');
  });

  group('how much moves', () {
    test('what was stored before reads as the choice it amounted to', () {
      AzTierOverride of(AzTierOverride level, bool? reduce, bool solid) =>
          movementOf(level: level, reduceMotion: reduce, solidBars: solid);
      const auto = AzTierOverride.auto;
      expect(of(auto, null, false), AzTierOverride.auto);
      expect(of(auto, true, false), AzTierOverride.still);
      expect(of(auto, false, false), AzTierOverride.full);
      expect(of(auto, null, true), AzTierOverride.lite);
      expect(of(AzTierOverride.lite, null, false), AzTierOverride.lite);
      expect(of(AzTierOverride.still, null, true), AzTierOverride.still);
    });

    testWidgets('each choice sets all three stores', (tester) async {
      final container = await open(tester);
      expect(find.text('All movement and effects.'), findsOneWidget);

      (AzTierOverride, bool?, bool) stored() => (
        container.read(azTierControllerProvider).override,
        container.read(sensoryProvider).prefs.forceReduceMotion,
        container.read(reduceEffectsProvider),
      );

      expect(stored(), (AzTierOverride.full, null, false));
      await tap(tester, find.text('Lite'));
      expect(stored(), (AzTierOverride.lite, null, true));
      await tap(tester, find.text('Still'));
      expect(stored(), (AzTierOverride.still, true, false));
      expect(find.text('No movement. Pages change at once.'), findsOneWidget);
      await tap(tester, find.text('Full'));
      expect(stored(), (AzTierOverride.full, false, false));
      await tap(tester, find.text('Auto'));
      expect(stored(), (AzTierOverride.auto, null, false));
      expect(find.text('Follows your phone. Right now: Full.'), findsOneWidget);
    });

    testWidgets('default Full leaves reduced motion to the phone', (
      tester,
    ) async {
      await open(tester, phoneStill: true);
      expect(
        find.textContaining('Full is selected. Nothing moves'),
        findsOneWidget,
      );
    });

    testWidgets('Auto and Lite say it when the phone asks for less', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({AzTierStore.overrideKey: 'auto'});
      await open(tester, phoneStill: true);
      expect(
        find.text('Follows your phone. Right now: Still.'),
        findsOneWidget,
      );
      await tap(tester, find.text('Lite'));
      expect(find.textContaining('Nothing moves, because'), findsOneWidget);
    });
  });

  group('text size', () {
    testWidgets('follows the phone until a size is picked', (tester) async {
      final container = await open(tester, phoneText: 1.3);
      expect(container.read(textSizeProvider), isNull);
      Slider slider() => tester.widget(find.byType(Slider));
      expect(slider().onChanged, isNull);
      expect(slider().value, 3);

      await tap(tester, find.text('Same as my phone'));
      // About as large as it was.
      expect(container.read(textSizeProvider), 1.3);
      expect(slider().onChanged, isNotNull);

      slider().onChanged!(4);
      await tester.pump();
      expect(container.read(textSizeProvider), 1.5);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble(TextSizeNotifier.kKey), 1.5);

      await tap(tester, find.text('Same as my phone'));
      expect(container.read(textSizeProvider), isNull);
      expect(prefs.containsKey(TextSizeNotifier.kKey), isFalse);
    });

    testWidgets('reaches everything under it and keeps its state', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      double? seen;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (_, child) => AzTextSizeScope(child: child!),
            home: Builder(
              builder: (context) {
                seen = MediaQuery.textScalerOf(context).scale(10);
                return const Material(child: TextField());
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'half typed');
      expect(seen, 10);
      await container.read(textSizeProvider.notifier).set(1.5);
      await tester.pump();
      expect(seen, 15);
      expect(find.text('half typed'), findsOneWidget);
    });
  });

  testWidgets('the sent sound check plays the real cue and respects Off', (
    tester,
  ) async {
    final heard = <ChatCue>[];
    ChatSounds.debugPlayer = (cue) async => heard.add(cue);
    addTearDown(ChatSounds.resetForTesting);
    final container = await open(tester);
    const phone = MethodChannel('azaman/phone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phone, (call) async {
      expect(call.method, 'sentSoundHint');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phone, null));
    final button = find.byKey(const ValueKey('appearance-sent-sound'));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tap(tester, button);
    expect(heard, [ChatCue.sent]);
    expect(find.textContaining('notification volume'), findsOneWidget);
    expect(container.read(sensoryProvider).prefs.soundSuccessOnly, isTrue);
    await tap(tester, find.text('Off'));
    expect(find.text('Turn on sounds to try it.'), findsOneWidget);
    await tap(tester, button);
    expect(heard, [ChatCue.sent]);
    await tap(tester, find.text('All'));
    ChatSounds.debugPlayer = (_) async => throw StateError('No player');
    await tap(tester, button);
    expect(find.textContaining('Could not play the sound'), findsOneWidget);
  });

  testWidgets(
    'testing a reaction preserves the last real chat result until sign out',
    (tester) async {
      final heard = <ChatCue>[];
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      addTearDown(ChatSounds.resetForTesting);
      await open(tester);
      const phone = MethodChannel('azaman/phone');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(phone, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(phone, null));
      ChatSounds.note(ChatCue.reaction, CueOutcome.quietChat);
      await tap(
        tester,
        find.byKey(const ValueKey('appearance-reaction-sound')),
      );
      expect(heard, [ChatCue.reaction]);
      expect(find.textContaining('Last reaction'), findsOneWidget);
      expect(ChatSounds.lastOutcome(ChatCue.reaction), CueOutcome.quietChat);
      ChatSounds.sessionChanged();
      expect(ChatSounds.lastOutcome(ChatCue.reaction), isNull);
    },
  );

  testWidgets('sounds, vibration and doodles', (tester) async {
    final container = await open(tester);
    SensoryPreferences prefs() => container.read(sensoryProvider).prefs;

    await tap(tester, find.text('All'));
    expect((prefs().soundEnabled, prefs().soundSuccessOnly), (true, false));
    await tap(tester, find.text('Success only'));
    expect((prefs().soundEnabled, prefs().soundSuccessOnly), (true, true));
    await tap(tester, find.text('Off'));
    expect(prefs().soundEnabled, isFalse);

    await tap(tester, find.text('Vibration'));
    expect(prefs().hapticsEnabled, isFalse);
    expect(find.byKey(const ValueKey('doodle-band-settings')), findsOneWidget);
    await tap(tester, find.text('Doodles'));
    expect(prefs().ambientMotionEnabled, isFalse);
  });

  testWidgets('one tap for the actions: off until chosen, and remembered', (
    tester,
  ) async {
    final box = await open(tester);
    final row = find.byKey(const ValueKey('appearance-one-tap'));
    expect(box.read(launcherHabitsProvider).oneTap, isFalse);
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 300));
    expect(box.read(launcherHabitsProvider).oneTap, isTrue);

    // The next start of the app reads the same choice.
    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.read(launcherHabitsProvider);
    await tester.pump(const Duration(milliseconds: 50));
    expect(again.read(launcherHabitsProvider).oneTap, isTrue);
  });
}
