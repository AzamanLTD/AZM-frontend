// Progress on the Home pills: real data only, no bar when nothing is active
// or nothing is known, no amounts, and the money lock always wins.
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SusuSummary _susu({int total = 6, int? cycle = 3}) => SusuSummary(
  id: 'g1',
  name: 'Family',
  status: SusuStatus.active,
  contributionUsdc: 10,
  frequency: SusuFrequency.values.first,
  totalCycles: total,
  myCycleSlot: 1,
  myStatus: SusuMemberStatus.values.first,
  myRole: 'MEMBER',
  nextCycle: cycle == null
      ? null
      : SusuCycleSummary(
          id: 'c',
          cycleNumber: cycle,
          scheduledRunAt: DateTime(2027),
          payoutUserId: 1,
          isMe: false,
        ),
);

final _goals = AsyncValue.data(
  const SavingsOverview({
    'totalSavedGhs': 1250,
    'goals': [
      {'name': 'Rent', 'currentAmountGhs': 300, 'targetAmountGhs': 400},
    ],
  }),
);

void main() {
  group('Save', () {
    test('shows the closest goal’s progress, and no amount', () {
      final f = saveFigure(overview: _goals, canViewMoney: true);
      expect(f.progress, closeTo(0.75, 1e-9));
      expect(f.semantics, 'Rent 75 percent saved');
      expect(f.semantics, isNot(contains('1,250')));
    });
    test('no bar while money is locked', () {
      expect(
        saveFigure(overview: _goals, canViewMoney: false),
        ModuleFigure.none,
      );
    });
    test('no bar when unknown or failed (never an empty bar)', () {
      expect(saveFigure(overview: null, canViewMoney: true), ModuleFigure.none);
      expect(
        saveFigure(
          overview: AsyncValue.error('x', StackTrace.empty),
          canViewMoney: true,
        ),
        ModuleFigure.none,
      );
    });
    test('no bar without a goal target', () {
      final noTarget = AsyncValue.data(
        const SavingsOverview({
          'goals': [
            {'name': 'x', 'currentAmountGhs': 3},
          ],
        }),
      );
      expect(
        saveFigure(overview: noTarget, canViewMoney: true).progress,
        isNull,
      );
    });
  });

  group('Susu', () {
    test('rotation progress of the active group', () {
      final f = susuFigure(AsyncValue.data([_susu()]));
      expect(f.progress, closeTo(2 / 6, 1e-9));
      expect(f.semantics, 'cycle 3 of 6');
    });
    test('nothing active, loading or failed: no bar', () {
      expect(susuFigure(const AsyncValue.data([])), ModuleFigure.none);
      expect(
        susuFigure(const AsyncValue<List<SusuSummary>>.loading()),
        ModuleFigure.none,
      );
      expect(
        susuFigure(AsyncValue.data([_susu(cycle: null)])),
        ModuleFigure.none,
      );
    });
  });

  group('P2P', () {
    test('each open stage of a trade', () {
      expect(
        p2pFigure([
          {'status': 'PENDING_PAYMENT'},
        ]).progress,
        closeTo(1 / 3, 1e-9),
      );
      expect(
        p2pFigure([
          {'status': 'PAID'},
        ]).progress,
        closeTo(2 / 3, 1e-9),
      );
    });
    test('a dispute holds where it stopped and is cautionary', () {
      final f = p2pFigure([
        {'status': 'DISPUTED'},
      ]);
      expect(f.progress, closeTo(2 / 3, 1e-9));
      expect(f.caution, isTrue);
    });
    test('the newest trade leads and the count is spoken', () {
      final f = p2pFigure([
        {'status': 'PAID'},
        {'status': 'PENDING_PAYMENT'},
      ]);
      expect(f.progress, closeTo(2 / 3, 1e-9));
      expect(f.semantics, contains('2 open trades'));
    });
    test('no open trade, unknown, or a status we do not know: no bar', () {
      expect(p2pFigure(null), ModuleFigure.none);
      expect(p2pFigure(const []), ModuleFigure.none);
      expect(
        p2pFigure([
          {'status': 'COMPLETED'},
        ]),
        ModuleFigure.none,
      );
    });
  });

  test('the outline starts at top centre and is closed', () {
    final path = stadiumOutline(const Size(80, 52), 1.3);
    final metric = path.computeMetrics().single;
    final start = metric.getTangentForOffset(0)!.position;
    expect(start.dx, closeTo(40, 0.01));
    expect(start.dy, closeTo(1.3, 0.01));
    final end = metric.getTangentForOffset(metric.length)!.position;
    expect((end - start).distance, lessThan(0.01));
  });

  testWidgets('the feed lines are ornament and still with reduced motion', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 360,
            child: ModuleFeedLines(line: Colors.black, glow: Colors.blue),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.hasRunningAnimations, isFalse);
    handle.dispose();
  });

  test('the progress painter repaints only when its inputs change', () {
    const a = ModuleProgressArcPainter(
      progress: 0.5,
      color: Colors.red,
      track: Colors.grey,
    );
    expect(a.shouldRepaint(a), isFalse);
    expect(
      a.shouldRepaint(
        const ModuleProgressArcPainter(
          progress: 0.6,
          color: Colors.red,
          track: Colors.grey,
        ),
      ),
      isTrue,
    );
  });
}
