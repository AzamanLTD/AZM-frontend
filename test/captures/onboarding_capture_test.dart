// =============================================================================
// THE PUBLIC TOUR — phone-size screenshots, light and dark.
//
// Not a golden comparison: these render the real tour at 390x844 with the
// Blue card, each page with its scene at rest, plus one frame from the middle
// of a liquid page turn, so a pull request can show what it looks like. They
// only run when AZ_CAPTURE is set:
//
//   AZ_CAPTURE=1 flutter test test/captures/onboarding_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/onboarding/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/intro/app_intro_screen.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/theme/balance_card_brand.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

class _Store implements IntroStore {
  @override
  Future<bool> hasSeenIntro() async => false;
  @override
  Future<bool> markSeen() async => true;
}

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

Future<void> _shot(
  WidgetTester tester, {
  required int page,
  required bool dark,
  bool midTurn = false,
}) async {
  const size = Size(390, 844);
  SharedPreferences.setMockInitialValues({
    'azaman_theme': dark ? 1 : 0,
    kBalanceCardVariantPrefKey: BalanceCardVariant.blue.storageValue,
  });
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [themeProvider.overrideWith((ref) => theme)],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: MediaQuery(
            data: const MediaQueryData(
              size: size,
              padding: EdgeInsets.only(top: 24, bottom: 16),
            ),
            child: AppIntroScreen(store: _Store()),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 2));
  for (var i = 0; i < page; i++) {
    await tester.tap(find.byKey(const ValueKey('intro-next')));
    // Frame by frame, as a phone would, so the crate flips on its way.
    for (var f = 0; f < 30; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  if (midTurn) {
    await tester.tap(find.byKey(const ValueKey('intro-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
  final name =
      '${midTurn ? 'turn_${page + 1}_to_${page + 2}' : 'page_${page + 1}'}_'
      '${dark ? 'dark' : 'light'}';
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile('../../docs/screenshots/onboarding/$name.png'),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  for (final dark in [false, true]) {
    for (var page = 0; page < kIntroSlides.length; page++) {
      testWidgets(
        'Tour page ${page + 1} ${dark ? 'dark' : 'light'}',
        (tester) => _shot(tester, page: page, dark: dark),
        skip: !_capture,
      );
    }
    testWidgets(
      'Tour mid-turn ${dark ? 'dark' : 'light'}',
      (tester) => _shot(tester, page: 0, dark: dark, midTurn: true),
      skip: !_capture,
    );
  }
}
