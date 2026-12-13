// Labs screen and the Settings entry.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/screens/labs_screen.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: LabsScreen()),
    ),
  );
  return container;
}

void main() {
  testWidgets('shows "—" and no switches until storage is read', (t) async {
    await _pump(t);
    // First frame: not loaded yet.
    for (final f in kLabFlags) {
      expect(find.byKey(ValueKey('lab-unknown-${f.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('lab-toggle-${f.id}')), findsNothing);
    }
    await t.pumpAndSettle();
    for (final f in kLabFlags) {
      expect(find.byKey(ValueKey('lab-unknown-${f.id}')), findsNothing);
      expect(find.byKey(ValueKey('lab-toggle-${f.id}')), findsOneWidget);
    }
  });

  testWidgets('lists every flag with name and description, all off', (t) async {
    final c = await _pump(t);
    await t.pumpAndSettle();
    for (final f in kLabFlags) {
      expect(find.text(f.name), findsOneWidget);
      expect(find.text(f.description), findsOneWidget);
      expect(c.read(labsProvider).isEnabled(f.id), isFalse);
    }
  });

  testWidgets('tapping a switch turns the flag on and saves it', (t) async {
    final c = await _pump(t);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('lab-toggle-live_activities')));
    await t.pumpAndSettle();
    expect(c.read(labsProvider).isEnabled(LabIds.liveActivities), isTrue);
    expect(c.read(labsProvider).isEnabled(LabIds.newVisualEffects), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kLabsKey), contains('live_activities'));
  });

  testWidgets('a server-controlled flag says so and cannot be flipped', (
    t,
  ) async {
    final c = await _pump(t);
    await t.pumpAndSettle();
    c.read(labsProvider.notifier).applyServerOverrides({
      LabIds.liveActivities: false,
    });
    await t.pumpAndSettle();
    expect(find.text('Set by Azaman'), findsOneWidget);
    await t.tap(
      find.byKey(const ValueKey('lab-toggle-live_activities')),
      warnIfMissed: false,
    );
    await t.pumpAndSettle();
    expect(c.read(labsProvider).isEnabled(LabIds.liveActivities), isFalse);
  });

  testWidgets('saved choice shows as on after a restart', (t) async {
    final c = await _pump(t, prefs: {kLabsKey: '{"redesign_previews":true}'});
    await t.pumpAndSettle();
    expect(c.read(labsProvider).isEnabled(LabIds.redesignPreviews), isTrue);
    expect(c.read(labsProvider).enabledCount, 1);
  });
}
