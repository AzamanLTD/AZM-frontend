// Pictures of what the loading marks look like when they hold still.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/reduced_motion_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/reduced_motion/.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion_host.dart';
import 'package:azaman/widgets/logo_trace_loader.dart';
import 'package:azaman/widgets/premium_shimmer.dart';
import 'package:azaman/widgets/thinking_orb.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

void main() {
  for (final dark in [false, true]) {
    testWidgets('loading marks at rest, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(loadGoldenFonts);
      tester.view.physicalSize = const Size(780, 440);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final theme = ThemeProvider.getThemeData(
        dark ? AzamanTheme.dark : AzamanTheme.light,
      );
      Widget cell(String name, Widget child) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 90, child: Center(child: child)),
          Text(name, style: const TextStyle(fontSize: 12)),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: kGoldenFontFamily)),
            builder: (context, page) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: AzMotionHost(child: page!),
            ),
            home: Scaffold(
              body: Center(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    cell('Logo loader', const LogoTraceLoader(size: 72)),
                    cell('Thinking', const ThinkingOrb(size: 44)),
                    cell(
                      'Store loading',
                      const PremiumShimmerBox(width: 96, height: 64),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          '../../docs/screenshots/reduced_motion/'
          'loading_${dark ? 'dark' : 'light'}.png',
        ),
      );
    }, skip: !_capture);
  }
}
