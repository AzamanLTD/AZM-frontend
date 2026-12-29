import 'package:azaman/widgets/az_logo_refresh_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _screen(RefreshCallback onRefresh, {int rows = 30}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: AzLogoRefreshIndicator(
        onRefresh: onRefresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          itemExtent: 72,
          itemCount: rows,
          itemBuilder: (_, i) => Text('Row $i'),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('shortening a list during a fling never starts another refresh', (
    tester,
  ) async {
    var calls = 0;
    Future<void> refresh() async {
      calls++;
    }

    await tester.pumpWidget(_screen(refresh));
    await tester.fling(find.byType(ListView), const Offset(0, -300), 1600);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(_screen(refresh, rows: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(calls, 0);
    expect(find.text('Row 0'), findsOneWidget);
  });

  for (final leave in [false, true]) {
    testWidgets(
      leave
          ? 'leaving during the entrance cancels the refresh'
          : 'a deliberate pull triggers only one refresh',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          _screen(() async {
            calls++;
          }),
        );
        await tester.drag(find.byType(ListView), const Offset(0, 230));
        await tester.pump();
        if (leave) await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        expect(calls, leave ? 0 : 1);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 350));
        expect(calls, leave ? 0 : 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
