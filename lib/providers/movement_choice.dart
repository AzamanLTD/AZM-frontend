// =============================================================================
// HOW MUCH MOVES — one choice over the three stored switches it replaces.
//
// The app already reads three stores: the visual level, the reduced-motion
// override and the solid-bars switch. People had three controls that partly
// undid each other. One choice now writes all three, and what was stored
// before reads as the choice it amounted to.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_tier.dart';

/// The choice the stored values amount to.
AzTierOverride movementOf({
  required AzTierOverride level,
  required bool? reduceMotion,
  required bool solidBars,
}) {
  if (reduceMotion == true || level == AzTierOverride.still) {
    return AzTierOverride.still;
  }
  if (level == AzTierOverride.lite || solidBars) return AzTierOverride.lite;
  if (level == AzTierOverride.full || reduceMotion == false) {
    return AzTierOverride.full;
  }
  return AzTierOverride.auto;
}

final movementProvider = Provider<AzTierOverride>(
  (ref) => movementOf(
    level: ref.watch(azTierControllerProvider).override,
    reduceMotion: ref.watch(sensoryProvider).prefs.forceReduceMotion,
    solidBars: ref.watch(reduceEffectsProvider),
  ),
);

/// Full moves even when the phone asks for less, because it was picked here.
/// Lite and Auto still go quiet when the phone asks.
Future<void> setMovement(WidgetRef ref, AzTierOverride choice) async {
  await Future.wait([
    ref.read(azTierControllerProvider.notifier).setOverride(choice),
    ref.read(sensoryProvider).setForceReduceMotion(switch (choice) {
      AzTierOverride.still => true,
      AzTierOverride.full => false,
      AzTierOverride.auto || AzTierOverride.lite => null,
    }),
    ref.read(reduceEffectsProvider.notifier).set(choice == AzTierOverride.lite),
  ]);
}
