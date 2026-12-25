// Pictures of a page that mixed two icon sets, now drawn from one.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/one_icon_set_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/one_icon_set/.

import 'dart:io';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/animated_rating_stars.dart';
import 'package:azaman/widgets/category_filter_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

/// Set to `before` to draw the pictures of an older checkout.
final _when = Platform.environment['AZ_WHEN'] ?? 'after';

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    final colors = ThemeProvider.getColors(
      dark ? AzamanTheme.dark : AzamanTheme.light,
    );
    testWidgets('filter $mode', (tester) async {
      await capturePage(
        tester,
        file: 'one_icon_set/filter_${_when}_$mode.png',
        dark: dark,
        size: const Size(360, 760),
        page: Scaffold(
          backgroundColor: colors.background,
          body: Column(
            children: [
              const SizedBox(height: 24),
              const AnimatedRatingStars(rating: 3.5, size: 28),
              const SizedBox(height: 16),
              Expanded(
                child: CategoryFilterPanel(
                  selectedCategories: const [],
                  onApply: (_) {},
                ),
              ),
            ],
          ),
        ),
      );
    }, skip: !capturing);
  }
}
