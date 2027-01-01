import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('similar nighttime surfaces retain two distinguishable edges', () {
    const upper = Color(0xff131313);
    const sheet = Color(0xff0e1116);
    final edge = StoreWaterline.entrance(
      upper: upper,
      lower: sheet,
      progress: .5,
      tier: AzTier.full,
    );
    expect(edge.front, sheet);
    expect(
      edge.rear.computeLuminance(),
      greaterThan(upper.computeLuminance() + .008),
    );
    expect(
      StoreWaterline.rearTone(Colors.white, Colors.blue),
      Color.lerp(Colors.white, Colors.blue, .55),
    );
  });
  for (final tier in AzTier.values) {
    testWidgets(
      'The $tier category edge follows the fold without moving the filters',
      (tester) async {
        const key = Key('crest');
        Future<void> render(double fold, {bool reduced = false}) =>
            tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 390,
                    height: 20,
                    child: StoreCrest(
                      paintKey: key,
                      painter: StoreWaterline.entrance(
                        upper: Colors.white,
                        lower: Colors.teal,
                        progress: fold,
                        tier: tier,
                      ),
                    ),
                  ),
                ),
              ),
            );
        StoreWaterline edge() =>
            tester.widget<CustomPaint>(find.byKey(key)).painter!
                as StoreWaterline;
        await render(0);
        final rect = tester.getRect(find.byKey(key));
        expect(edge().travel, 0);
        await render(.5);
        final drag = edge().travel;
        await tester.pump(const Duration(milliseconds: 155));
        final coast = edge().travel;
        expect(tester.getRect(find.byKey(key)), rect);
        await tester.pumpAndSettle();
        final stop = edge().travel;
        if (tier == AzTier.full) {
          expect(drag, greaterThan(0));
          expect(coast, greaterThan(drag));
          expect(stop, .5);
        } else {
          expect(drag, tier == AzTier.still ? 0 : .175);
          expect(coast, stop);
        }
        await render(.9);
        await tester.pump(const Duration(milliseconds: 32));
        await render(.2);
        await tester.pumpAndSettle();
        expect(edge().travel, closeTo(stop * .4, .001));
        expect(tester.binding.hasScheduledFrame, isFalse);
        await render(.85, reduced: true);
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }
}
