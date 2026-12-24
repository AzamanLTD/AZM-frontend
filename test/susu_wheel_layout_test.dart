// The Susu wheel lays its members out evenly on the ring for 3 to 12 members,
// on a tight parent (the dashboard hands it the full card width), with nothing
// overlapping, clipped or off the ring's centre.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/widgets/susu/susu_wheel.dart';

List<SusuMemberView> _members(int n) => [
  for (var i = 1; i <= n; i++)
    SusuMemberView(
      susuMemberId: 'm$i',
      userId: i,
      displayName: 'Member$i',
      avatar: null,
      cycleSlot: i,
      status: SusuMemberStatus.active,
      role: 'MEMBER',
    ),
];

SusuCycleView _next(int slot) => SusuCycleView(
  id: 'c$slot',
  cycleNumber: slot,
  scheduledRunAt: DateTime(2030, 1, 1),
  status: SusuCycleStatus.pending,
  payoutUserId: slot,
  paidOutAt: null,
  escrowDivertedAt: null,
  payoutAmount: null,
  graceUntil: null,
);

Future<void> _pump(WidgetTester tester, int n, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      child: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            // A TIGHT parent: the full width, like the dashboard card.
            body: SizedBox(
              width: width,
              child: SusuWheel(
                members: _members(n),
                cycles: [_next(2)],
                totalSlots: n,
                meUserId: 1,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('the dot size shrinks with the member count and never overlaps', () {
    for (var n = 3; n <= 12; n++) {
      const size = 280.0;
      final dot = susuWheelDotSize(size, n);
      final r = susuWheelRadius(size, dot);
      final chord = 2 * r * math.sin(math.pi / n);
      expect(dot, inInclusiveRange(24, 44));
      expect(chord, greaterThanOrEqualTo(dot * 1.1), reason: 'n=$n');
      // The ring plus its dots stay inside the box, with air for the marker.
      expect(r + dot / 2, lessThanOrEqualTo(size / 2 - 20), reason: 'n=$n');
    }
    expect(susuWheelDotSize(280, 4), 44);
  });

  for (final width in [296.0, 340.0, 390.0]) {
    for (final n in [3, 4, 6, 8, 12]) {
      testWidgets('$n members at width $width: even, centred, inside', (
        tester,
      ) async {
        await _pump(tester, n, width);
        final canvas = tester.getRect(
          find.byKey(const ValueKey('susu-wheel-canvas')),
        );
        final centre = canvas.center;
        final tiles = tester
            .widgetList<Container>(
              find.byWidgetPredicate(
                (w) =>
                    w is Container &&
                    w.decoration is ShapeDecoration &&
                    (w.decoration! as ShapeDecoration).shape
                        is ContinuousRectangleBorder &&
                    w.constraints != null,
              ),
            )
            .length;
        expect(tiles, n, reason: 'one squircle tile per slot');

        // Every slot's tile centre sits on the same ring around the canvas
        // centre, and neighbours are evenly spaced and never overlap.
        final rects = <Rect>[];
        for (final e
            in find
                .byWidgetPredicate(
                  (w) =>
                      w is Container &&
                      w.decoration is ShapeDecoration &&
                      (w.decoration! as ShapeDecoration).shape
                          is ContinuousRectangleBorder &&
                      w.constraints != null,
                )
                .evaluate()) {
          rects.add(tester.getRect(find.byElementPredicate((x) => x == e)));
        }
        final radii = rects.map((r) => (r.center - centre).distance).toList();
        for (final r in radii) {
          expect(r, closeTo(radii.first, 0.6));
        }
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            // Round tiles: no overlap means the centres are further apart
            // than one tile width.
            expect(
              (rects[i].center - rects[j].center).distance,
              greaterThan(rects[i].width * 1.05),
              reason: 'slots $i and $j overlap',
            );
          }
          expect(canvas.contains(rects[i].topLeft), isTrue);
          expect(canvas.contains(rects[i].bottomRight), isTrue);
        }
      });
    }
  }

  testWidgets('the current turn names its recipient in the centre', (
    tester,
  ) async {
    await _pump(tester, 4, 340);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('susu-wheel-recipient'))).data,
      'Member2',
    );
  });

  testWidgets('each seat says whose turn it is and where it stands', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, 3, 360);
    expect(find.bySemanticsLabel('Turn 1, you'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Turn 2, Member2, next to be paid'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Turn 3, Member3'), findsOneWidget);
    handle.dispose();
  });
}
