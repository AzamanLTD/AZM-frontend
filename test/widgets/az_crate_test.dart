import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/widgets/az_crate.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clicks = <String>[];
  setUp(() {
    clicks.clear();
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(400, 800);
    view.devicePixelRatio = 1;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            clicks.add(call.arguments as String);
          }
          return null;
        });
  });

  Widget host({
    required AzCrateController controller,
    bool reduced = false,
    void Function(int, String)? onSelected,
    bool Function(String)? isSelectable,
    bool chooseOnTap = false,
  }) {
    return MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        disableAnimations: reduced,
      ),
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: AzCrate<String>(
              items: const ['a', 'b', 'c', 'd', 'e'],
              controller: controller,
              onSelected: onSelected,
              isSelectable: isSelectable,
              chooseOnTap: chooseOnTap,
              itemBuilder: (context, item, state) => SizedBox(
                key: ValueKey('item-$item'),
                width: 160,
                height: 160,
                child: Text(item),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Matrix4? transformOf(WidgetTester tester, String item) {
    final finder = find.ancestor(
      of: find.byKey(ValueKey('item-$item')),
      matching: find.byKey(const ValueKey('az-crate-lean')),
    );
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<Transform>(finder.first).transform;
  }

  group('AzMotionTokens', () {
    test('defaults match the shared scale and reuse MotionTokens curves', () {
      const t = AzMotionTokens.defaults;
      expect(t.fast, const Duration(milliseconds: 150));
      expect(t.base, const Duration(milliseconds: 250));
      expect(t.slow, const Duration(milliseconds: 400));
      expect(t.page, const Duration(milliseconds: 550));
      expect(t.stagger, const Duration(milliseconds: 60));
      expect(t.staggerAt(3), const Duration(milliseconds: 180));
      expect(t.staggerAt(40), const Duration(milliseconds: 480));
      expect(t.overshoot, Curves.easeOutBack);
    });

    testWidgets('a screen can override them for its subtree', (tester) async {
      late AzMotionTokens seen;
      await tester.pumpWidget(
        AzMotionTokensScope(
          tokens: AzMotionTokens.defaults.copyWith(
            page: const Duration(milliseconds: 700),
          ),
          child: Builder(
            builder: (context) {
              seen = AzMotion.tokens(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen.page, const Duration(milliseconds: 700));
      expect(seen.base, const Duration(milliseconds: 250));
    });
  });

  group('AzCrate', () {
    testWidgets('centre item is face-on and side items lean', (tester) async {
      final c = AzCrateController(initialIndex: 2);
      await tester.pumpWidget(host(controller: c));
      await tester.pump();

      final centre = transformOf(tester, 'c')!;
      expect(centre.getRotation().entry(0, 0), closeTo(1, 1e-6));
      final side = transformOf(tester, 'd')!;
      expect(side.getRotation().entry(0, 0), lessThan(0.95));
    });

    testWidgets('a drag springs to the nearest item with a click', (
      tester,
    ) async {
      final c = AzCrateController();
      await tester.pumpWidget(host(controller: c));
      await tester.drag(find.byType(PageView), const Offset(-180, 0));
      await tester.pumpAndSettle();

      expect(c.focusedIndex, greaterThan(0));
      expect(c.page, c.focusedIndex.toDouble());
      expect(clicks, contains('HapticFeedbackType.selectionClick'));
    });

    testWidgets('tapping a side item centres it without choosing', (
      tester,
    ) async {
      final c = AzCrateController(initialIndex: 1);
      int? chosen;
      await tester.pumpWidget(
        host(controller: c, onSelected: (i, _) => chosen = i),
      );
      // Item c peeks in at the right edge.
      await tester.tapAt(const Offset(380, 400));
      await tester.pumpAndSettle();
      expect(c.focusedIndex, 2);
      expect(chosen, isNull);
    });

    testWidgets('chooseOnTap: one tap on a side item centres and chooses', (
      tester,
    ) async {
      final c = AzCrateController(initialIndex: 1);
      int? chosen;
      await tester.pumpWidget(
        host(
          controller: c,
          chooseOnTap: true,
          onSelected: (i, _) => chosen = i,
          isSelectable: (s) => s != 'a',
        ),
      );
      await tester.tapAt(const Offset(380, 400));
      await tester.pumpAndSettle();
      expect(chosen, 2);
      expect(c.focusedIndex, 2);

      // An item that cannot be chosen is only centred.
      c.clearSelection();
      await tester.pumpAndSettle();
      chosen = null;
      c.jumpTo(1);
      await tester.pump();
      await tester.tapAt(const Offset(20, 400));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      expect(c.focusedIndex, 0);
    });

    testWidgets('choosing the centre item clears the others away', (
      tester,
    ) async {
      final c = AzCrateController(initialIndex: 1);
      int? chosen;
      await tester.pumpWidget(
        host(controller: c, onSelected: (i, _) => chosen = i),
      );
      await tester.tap(find.text('b'));
      await tester.pumpAndSettle();

      expect(chosen, 1);
      expect(c.selectedIndex, 1);
      final faded = tester.widget<Opacity>(
        find.ancestor(of: find.text('c'), matching: find.byType(Opacity)),
      );
      expect(faded.opacity, 0);

      c.clearSelection();
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: find.text('c'), matching: find.byType(Opacity)),
        findsNothing,
      );
    });

    testWidgets('unselectable items can be browsed but not chosen', (
      tester,
    ) async {
      final c = AzCrateController(initialIndex: 1);
      int? chosen;
      await tester.pumpWidget(
        host(
          controller: c,
          onSelected: (i, _) => chosen = i,
          isSelectable: (s) => s != 'b',
        ),
      );
      await tester.tap(find.text('b'));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      expect(c.selectedIndex, isNull);
    });

    testWidgets('reduced motion: flat, instant settle, instant clear', (
      tester,
    ) async {
      final c = AzCrateController(initialIndex: 2);
      int? chosen;
      await tester.pumpWidget(
        host(controller: c, reduced: true, onSelected: (i, _) => chosen = i),
      );
      await tester.pump();
      expect(transformOf(tester, 'd'), isNull);

      // Let go part-way: the crate lands on a whole item in the next frame,
      // with no ballistic travel.
      await tester.drag(find.byType(PageView), const Offset(-100, 0));
      await tester.pump();
      await tester.pump();
      expect(c.page, c.page.roundToDouble());
      expect(tester.hasRunningAnimations, isFalse);

      await tester.tap(find.text(['a', 'b', 'c', 'd', 'e'][c.focusedIndex]));
      await tester.pump();
      expect(chosen, c.focusedIndex);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
