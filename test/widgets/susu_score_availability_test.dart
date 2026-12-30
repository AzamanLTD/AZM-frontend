import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/screens/susu/susu_credit_score_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Groups extends SusuListNotifier {
  _Groups(this.rows);
  final List<SusuSummary>? rows;

  @override
  Future<List<SusuSummary>> build() async {
    if (rows == null) throw StateError('Offline');
    return rows!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  test('a missing retention setting is different from an explicit opt-out', () {
    for (final value in [true, false, null, 'true', 1]) {
      final member = SusuMemberView.fromJson({
        'userId': 7,
        if (value != null) 'autoRetainNextCycle': value,
      });
      expect(member.autoRetainNextCycle, value is bool ? value : isNull);
    }
  });
  const group = SusuSummary(
    id: '1',
    name: 'Market team',
    status: SusuStatus.completed,
    contributionUsdc: 1,
    frequency: SusuFrequency.daily,
    totalCycles: 4,
    myCycleSlot: 1,
    myStatus: SusuMemberStatus.active,
    myRole: 'MEMBER',
    nextCycle: null,
  );
  for (final rows in <List<SusuSummary>?>[
    null,
    [],
    [group],
  ]) {
    testWidgets(
      'group response of ${rows?.length} gives no estimated credit rating',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [susuListProvider.overrideWith(() => _Groups(rows))],
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const SusuCreditScoreScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('Score History'), findsNothing);
        expect(find.textContaining('priority Susu payouts'), findsNothing);
        expect(
          find.text('No Susu groups yet'),
          rows != null && rows.isEmpty ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Market team'),
          rows != null && rows.isNotEmpty ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('Try again'),
          rows == null ? findsOneWidget : findsNothing,
        );
      },
    );
  }
}
