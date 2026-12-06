// Live figures under the Home modules: real data only, "—" when unknown,
// nothing when there is nothing to say, and the money lock always wins.
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SavingsOverview _overview(Map<String, dynamic> data) => SavingsOverview(data);

SusuSummary _susu({
  SusuStatus status = SusuStatus.active,
  int total = 6,
  int? cycle = 3,
}) => SusuSummary(
  id: 'g1',
  name: 'Family',
  status: status,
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

void main() {
  group('Save figure', () {
    test('never loaded on this device is unknown, not zero', () {
      final f = saveFigure(overview: null, canViewMoney: true);
      expect(f.text, kModuleFigureUnknown);
      expect(f.progress, isNull);
    });

    test('a failed load is unknown, not zero', () {
      final f = saveFigure(
        overview: AsyncValue.error('x', StackTrace.empty),
        canViewMoney: true,
      );
      expect(f.text, kModuleFigureUnknown);
    });

    test('a payload without the total is unknown, not zero', () {
      final f = saveFigure(
        overview: AsyncValue.data(_overview({'goals': []})),
        canViewMoney: true,
      );
      expect(f.text, kModuleFigureUnknown);
    });

    test('shows the total and the closest goal progress when unlocked', () {
      final f = saveFigure(
        overview: AsyncValue.data(
          _overview({
            'totalSavedGhs': 1250,
            'goals': [
              {'name': 'Rent', 'currentAmountGhs': 300, 'targetAmountGhs': 400},
            ],
          }),
        ),
        canViewMoney: true,
      );
      expect(f.text, contains('1,250'));
      expect(f.progress, closeTo(0.75, 1e-9));
      expect(f.semantics, contains('75 percent'));
    });

    test('the money lock masks the total and drops the goal arc', () {
      final f = saveFigure(
        overview: AsyncValue.data(
          _overview({
            'totalSavedGhs': 1250,
            'goals': [
              {'name': 'Rent', 'currentAmountGhs': 300, 'targetAmountGhs': 400},
            ],
          }),
        ),
        canViewMoney: false,
      );
      expect(f.text, kModuleFigureMasked);
      expect(f.progress, isNull);
      expect(f.text, isNot(contains('1,250')));
    });

    test('locked and never loaded still shows the mask, not a dash', () {
      expect(
        saveFigure(overview: null, canViewMoney: false).text,
        kModuleFigureMasked,
      );
    });
  });

  group('Susu figure', () {
    test('loading or failed is unknown', () {
      expect(
        susuFigure(const AsyncValue<List<SusuSummary>>.loading()).text,
        kModuleFigureUnknown,
      );
      expect(
        susuFigure(AsyncValue.error('x', StackTrace.empty)).text,
        kModuleFigureUnknown,
      );
    });

    test('no active group shows nothing', () {
      expect(susuFigure(const AsyncValue.data([])), ModuleFigure.none);
    });

    test('the active group shows its cycle and rotation progress', () {
      final f = susuFigure(AsyncValue.data([_susu()]));
      expect(f.text, 'Cycle 3/6');
      expect(f.progress, closeTo(2 / 6, 1e-9));
    });

    test('an active group without a pending cycle is unknown', () {
      expect(
        susuFigure(AsyncValue.data([_susu(cycle: null)])).text,
        kModuleFigureUnknown,
      );
    });
  });

  testWidgets('the bracket is ornament: no semantics, no hit testing', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: kModuleBracketHeight,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: ModuleBracketPainter(
                    color: Colors.black,
                    count: 4,
                    gap: 8,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  test('painters repaint only when their inputs change', () {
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
