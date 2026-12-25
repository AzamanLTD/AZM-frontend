// Shared set-up for the picture tests in this folder: real fonts and icons, a
// phone-size page, light or dark, everything at rest.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';

import '../goldens/golden_harness.dart';

/// Pictures are only drawn when AZ_CAPTURE is set.
final bool capturing = Platform.environment.containsKey('AZ_CAPTURE');

Future<void> loadCaptureFonts() async {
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

/// Draws [page] and writes docs/screenshots/[file].
Future<void> capturePage(
  WidgetTester tester, {
  required String file,
  required Widget page,
  bool dark = false,
  double textScale = 1,
  Size size = const Size(360, 760),
  List<Override> overrides = const [],
  Future<void> Function()? before,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  await tester.runAsync(loadCaptureFonts);
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final colors = dark ? AzamanTheme.dark : AzamanTheme.light;
  final provider = ThemeProvider();
  // The saved theme is read off disk.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  final theme = ThemeProvider.getThemeData(colors);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [themeProvider.overrideWith((ref) => provider), ...overrides],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: kGoldenFontFamily),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  await before?.call();
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../docs/screenshots/$file'),
  );
}
