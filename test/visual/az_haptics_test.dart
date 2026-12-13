import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_haptics.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeBackend implements AzHapticBackend {
  final List<String> log = [];
  @override
  Future<void> beat(AzBeat beat) async => log.add('beat:${beat.name}');
  @override
  Future<void> wait(Duration d) async => log.add('wait:${d.inMilliseconds}');
}

void main() {
  late FakeBackend fake;

  setUp(() {
    fake = FakeBackend();
    AzHaptics.backend = fake;
    AzSensory.hapticsEnabled = true;
  });

  tearDown(() {
    AzHaptics.backend = const AzamanHapticBackend();
    AzSensory.hapticsEnabled = true;
  });

  test('the table covers every material x touch', () {
    for (final m in AzMaterial.values) {
      for (final t in AzTouch.values) {
        final steps = azHapticTable[m]?[t];
        expect(steps, isNotNull, reason: '$m/$t');
        expect(steps, isNotEmpty, reason: '$m/$t');
        expect(steps!.first.afterMs, 0, reason: '$m/$t starts immediately');
        var prev = 0;
        for (final s in steps) {
          expect(
            s.afterMs,
            greaterThanOrEqualTo(prev),
            reason: '$m/$t in order',
          );
          prev = s.afterMs;
        }
      }
    }
  });

  test('materials feel different from each other for a tap', () {
    final taps = {
      for (final m in AzMaterial.values)
        m: azHapticTable[m]![AzTouch.tap]!.map((s) => s.beat).toList(),
    };
    expect(taps[AzMaterial.metal], [AzBeat.heavy]);
    expect(taps[AzMaterial.paper], [AzBeat.selection]);
    expect(taps[AzMaterial.wood], [AzBeat.medium]);
    expect(taps[AzMaterial.leather], [AzBeat.light]);
  });

  test('every table entry plays exactly the beats it lists', () async {
    for (final m in AzMaterial.values) {
      for (final t in AzTouch.values) {
        fake.log.clear();
        await AzHaptics.play(m, t);
        final beats = fake.log.where((e) => e.startsWith('beat:')).toList();
        final expected = azHapticTable[m]![t]!
            .map((s) => 'beat:${s.beat.name}')
            .toList();
        expect(beats, expected, reason: '$m/$t');
      }
    }
  });

  test('gaps between beats are the difference of their offsets', () async {
    await AzHaptics.play(AzMaterial.leather, AzTouch.success);
    expect(fake.log, ['beat:medium', 'wait:70', 'beat:light']);
    fake.log.clear();
    await AzHaptics.play(AzMaterial.metal, AzTouch.tap);
    expect(fake.log, ['beat:heavy']);
  });

  test('plays nothing when haptics are switched off', () async {
    AzSensory.hapticsEnabled = false;
    await AzHaptics.play(AzMaterial.metal, AzTouch.error);
    expect(fake.log, isEmpty);
  });

  test('stops a running pattern if haptics are switched off mid-way', () async {
    final backend = _SwitchOffAfterFirstWait();
    AzHaptics.backend = backend;
    await AzHaptics.play(AzMaterial.metal, AzTouch.error);
    expect(backend.log, ['beat:heavy', 'wait:70']);
  });

  test(
    'the default backend goes through AzamanHaptics and its switch',
    () async {
      // With haptics off, the default backend's beats are no-ops too.
      AzHaptics.backend = const AzamanHapticBackend();
      AzSensory.hapticsEnabled = false;
      for (final b in AzBeat.values) {
        await const AzamanHapticBackend().beat(b); // must not throw
      }
    },
  );
}

class _SwitchOffAfterFirstWait extends FakeBackend {
  @override
  Future<void> wait(Duration d) async {
    log.add('wait:${d.inMilliseconds}');
    AzSensory.hapticsEnabled = false;
  }
}
