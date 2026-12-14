// The pouch preview is reachable only from Labs, only with "New visual
// effects" on, and shows no figure.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/screens/labs_screen.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:azaman/widgets/pouch/az_pouch.dart';

Future<void> _pump(WidgetTester t, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  // The flag list grows as flags are added; a tall surface keeps every row (and
  // the entry under them) built in this lazily laid-out list.
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [azTiltSourceProvider.overrideWithValue(const NoTiltSource())],
      child: const MaterialApp(home: LabsScreen()),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  const entry = ValueKey('lab-open-pouch-preview');

  testWidgets('no entry while the flag is off (the default)', (t) async {
    await _pump(t, {});
    expect(find.byKey(entry), findsNothing);
  });

  testWidgets('entry appears with the flag on and opens the pouch', (t) async {
    await _pump(t, {kLabsKey: '{"${LabIds.newVisualEffects}":true}'});
    expect(find.byKey(entry), findsOneWidget);
    await t.tap(find.byKey(entry));
    await t.pumpAndSettle();
    expect(find.byType(AzPouch), findsOneWidget);
    // No digits anywhere on the preview: it never shows a figure.
    final texts = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '');
    for (final s in texts) {
      expect(RegExp(r'\d').hasMatch(s), isFalse, reason: s);
    }
  });
}
