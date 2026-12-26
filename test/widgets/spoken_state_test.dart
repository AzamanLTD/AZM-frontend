// What the shared controls say to somebody who cannot see them.

import 'package:azaman/widgets/animated_rating_stars.dart';
import 'package:azaman/widgets/az_choice.dart';
import 'package:azaman/widgets/az_icon_tap.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/filter_chip_bar.dart';
import 'package:azaman/widgets/rating_stars.dart';
import 'package:azaman/widgets/slide_to_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      home: Scaffold(body: Center(child: child)),
    ),
  ),
);

void _tapAloud(WidgetTester tester, Finder finder) {
  final node = tester.getSemantics(finder);
  tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
    node.id,
    SemanticsAction.tap,
  );
}

void main() {
  testWidgets('a tappable picture has a name, a state and a 44 target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await _pump(
      tester,
      AzIconTap(
        label: 'Save Corner Kitchen',
        selected: true,
        onTap: () => taps++,
        child: const Icon(Icons.bookmark, size: 18),
      ),
    );
    expect(
      tester.getSemantics(find.byType(AzIconTap)),
      isSemantics(
        label: 'Save Corner Kitchen',
        isButton: true,
        isSelected: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(tester.getSize(find.byType(AzIconTap)), const Size(44, 44));
    await tester.tap(find.byType(AzIconTap));
    _tapAloud(tester, find.byType(AzIconTap));
    expect(taps, 2);
    handle.dispose();
  });

  testWidgets('a choice says whether it is the picked one', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      AzChoice(
        selected: false,
        value: 'Held',
        child: GestureDetector(onTap: () {}, child: const Text('4A')),
      ),
    );
    expect(
      tester.getSemantics(find.byType(AzChoice)),
      isSemantics(
        label: '4A',
        value: 'Held',
        isButton: true,
        hasSelectedState: true,
        isSelected: false,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('filter chips say which one is picked', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      FilterChipBar(
        labels: const ['All', 'Open now'],
        selectedIndex: 1,
        onSelected: (_) {},
      ),
    );
    expect(
      tester.getSemantics(find.text('Open now')),
      isSemantics(label: 'Open now', isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.text('All')),
      isSemantics(label: 'All', hasSelectedState: true, isSelected: false),
    );
    handle.dispose();
  });

  testWidgets('an unread badge says the real number', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const ChatUnreadBadge(count: 120, entrance: false));
    expect(find.text('99+'), findsOneWidget);
    expect(find.bySemanticsLabel('120 unread'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('stars are spoken once, as a number', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const Column(
        children: [
          RatingStars(rating: 4.5),
          AnimatedRatingStars(rating: 3),
          RatingStars(rating: 0),
        ],
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.bySemanticsLabel('Rated 4.5 out of 5'), findsOneWidget);
    expect(find.bySemanticsLabel('Rated 3.0 out of 5'), findsOneWidget);
    expect(find.bySemanticsLabel('No ratings yet'), findsOneWidget);
    handle.dispose();
  });

  group('the slider', () {
    Widget slider({
      required VoidCallback onConfirmed,
      bool enabled = true,
      bool isLoading = false,
    }) => SlideToConfirm(
      readersMayConfirm: true,
      text: 'Slide to send',
      backgroundColor: Colors.white,
      thumbColor: Colors.black,
      enabled: enabled,
      isLoading: isLoading,
      onConfirmed: onConfirmed,
    );

    testWidgets('can be confirmed without dragging, once', (tester) async {
      final handle = tester.ensureSemantics();
      var confirmed = 0;
      await _pump(tester, slider(onConfirmed: () => confirmed++));
      final finder = find.text('Slide to send');
      expect(
        tester.getSemantics(finder),
        isSemantics(
          label: 'Slide to send',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      _tapAloud(tester, finder);
      await tester.pump();
      expect(confirmed, 1);
      expect(
        tester.getSemantics(finder),
        isSemantics(isEnabled: false, hasTapAction: false),
      );
      handle.dispose();
    });

    testWidgets('caught on its way back it stays under the finger', (
      tester,
    ) async {
      var confirmed = 0;
      await _pump(tester, slider(onConfirmed: () => confirmed++));
      final bar = tester.getRect(find.byType(SlideToConfirm));
      final thumb = find.descendant(
        of: find.byType(SlideToConfirm),
        matching: find.byType(Icon),
      );
      await tester.drag(thumb, Offset(bar.width * .6, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final finger = await tester.startGesture(tester.getCenter(thumb));
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(Offset(bar.width, 0));
      await tester.pump(const Duration(milliseconds: 400));
      await finger.up();
      await tester.pumpAndSettle();
      expect(confirmed, 1);
    });

    testWidgets('a plain touch still does not confirm', (tester) async {
      var confirmed = 0;
      await _pump(tester, slider(onConfirmed: () => confirmed++));
      await tester.tap(find.byType(SlideToConfirm));
      await tester.pump();
      expect(confirmed, 0);
    });

    testWidgets('offers no tap while it is off or working', (tester) async {
      final handle = tester.ensureSemantics();
      for (final s in [
        slider(onConfirmed: () {}, enabled: false),
        slider(onConfirmed: () {}, isLoading: true),
      ]) {
        await _pump(tester, s);
        expect(
          tester.getSemantics(find.text('Slide to send')),
          isSemantics(
            label: 'Slide to send',
            isEnabled: false,
            hasTapAction: false,
          ),
        );
      }
      handle.dispose();
    });
  });
}
