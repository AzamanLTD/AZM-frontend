import 'package:azaman/marketplace/experiences/restaurant/eat_beacon_plate.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only a running check pulses the three arches, in order', (
    t,
  ) async {
    int scans = 0;
    Future<void> show(bool busy, {bool reduce = false}) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: EatBeaconPlate(
              ink: Colors.indigo,
              tier: AzTier.full,
              running: busy,
              label: busy ? 'Scanning…' : 'Scan',
              scan: busy ? null : () => scans++,
            ),
          ),
        ),
      ),
    );
    AzLogoMark mark() => t.widget<AzLogoMark>(find.byType(AzLogoMark));
    await show(false);
    void centered() {
      final logo = t.getCenter(find.byType(AzLogoMark));
      expect(logo, t.getCenter(find.byType(EatBeaconPlate)));
      expect(
        logo,
        t.getCenter(find.byKey(const ValueKey('eat_presence_scan'))),
      );
    }

    centered();
    expect(mark().fill1, 1);
    await t.tap(find.byType(AzLogoMark));
    expect(scans, 1);
    await show(true);
    await t.pump(const Duration(milliseconds: 330));
    centered();
    expect(mark().fill1, greaterThan(mark().fill2));
    expect(mark().fill2, greaterThan(mark().fill3));
    await t.tap(find.byType(AzLogoMark));
    expect(scans, 1);
    await t.pump(const Duration(milliseconds: 356));
    expect(mark().fill3, greaterThan(mark().fill2));
    await show(true, reduce: true);
    await t.pumpAndSettle();
    expect([mark().fill1, mark().fill2, mark().fill3], [1, 1, 1]);
    await show(false);
    await t.pumpAndSettle();
    expect(t.hasRunningAnimations, isFalse);
  });
}
