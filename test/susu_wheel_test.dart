// test/susu_wheel_test.dart
// -----------------------------------------------------------------------------
// Susu wheel — the invariant is NOT "the slots are drawn in a circle". It is:
//   * pure geometry that is honest about degenerate input (0 slots, null windows,
//     fully-taken wheels, repeated rounds);
//   * a dash that advances monotonically and clamps to [0,1];
//   * two different cycle statuses, distinguished by the widget itself;
//   * a drag that ends on a FREE slot and a taken slot that never fires.
// -----------------------------------------------------------------------------

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/widgets/susu/susu_wheel.dart';

void main() {
  group('susuSlotAngle', () {
    test('slot 1 is at 12 o\'clock and the rest advance clockwise', () {
      expect(susuSlotAngle(1, 4), closeTo(-math.pi / 2, 1e-9));
      expect(susuSlotAngle(2, 4), closeTo(0.0, 1e-9));
      expect(susuSlotAngle(3, 4), closeTo(math.pi / 2, 1e-9));
      expect(susuSlotAngle(4, 4), closeTo(math.pi, 1e-9));
    });

    test('a single slot sits exactly at the top', () {
      expect(susuSlotAngle(1, 1), closeTo(-math.pi / 2, 1e-9));
    });

    test('degenerate total does not divide by zero', () {
      expect(susuSlotAngle(1, 0).isFinite, isTrue);
      expect(susuSlotAngle(1, -3).isFinite, isTrue);
    });
  });

  group('susuRotationSlot', () {
    test('maps rotation back onto a slot', () {
      expect(susuRotationSlot(0, 4), 1);
      expect(susuRotationSlot(-math.pi / 2, 4), 2);
      expect(susuRotationSlot(-math.pi, 4), 3);
      expect(susuRotationSlot(math.pi / 2, 4), 4);
    });

    test('wraps through several full rounds', () {
      expect(susuRotationSlot(-4 * math.pi, 4), 1);
      // A full extra round is the same physical position, so the slot is
      // unchanged: -5pi/2 is congruent to -pi/2, which puts slot 2 on top.
      expect(susuRotationSlot(-(5 * math.pi / 2), 4), 2);
    });

    test('degenerate total does not divide by zero', () {
      expect(susuRotationSlot(1.0, 0), inInclusiveRange(1, 1));
    });
  });

  group('susuSnapRotation', () {
    test('finds the shortest-path rotation onto a slot', () {
      expect(susuSnapRotation(0, 1, 4), closeTo(0, 1e-9));
      expect(susuSnapRotation(0, 4, 4), closeTo(math.pi / 2, 1e-9));
      expect(susuSnapRotation(0.1, 1, 4), closeTo(0, 1e-9));
      // From near slot 2, rotating onto slot 1 goes the short way (backwards).
      expect(susuSnapRotation(math.pi / 2 - 0.1, 1, 4), closeTo(0, 1e-9));
    });
  });

  group('susuNearestFreeSlot', () {
    test('picks the closest free slot', () {
      final n = susuNearestFreeSlot(0, 4, {});
      expect(n, isNotNull);
      expect(n!.slot, 1);
      expect(n.delta, closeTo(0, 1e-9));
      expect(susuNearestFreeSlot(math.pi / 2, 4, {})!.slot, 4);
      expect(susuNearestFreeSlot(0, 4, {1, 4})!.slot, 2); // skips taken
    });

    test('returns null when nothing is free or total is degenerate', () {
      expect(susuNearestFreeSlot(0, 4, {1, 2, 3, 4}), isNull);
      expect(susuNearestFreeSlot(0, 0, {}), isNull);
    });
  });

  group('susuArcSweep', () {
    test('window honesty', () {
      final t = DateTime.utc(2026, 6, 21, 12);
      final end = t.add(const Duration(hours: 4));
      expect(susuArcSweep(null, end, t), 0.0);
      expect(susuArcSweep(t, null, t), 0.0);
      expect(susuArcSweep(t, t, t), 0.0);
      expect(susuArcSweep(end, t, t), 0.0); // degenerate window
      expect(susuArcSweep(t, end, t.subtract(const Duration(minutes: 1))), 0.0);
      expect(
        susuArcSweep(t, end, t.add(const Duration(hours: 2))),
        closeTo(0.5, 1e-9),
      );
      expect(susuArcSweep(t, end, end.add(const Duration(minutes: 1))), 1.0);
    });
  });

  group('susuStableSeed', () {
    test('F-046: deterministic fold, not String.hashCode', () {
      expect(susuStableSeed('abc'), 304891);
      expect(susuStableSeed(''), 7);
      expect(susuStableSeed('abc'), susuStableSeed('abc'));
      expect(susuStableSeed('abc'), isNot(susuStableSeed('abd')));
    });
  });

  group('susuAvatarHue', () {
    test('stays in range and is stable', () {
      final h = susuAvatarHue('Ama');
      expect(h, inInclusiveRange(0, 359.999));
      expect(h, susuAvatarHue('Ama'));
    });
  });

  group('susuCountdownLabel', () {
    test('countdown formatting', () {
      final now = DateTime.utc(2026, 6, 21, 12);
      expect(susuCountdownLabel(null, now), '');
      expect(
        susuCountdownLabel(now.subtract(const Duration(seconds: 5)), now),
        'Due now',
      );
      expect(
        susuCountdownLabel(now.add(const Duration(days: 3, hours: 2)), now),
        '3d 2h',
      );
      expect(
        susuCountdownLabel(now.add(const Duration(hours: 2, minutes: 14)), now),
        '2h 14m',
      );
      expect(
        susuCountdownLabel(now.add(const Duration(minutes: 4)), now),
        '4m',
      );
      expect(
        susuCountdownLabel(now.add(const Duration(seconds: 30)), now),
        '<1m',
      );
    });
  });

  group('SusuWheel', () {
    testWidgets('renders the canvas and rings the upcoming slot', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(wheel(members: members(), cycles: cycles())),
      );
      expect(find.byKey(const ValueKey('susu-wheel-canvas')), findsOneWidget);
      expect(find.byKey(const ValueKey('susu-wheel-next-dot')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('susu-wheel-center-label')),
        findsOneWidget,
      );
      await tester.pump(
        const Duration(milliseconds: 100),
      ); // bounded: ticker runs
    });

    testWidgets('marks the caller slot with YOU', (tester) async {
      await tester.pumpWidget(
        host(wheel(members: members(), cycles: cycles(), meUserId: 10)),
      );
      expect(find.text('YOU'), findsOneWidget);
    });

    testWidgets('center label names the upcoming slot', (tester) async {
      await tester.pumpWidget(
        host(wheel(members: members(), cycles: cycles())),
      );
      expect(find.textContaining('slot 2'), findsOneWidget);
    });

    testWidgets('terminal cycles show Done and the ticker stops', (
      tester,
    ) async {
      final t = DateTime.utc(2026, 6, 21, 12);
      final done = [
        SusuCycleView(
          id: 'c1',
          cycleNumber: 1,
          scheduledRunAt: t,
          status: SusuCycleStatus.paidOut,
          payoutUserId: 10,
          paidOutAt: t,
          escrowDivertedAt: null,
          payoutAmount: 100,
        ),
      ];
      await tester.pumpWidget(host(wheel(members: members(), cycles: done)));
      await tester.pumpAndSettle(); // safe: ticker never started
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('reduced motion never starts the ticker', (tester) async {
      await tester.pumpWidget(
        host(wheel(members: members(), cycles: cycles()), reduced: true),
      );
      await tester.pumpAndSettle(); // would hang if the repeater were running
      expect(find.byKey(const ValueKey('susu-wheel-canvas')), findsOneWidget);
    });

    testWidgets('members without a slot do not crash the wheel', (
      tester,
    ) async {
      const unslotted = [
        SusuMemberView(
          susuMemberId: 'm9',
          userId: 90,
          displayName: 'Kofi',
          avatar: null,
          cycleSlot: null,
          status: SusuMemberStatus.active,
          role: 'MEMBER',
        ),
      ];
      await tester.pumpWidget(
        host(wheel(members: unslotted, cycles: cycles())),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('susu-wheel-canvas')), findsOneWidget);
    });

    testWidgets('an empty wheel renders without data', (tester) async {
      await tester.pumpWidget(host(wheel()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('susu-wheel-canvas')), findsOneWidget);
    });

    // ── Wheel alignment: 3/4/5/8 slots ─────────────────────────────
    // These are the configurations real groups actually use, where a
    // misaligned slot is immediately visible to the eye. The invariant:
    // the DRAWN dots sit exactly where susuSlotAngle says they should —
    // uniformly spaced, slot 1 dead at 12 o'clock. The measurements come
    // from the painted canvas and the Positioned dots themselves, never
    // from assumed layout coordinates.

    for (final n in [3, 4, 5, 8]) {
      testWidgets("aligns all $n slots uniformly with slot 1 at 12 "
          "o'clock", (tester) async {
        final t = DateTime.utc(2026, 6, 21, 12);
        final roster = List.generate(
          n,
          (i) => SusuMemberView(
            susuMemberId: 'm${i + 1}',
            userId: (i + 1) * 10,
            displayName: 'M${i + 1}',
            avatar: null,
            cycleSlot: i + 1,
            status: SusuMemberStatus.active,
            role: 'MEMBER',
          ),
        );
        final schedule = [
          SusuCycleView(
            id: 'c1',
            cycleNumber: 1,
            scheduledRunAt: t.subtract(const Duration(days: 7)),
            status: SusuCycleStatus.paidOut,
            payoutUserId: 10,
            paidOutAt: t.subtract(const Duration(days: 6)),
            escrowDivertedAt: null,
            payoutAmount: 100,
          ),
          for (var c = 2; c <= n; c++)
            SusuCycleView(
              id: 'c$c',
              cycleNumber: c,
              scheduledRunAt: t.add(Duration(days: c)),
              status: SusuCycleStatus.pending,
              payoutUserId: c * 10,
              paidOutAt: null,
              escrowDivertedAt: null,
              payoutAmount: null,
            ),
        ];

        await tester.pumpWidget(
          host(wheel(members: roster, cycles: schedule, totalSlots: n)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // The canvas proves the wheel's own frame; dots are Positioned
        // siblings (the 12-o'clock indicator is an Align, so every
        // Positioned in this tree is a slot dot).
        final canvas = tester.getRect(
          find.byKey(const ValueKey('susu-wheel-canvas')),
        );
        final center = canvas.center;
        // The ring's geometry comes from the wheel's own helpers: the dot
        // shrinks with the member count and the ring keeps air above (the
        // 12-o'clock marker) and below (the slot label).
        final dotSize = susuWheelDotSize(canvas.width, n);
        final radius = susuWheelRadius(canvas.width, dotSize);

        final dots = tester.widgetList<Positioned>(find.byType(Positioned));
        expect(dots.length, n, reason: 'expected $n slot dots');
        // Positioned left/top are in the Stack's coordinates — the
        // canvas occupies the exact same frame, so the canvas origin
        // is the Stack origin.
        final drawn = dots
            .map(
              (d) => Offset(
                canvas.left + d.left! + dotSize / 2,
                canvas.top + d.top! + dotSize / 2,
              ),
            )
            .toList();

        // Each slot's drawn dot sits on the circle at susuSlotAngle.
        for (var slot = 1; slot <= n; slot++) {
          final angle = susuSlotAngle(slot, n);
          final expected = Offset(
            center.dx + radius * math.cos(angle),
            center.dy + radius * math.sin(angle),
          );
          final err = drawn
              .map((p) => (p - expected).distance)
              .reduce(math.min);
          expect(
            err,
            lessThan(0.5),
            reason: 'slot $slot of $n drifted ${err.toStringAsFixed(2)}px',
          );
        }

        // Uniform pitch, measured on the drawn dots: every dot's nearest
        // neighbour sits exactly one step around the circle (the chord
        // of 2*pi/n).
        final stepChord = 2 * radius * math.sin((2 * math.pi / n) / 2);
        for (final p in drawn) {
          final nearest = drawn
              .map((q) => (q - p).distance)
              .where((d) => d > 0.01)
              .reduce(math.min);
          expect(
            (nearest - stepChord).abs(),
            lessThan(1.0),
            reason: 'a dot in the $n-slot wheel is off-pitch',
          );
        }

        // The upcoming slot's ringed dot is the one at slot 2's angle.
        // The next dot renders taller than 44 (slot tag below the dot), so
        // measure through its Positioned ancestor's left/top — the dot
        // center — not the widget rect.
        final nextEl = find
            .byKey(const ValueKey('susu-wheel-next-dot'))
            .evaluate()
            .single;
        Positioned? pd;
        nextEl.visitAncestorElements((ancestor) {
          final w = ancestor.widget;
          if (w is Positioned) {
            pd = w;
            return false;
          }
          return true;
        });
        expect(
          pd,
          isNotNull,
          reason: 'next dot must be laid out by a Positioned',
        );
        final a2 = susuSlotAngle(2, n);
        final expectedNext = Offset(
          center.dx + radius * math.cos(a2),
          center.dy + radius * math.sin(a2),
        );
        final nextCenter = Offset(
          canvas.left + pd!.left! + dotSize / 2,
          canvas.top + pd!.top! + dotSize / 2,
        );
        expect((nextCenter - expectedNext).distance, lessThan(0.5));

        // Pure geometry agrees with the drawing for this configuration.
        expect(susuSlotAngle(1, n), -math.pi / 2);
        for (var slot = 2; slot <= n; slot++) {
          expect(
            (susuSlotAngle(slot, n) - susuSlotAngle(slot - 1, n)) -
                2 * math.pi / n,
            lessThan(1e-12),
          );
        }
        expect(susuSlotAngle(n + 1, n), susuSlotAngle(1, n));
      });
    }
  });

  group('SusuPositionWheel', () {
    testWidgets('tap selects the slot and the hub confirms it', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-3')));
      await tester.pumpAndSettle(); // one-shot spring completes
      expect(picks, [3]);
      expect(find.text('Pick slot 3'), findsOneWidget);
    });

    testWidgets('taken slots stay inert', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-1')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(picks, isEmpty);
    });

    testWidgets('drag springs to the nearest free slot and the hub commits', (
      tester,
    ) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.drag(
        find.byKey(const ValueKey('susu-position-wheel')),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pick slot 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('susu-position-hub')));
      await tester.pumpAndSettle();
      expect(picks, [4]);
    });

    testWidgets('reduced motion selects instantly', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(totalPositions: 4, onPositionSelected: picks.add),
          reduced: true,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-2')));
      await tester.pumpAndSettle();
      expect(picks, [2]);
    });

    // ── TASK-017 hardening: Visual acceptance item 0 — the 12-o'clock
    // indicator is MEASURED at the top of the wheel, not assumed via Align.
    testWidgets('12-o-clock indicator is geometrically at the top of the '
        'wheel', (tester) async {
      await tester.pumpWidget(
        host(pickerWheel(totalPositions: 4, onPositionSelected: (_) {})),
      );
      await tester.pump();
      final wheel = tester.getRect(
        find.byKey(const ValueKey('susu-position-wheel')),
      );
      final ind = tester.getRect(
        find.byKey(const ValueKey('susu-12-oclock-indicator')),
      );
      // Horizontally centred on the wheel…
      expect((ind.center.dx - wheel.center.dx).abs(), lessThan(1.0));
      // …hugging the wheel's top edge…
      expect(ind.top, lessThanOrEqualTo(wheel.top + 4.0));
      // …entirely above the wheel's centre line.
      expect(ind.bottom, lessThan(wheel.center.dy));
    });

    // ── TASK-017 selection-commit contract: onPositionSelected fires
    // exactly once per user selection flow (4 permanent regressions).

    testWidgets('tap a free slot then tap the hub naming that same slot — '
        'exactly one callback', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-3')));
      await tester.pumpAndSettle(); // one-shot spring lands slot 3 at 12
      expect(picks, [3]);
      expect(find.text('Pick slot 3'), findsOneWidget);
      // The hub now names the ALREADY-COMMITTED slot: a no-op, not a second
      // callback.
      await tester.tap(find.byKey(const ValueKey('susu-position-hub')));
      await tester.pumpAndSettle();
      expect(picks, [3]);
    });

    testWidgets('re-tapping the same committed slot is a no-op', (
      tester,
    ) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-3')));
      await tester.pumpAndSettle();
      expect(picks, [3]);
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-3')));
      await tester.pumpAndSettle();
      expect(picks, [3]);
    });

    testWidgets('selecting a different free slot afterwards commits once '
        'again — the guard is per-slot, not a latch', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('susu-position-slot-2')));
      await tester.pumpAndSettle();
      expect(picks, [3, 2]);
    });

    testWidgets('a fully-taken wheel disables the hub (reads Spin) and '
        'tapping it fires zero callbacks', (tester) async {
      final picks = <int>[];
      await tester.pumpWidget(
        host(
          pickerWheel(
            totalPositions: 4,
            members: const [
              {'position': 1, 'username': 'Ama'},
              {'position': 2, 'username': 'Kojo'},
              {'position': 3, 'username': 'Esi'},
              {'position': 4, 'username': 'Yaa'},
            ],
            onPositionSelected: picks.add,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Spin'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('susu-position-hub')));
      await tester.pumpAndSettle();
      expect(picks, isEmpty);
    });
  });
}

