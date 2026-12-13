// =============================================================================
// AZAMAN MATERIAL HAPTICS  (plan U.1)
//
// What a thing feels like when you touch it: 5 materials x 5 touches.
// Built on [AzamanHaptics], so the global haptics switch in Settings
// (AzSensory.hapticsEnabled) is respected. Only Flutter's built-in
// HapticFeedback (through AzamanHaptics) is used; custom waveforms (.ahap on
// iOS, VibrationEffect on Android) are a follow-up and need native code.
// =============================================================================

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';

enum AzMaterial { leather, paper, glass, wood, metal }

enum AzTouch { tap, press, release, success, error }

/// The four beats the platform gives us.
enum AzBeat { selection, light, medium, heavy }

/// One beat, fired [afterMs] after the start of the pattern.
class AzHapticStep {
  const AzHapticStep(this.beat, [this.afterMs = 0]);
  final AzBeat beat;
  final int afterMs;
}

/// Where beats go. The default goes through [AzamanHaptics]; tests use a fake.
abstract class AzHapticBackend {
  Future<void> beat(AzBeat beat);
  Future<void> wait(Duration d);
}

class AzamanHapticBackend implements AzHapticBackend {
  const AzamanHapticBackend();

  @override
  Future<void> beat(AzBeat beat) {
    switch (beat) {
      case AzBeat.selection:
        return AzamanHaptics.toggle();
      case AzBeat.light:
        return AzamanHaptics.nav();
      case AzBeat.medium:
        return AzamanHaptics.confirm();
      case AzBeat.heavy:
        return AzamanHaptics.commit();
    }
  }

  @override
  Future<void> wait(Duration d) => Future<void>.delayed(d);
}

/// The whole vocabulary, one row per material, one entry per touch.
///
///  leather — soft, rounded: low beats, a gentle settle
///  paper   — dry, light: selection ticks, never heavy
///  glass   — crisp and clean: a sharp light beat, a fine tick after
///  wood    — a knock: mid-weight, short gap
///  metal   — a clink: heavy then light ring
const Map<AzMaterial, Map<AzTouch, List<AzHapticStep>>> azHapticTable = {
  AzMaterial.leather: {
    AzTouch.tap: [AzHapticStep(AzBeat.light)],
    AzTouch.press: [AzHapticStep(AzBeat.medium)],
    AzTouch.release: [AzHapticStep(AzBeat.light)],
    AzTouch.success: [
      AzHapticStep(AzBeat.medium),
      AzHapticStep(AzBeat.light, 70),
    ],
    AzTouch.error: [
      AzHapticStep(AzBeat.heavy),
      AzHapticStep(AzBeat.heavy, 110),
    ],
  },
  AzMaterial.paper: {
    AzTouch.tap: [AzHapticStep(AzBeat.selection)],
    AzTouch.press: [AzHapticStep(AzBeat.selection)],
    AzTouch.release: [AzHapticStep(AzBeat.selection)],
    AzTouch.success: [
      AzHapticStep(AzBeat.selection),
      AzHapticStep(AzBeat.light, 50),
    ],
    AzTouch.error: [
      AzHapticStep(AzBeat.medium),
      AzHapticStep(AzBeat.medium, 90),
    ],
  },
  AzMaterial.glass: {
    AzTouch.tap: [AzHapticStep(AzBeat.light)],
    AzTouch.press: [AzHapticStep(AzBeat.light)],
    AzTouch.release: [AzHapticStep(AzBeat.selection)],
    AzTouch.success: [
      AzHapticStep(AzBeat.light),
      AzHapticStep(AzBeat.selection, 40),
    ],
    AzTouch.error: [AzHapticStep(AzBeat.heavy), AzHapticStep(AzBeat.light, 60)],
  },
  AzMaterial.wood: {
    AzTouch.tap: [AzHapticStep(AzBeat.medium)],
    AzTouch.press: [AzHapticStep(AzBeat.medium)],
    AzTouch.release: [AzHapticStep(AzBeat.light)],
    AzTouch.success: [
      AzHapticStep(AzBeat.medium),
      AzHapticStep(AzBeat.medium, 80),
    ],
    AzTouch.error: [
      AzHapticStep(AzBeat.heavy),
      AzHapticStep(AzBeat.medium, 80),
    ],
  },
  AzMaterial.metal: {
    AzTouch.tap: [AzHapticStep(AzBeat.heavy)],
    AzTouch.press: [AzHapticStep(AzBeat.heavy)],
    AzTouch.release: [AzHapticStep(AzBeat.light)],
    AzTouch.success: [
      AzHapticStep(AzBeat.heavy),
      AzHapticStep(AzBeat.light, 60),
    ],
    AzTouch.error: [AzHapticStep(AzBeat.heavy), AzHapticStep(AzBeat.heavy, 70)],
  },
};

class AzHaptics {
  const AzHaptics._();

  /// Replaced in tests.
  static AzHapticBackend backend = const AzamanHapticBackend();

  /// Plays what [touch] feels like on [material]. Does nothing when the user
  /// has turned haptics off, and stops a running pattern if they do.
  static Future<void> play(AzMaterial material, AzTouch touch) async {
    if (!AzSensory.hapticsEnabled) return;
    final steps = azHapticTable[material]![touch]!;
    var elapsed = 0;
    for (final s in steps) {
      final gap = s.afterMs - elapsed;
      if (gap > 0) {
        await backend.wait(Duration(milliseconds: gap));
        if (!AzSensory.hapticsEnabled) return;
      }
      elapsed = s.afterMs;
      await backend.beat(s.beat);
    }
  }
}
