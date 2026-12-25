import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/doodles/az_doodle_band.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

void main() {
  DoodleBandPainter painter() => DoodleBandPainter(
    page: DoodlePage.settings,
    season: DoodleSeason.none,
    color: Colors.black,
    textDirection: TextDirection.ltr,
    top: 44,
    titleWidth: 160,
    cediOnly: true,
  );

  test('nothing is drawn over the title, the clock or the signal marks', () {
    final p = painter();
    const w = 360.0;
    expect(p.covered(const Offset(100, 74), 13, w), isTrue, reason: 'title');
    expect(p.covered(const Offset(170, 74), 13, w), isTrue, reason: 'touching');
    expect(p.covered(const Offset(240, 74), 13, w), isFalse);
    expect(p.covered(const Offset(40, 20), 13, w), isTrue, reason: 'clock');
    expect(p.covered(const Offset(330, 20), 13, w), isTrue, reason: 'battery');
    expect(p.covered(const Offset(180, 20), 13, w), isFalse);
  });

  test('the settings pack comes after every pack that was there before', () {
    // The index seeds the scatter: a pack put earlier would redraw them all.
    expect(DoodlePage.values.last, DoodlePage.settings);
    expect(DoodlePage.stay.index, 6);
  });

  testWidgets('it goes away in high contrast', (tester) async {
    for (final high in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(highContrast: high),
            child: const AzDoodleBand(
              page: DoodlePage.settings,
              ink: Colors.black,
              titleWidth: 160,
              season: DoodleSeason.none,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('doodle-band-settings')),
        high ? findsNothing : findsOneWidget,
      );
    }
  });
}
