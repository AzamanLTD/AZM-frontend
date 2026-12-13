// Labs: registry rules, default-off, persistence, server hook.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';

Future<ProviderContainer> _loaded([
  Map<String, Object> prefs = const {},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.listen(labsProvider, (_, _) {});
  // Let the first read finish.
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  return c;
}

void main() {
  group('registry', () {
    test('ids are unique, snake case, and described', () {
      final ids = kLabFlags.map((f) => f.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final f in kLabFlags) {
        expect(f.id, matches(RegExp(r'^[a-z][a-z0-9_]*$')));
        expect(f.name.trim(), isNotEmpty);
        expect(f.description.trim(), isNotEmpty);
      }
    });

    test('every flag defaults to off', () {
      for (final f in kLabFlags) {
        expect(f.defaultEnabled, isFalse, reason: f.id);
      }
    });

    test('no flag is about moving money', () {
      final money = RegExp(
        r'(pay|send|transfer|withdraw|top.?up|escrow|refund|limit|wallet|'
        r'cedi|usdc|unlock|pin|balance)',
        caseSensitive: false,
      );
      for (final f in kLabFlags) {
        expect(money.hasMatch(f.id), isFalse, reason: 'id ${f.id}');
        expect(money.hasMatch(f.name), isFalse, reason: 'name ${f.id}');
      }
    });

    test('labFlagById finds known ids and returns null otherwise', () {
      expect(labFlagById(LabIds.liveActivities)?.name, 'Live activities');
      expect(labFlagById('nope'), isNull);
    });
  });

  group('state', () {
    test('unknown until storage is read: off for code, null for the UI', () {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final s = c.read(labsProvider);
      expect(s.loaded, isFalse);
      expect(s.resolved(LabIds.liveActivities), isNull);
      expect(s.isEnabled(LabIds.liveActivities), isFalse);
      expect(s.enabledCount, isNull);
    });

    test('fresh install: everything off, count is 0 once loaded', () async {
      final c = await _loaded();
      final s = c.read(labsProvider);
      expect(s.loaded, isTrue);
      for (final f in kLabFlags) {
        expect(s.resolved(f.id), isFalse, reason: f.id);
      }
      expect(s.enabledCount, 0);
    });

    test('unregistered id is unknown, never on', () async {
      final c = await _loaded();
      expect(c.read(labsProvider).resolved('nope'), isNull);
      expect(c.read(labsProvider).isEnabled('nope'), isFalse);
    });
  });

  group('persistence', () {
    test('a choice is saved and read back by a new container', () async {
      final c = await _loaded();
      await c
          .read(labsProvider.notifier)
          .setEnabled(LabIds.liveActivities, true);
      expect(c.read(labEnabledProvider(LabIds.liveActivities)), isTrue);
      expect(c.read(labsProvider).enabledCount, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(kLabsKey)!), {
        LabIds.liveActivities: true,
      });

      // Same mock store, fresh container: simulates an app restart.
      final c2 = ProviderContainer();
      addTearDown(c2.dispose);
      c2.listen(labsProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c2.read(labsProvider).isEnabled(LabIds.liveActivities), isTrue);
      expect(c2.read(labsProvider).isEnabled(LabIds.newVisualEffects), isFalse);
    });

    test('turning a flag back off is saved too', () async {
      final c = await _loaded({
        kLabsKey: jsonEncode({LabIds.newVisualEffects: true}),
      });
      expect(c.read(labsProvider).isEnabled(LabIds.newVisualEffects), isTrue);
      await c
          .read(labsProvider.notifier)
          .setEnabled(LabIds.newVisualEffects, false);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(kLabsKey)!), {
        LabIds.newVisualEffects: false,
      });
    });

    test('corrupt or foreign stored data falls back to off', () async {
      for (final raw in ['not json', '[1,2]', '{"live_activities":"yes"}']) {
        final c = await _loaded({kLabsKey: raw});
        expect(c.read(labsProvider).loaded, isTrue, reason: raw);
        expect(c.read(labsProvider).enabledCount, 0, reason: raw);
      }
    });

    test('stored ids that are no longer registered are ignored', () async {
      final c = await _loaded({
        kLabsKey: jsonEncode({'retired_flag': true}),
      });
      expect(c.read(labsProvider).local, isEmpty);
    });

    test('setEnabled ignores unregistered ids and writes nothing', () async {
      final c = await _loaded();
      await c.read(labsProvider.notifier).setEnabled('nope', true);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kLabsKey), isNull);
    });

    test(
      'a choice made before the first read finishes is not overwritten',
      () async {
        SharedPreferences.setMockInitialValues({
          kLabsKey: jsonEncode({LabIds.liveActivities: false}),
        });
        final c = ProviderContainer();
        addTearDown(c.dispose);
        c.listen(labsProvider, (_, _) {});
        final done = c
            .read(labsProvider.notifier)
            .setEnabled(LabIds.liveActivities, true);
        await done;
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(labsProvider).isEnabled(LabIds.liveActivities), isTrue);
      },
    );
  });

  group('server override hook', () {
    test('server value beats the saved choice, both ways', () async {
      final c = await _loaded();
      final n = c.read(labsProvider.notifier);
      await n.setEnabled(LabIds.liveActivities, true);
      n.applyServerOverrides({
        LabIds.liveActivities: false,
        LabIds.newVisualEffects: true,
      });
      final s = c.read(labsProvider);
      expect(s.isEnabled(LabIds.liveActivities), isFalse);
      expect(s.isEnabled(LabIds.newVisualEffects), isTrue);
      expect(s.isServerControlled(LabIds.liveActivities), isTrue);
      expect(s.isServerControlled(LabIds.redesignPreviews), isFalse);
    });

    test('member cannot change a server-controlled flag', () async {
      final c = await _loaded();
      final n = c.read(labsProvider.notifier);
      n.applyServerOverrides({LabIds.liveActivities: false});
      await n.setEnabled(LabIds.liveActivities, true);
      expect(c.read(labsProvider).isEnabled(LabIds.liveActivities), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kLabsKey), isNull);
    });

    test('clearing overrides returns control to the member', () async {
      final c = await _loaded();
      final n = c.read(labsProvider.notifier);
      await n.setEnabled(LabIds.liveActivities, true);
      n.applyServerOverrides({LabIds.liveActivities: false});
      n.applyServerOverrides({});
      expect(c.read(labsProvider).isEnabled(LabIds.liveActivities), isTrue);
    });

    test('unknown server ids are dropped', () async {
      final c = await _loaded();
      c.read(labsProvider.notifier).applyServerOverrides({'nope': true});
      expect(c.read(labsProvider).server, isEmpty);
    });
  });
}