// ── Fixtures and hosts ────────────────────────────────────────────────────────

List<SusuMemberView> members() => const [
  SusuMemberView(
    susuMemberId: 'm1',
    userId: 10,
    displayName: 'Ama',
    avatar: null,
    cycleSlot: 1,
    status: SusuMemberStatus.active,
    role: 'MEMBER',
  ),
  SusuMemberView(
    susuMemberId: 'm2',
    userId: 20,
    displayName: 'Kojo',
    avatar: null,
    cycleSlot: 2,
    status: SusuMemberStatus.active,
    role: 'MEMBER',
  ),
  SusuMemberView(
    susuMemberId: 'm3',
    userId: 30,
    displayName: 'Esi',
    avatar: null,
    cycleSlot: 3,
    status: SusuMemberStatus.active,
    role: 'ADMIN',
  ),
];

List<SusuCycleView> cycles() {
  final t = DateTime.utc(2026, 6, 21, 12);
  return [
    SusuCycleView(
      id: 'c1',
      cycleNumber: 1,
      scheduledRunAt: t.subtract(const Duration(days: 7)),
      status: SusuCycleStatus.paidOut,
      payoutUserId: 10,
      paidOutAt: t.subtract(const Duration(days: 6)),
      escrowDivertedAt: null,
      payoutAmount: 100,
    ),
    SusuCycleView(
      id: 'c2',
      cycleNumber: 2,
      scheduledRunAt: t.add(const Duration(days: 3)),
      status: SusuCycleStatus.pending,
      payoutUserId: 20,
      paidOutAt: null,
      escrowDivertedAt: null,
      payoutAmount: null,
    ),
    SusuCycleView(
      id: 'c3',
      cycleNumber: 3,
      scheduledRunAt: t.add(const Duration(days: 10)),
      status: SusuCycleStatus.pending,
      payoutUserId: 30,
      paidOutAt: null,
      escrowDivertedAt: null,
      payoutAmount: null,
    ),
  ];
}

Widget host(Widget child, {bool reduced = false}) {
  final body = Center(child: SizedBox(width: 380, child: child));
  return ProviderScope(
    child: MaterialApp(
      home: reduced
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(body: body),
            )
          : Scaffold(body: body),
    ),
  );
}

Widget wheel({
  List<SusuMemberView>? members,
  List<SusuCycleView>? cycles,
  int totalSlots = 5,
  dynamic meUserId,
}) {
  return SusuWheel(
    members: members ?? [],
    cycles: cycles ?? [],
    totalSlots: totalSlots,
    meUserId: meUserId,
  );
}

Widget pickerWheel({
  int totalPositions = 4,
  int? selectedPosition,
  List<Map<String, dynamic>> members = const [],
  required ValueChanged<int> onPositionSelected,
}) {
  return SusuPositionWheel(
    totalPositions: totalPositions,
    selectedPosition: selectedPosition,
    members: members,
    onPositionSelected: onPositionSelected,
  );
}
