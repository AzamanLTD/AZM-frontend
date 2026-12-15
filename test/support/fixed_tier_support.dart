// Pins the visual tier in a widget test, so a test states which of Full, Lite
// and Still it is exercising instead of depending on the benchmark.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_tier.dart';

class _FixedTier extends AzTierController {
  _FixedTier(this.tier);
  final AzTier tier;

  @override
  AzTierState build() => AzTierState(
    override: switch (tier) {
      AzTier.full => AzTierOverride.full,
      AzTier.lite => AzTierOverride.lite,
      AzTier.still => AzTierOverride.still,
    },
    loaded: true,
  );
}

/// Override for a ProviderScope: every widget resolves to [tier].
Override fixedTier(AzTier tier) =>
    azTierControllerProvider.overrideWith(() => _FixedTier(tier));
