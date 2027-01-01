import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _asset = 'assets/stickers/packs/BoysClub-01.tgs';

Widget _host({String? id, bool enabled = true, bool reduced = false}) =>
    ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TickerMode(
            enabled: enabled,
            child: Center(
              child: id == null
                  ? const SizedBox.shrink()
                  : PersonalSticker(_asset, messageId: id),
            ),
          ),
        ),
      ),
    );

LottieBuilder _art(WidgetTester t) =>
    t.widget<LottieBuilder>(find.byType(LottieBuilder));

AnimationController _load(WidgetTester t) {
  final art = _art(t);
  final controller = art.controller! as AnimationController;
  controller.duration = const Duration(seconds: 1);
  return controller;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('two plays per message, then tap replays just once', (t) async {
    await t.pumpWidget(_host(id: 'one'));
    await t.pump();
    expect(_art(t).repeat, isFalse);
    final animation = _load(t);
    await t.pumpWidget(_host(id: 'one'));
    expect(animation.isAnimating, isTrue);
    animation.value = 1;
    expect(animation.isAnimating, isTrue);
    animation.value = 1;
    expect(animation.isAnimating, isFalse);
    expect(animation.value, .5);
    await t.pumpWidget(_host(id: 'one'));
    expect(animation.isAnimating, isFalse);
    await t.tap(find.byType(PersonalSticker));
    await t.pump();
    expect(animation.isAnimating, isTrue);
    animation.value = 1;
    expect(animation.isAnimating, isFalse);
    expect(animation.value, .5);
    await t.pumpWidget(_host());
    await t.pumpWidget(_host(id: 'one'));
    await t.pump();
    expect(_art(t).controller!.value, .5);
    await t.pumpWidget(_host(id: 'two'));
    await t.pump();
    expect(_art(t).controller!.value, 0);
  });

  testWidgets('elapsed time advances through the second loop before resting', (
    t,
  ) async {
    await t.pumpWidget(_host(id: 'two'));
    await t.pump();
    final animation = _load(t);
    await t.pumpWidget(_host(id: 'two'));
    await t.pump();
    // The interpolation finishes on the first frame past the duration.
    await t.pump(const Duration(milliseconds: 1010));
    expect(animation.isAnimating, isTrue);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(animation.value, closeTo(.3, .02));
    await t.pump(const Duration(milliseconds: 710));
    expect(animation.isAnimating, isFalse);
    expect(animation.value, .5);
  });

  testWidgets('a covered message pauses and reduced motion has no replay', (
    t,
  ) async {
    await t.pumpWidget(_host(id: 'one'));
    await t.pump();
    final animation = _load(t);
    await t.pumpWidget(_host(id: 'one'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 230));
    expect(animation.value, greaterThan(0));
    await t.pumpWidget(_host(id: 'one', enabled: false));
    expect(animation.isAnimating, isFalse);
    final atPause = animation.value;
    await t.pump(const Duration(seconds: 3));
    expect(animation.value, atPause);
    await t.pumpWidget(_host(id: 'one'));
    expect(animation.isAnimating, isTrue);
    await t.pumpWidget(_host(id: 'one', reduced: true));
    expect(_art(t).controller!.value, .5);
    expect(_art(t).onLoaded, isNull);
    expect(_art(t).animate, isFalse);
  });
}
