// One back arrow across the app: the thin stroke arrow (what Uber, Airbnb and
// Uber Eats use), never the filled solid glyph the two-tone frame used to draw.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('the two-tone frame back button uses the stroke arrow', (
    tester,
  ) async {
    var backed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeProvider.overrideWith((ref) => ThemeProvider())],
        child: MaterialApp(
          home: AzTwoToneFrame(
            title: 'Page',
            showBack: true,
            onBack: () => backed = true,
            upper: (context, tone) => const SizedBox(height: 40),
            lower: (context, tone) => const SizedBox(height: 40),
          ),
        ),
      ),
    );
    await tester.pump();

    final back = find.byKey(const ValueKey('two_tone_back'));
    expect(back, findsOneWidget);
    expect(
      find.descendant(
        of: back,
        matching: find.byIcon(HugeIconsStroke.arrowLeft01),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: back,
        matching: find.byIcon(HugeIconsSolid.arrowLeft01),
      ),
      findsNothing,
    );
    // The target stays at least 48dp.
    final size = tester.getSize(back);
    expect(size.width, greaterThanOrEqualTo(48));
    await tester.tap(back);
    expect(backed, isTrue);
  });
}
