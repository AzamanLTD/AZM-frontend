// The Susu circle hero counts only cycles the server has paid out, reads
// unknown totals as a dash, and shows the members as faces, never as a count
// it cannot back.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/susu/susu_circle_hero.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

SusuCycleView _cycle(int n, SusuCycleStatus status) => SusuCycleView(
  id: 'c$n',
  cycleNumber: n,
  scheduledRunAt: DateTime(2026, 12, n),
  status: status,
  payoutUserId: n,
  paidOutAt: status == SusuCycleStatus.paidOut ? DateTime(2026, 12, n) : null,
  escrowDivertedAt: null,
  payoutAmount: null,
  graceUntil: null,
);

SusuMemberView _member(
  int id,
  String name, {
  SusuMemberStatus status = SusuMemberStatus.active,
  String? avatar,
}) => SusuMemberView(
  susuMemberId: 'm$id',
  userId: id,
  displayName: name,
  avatar: avatar,
  cycleSlot: id,
  status: status,
  role: 'MEMBER',
);

SusuDetail _susu({
  int totalCycles = 4,
  SusuStatus status = SusuStatus.active,
}) => SusuDetail(
  id: 's1',
  name: 'Circle',
  status: status,
  contributionUsdc: 10,
  frequency: SusuFrequency.weekly,
  totalCycles: totalCycles,
  contractVersion: null,
  contractHash: null,
  activatedAt: null,
  completedAt: null,
  frozenAt: null,
  frozenReason: null,
  initiator: null,
  members: const [],
  cycles: const [],
);

Future<void> _pump(
  WidgetTester tester, {
  required SusuDetail susu,
  required List<SusuMemberView> members,
  required List<SusuCycleView> cycles,
}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            final tone = AzTwoTone.of(ref.watch(themeProvider));
            return Scaffold(
              backgroundColor: tone.upperFill,
              body: SingleChildScrollView(
                child: SusuCircleHero(
                  susu: susu,
                  members: members,
                  cycles: cycles,
                  tone: tone,
                  meUserId: 2,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'azaman_theme': 1});
  });

  test('only cycles the server paid out count', () {
    expect(
      susuPaidCycles([
        _cycle(1, SusuCycleStatus.paidOut),
        _cycle(2, SusuCycleStatus.collecting),
        _cycle(3, SusuCycleStatus.defaulted),
        _cycle(4, SusuCycleStatus.pending),
        _cycle(5, SusuCycleStatus.paidOut),
      ]),
      2,
    );
    expect(susuPaidCycles(const []), 0);
  });

  testWidgets('the ring says how many cycles paid out of the total', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      susu: _susu(totalCycles: 4),
      members: [_member(1, 'Ama'), _member(2, 'Kofi')],
      cycles: [
        _cycle(1, SusuCycleStatus.paidOut),
        _cycle(2, SusuCycleStatus.paidOut),
        _cycle(3, SusuCycleStatus.collecting),
        _cycle(4, SusuCycleStatus.pending),
      ],
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.text('of 4 paid'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('2 of 4 cycles paid out')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('an unknown cycle count reads as a dash, never zero', (
    tester,
  ) async {
    await _pump(
      tester,
      susu: _susu(totalCycles: 0),
      members: const [],
      cycles: const [],
    );
    expect(find.text('—'), findsWidgets);
    expect(find.text('of 0 paid'), findsNothing);
    expect(find.text('Cycles not set yet'), findsOneWidget);
    expect(
      find.text('Members appear once the circle is active.'),
      findsOneWidget,
    );
  });

  testWidgets('members stand as faces, with a +N for the rest', (tester) async {
    await _pump(
      tester,
      susu: _susu(),
      members: [for (var i = 1; i <= 9; i++) _member(i, 'Member$i')],
      cycles: const [],
    );
    expect(find.byKey(const ValueKey('susu-faces')), findsOneWidget);
    expect(find.text('+2'), findsOneWidget);
    expect(find.text('M'), findsNWidgets(7));
  });

  testWidgets('a member with a picture shows it, not the initial', (
    tester,
  ) async {
    await _pump(
      tester,
      susu: _susu(),
      members: [
        _member(1, 'Ama', avatar: 'art:person:woman:1'),
        _member(2, 'Kofi'),
      ],
      cycles: const [],
    );
    expect(find.text('A'), findsNothing);
    expect(find.text('K'), findsOneWidget);
  });

  testWidgets('removed members are not shown', (tester) async {
    await _pump(
      tester,
      susu: _susu(),
      members: [
        _member(1, 'Ama'),
        _member(2, 'Kofi', status: SusuMemberStatus.removed),
      ],
      cycles: const [],
    );
    expect(find.text('A'), findsOneWidget);
    expect(find.text('K'), findsNothing);
  });

  testWidgets('the status word is the server status, with the frequency', (
    tester,
  ) async {
    await _pump(
      tester,
      susu: _susu(status: SusuStatus.frozenDispute),
      members: const [],
      cycles: const [],
    );
    expect(find.textContaining('Frozen'), findsOneWidget);
  });
}
