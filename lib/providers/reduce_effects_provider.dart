// =============================================================================
// AZAMAN — "REDUCE EFFECTS" PREFERENCE
//
// One member-owned switch that turns the glass chrome (bottom nav, + launcher)
// into plain opaque surfaces: no backdrop blur, no translucency, no sheen.
// It exists for members whose phones struggle with blur, and for anyone who
// simply reads a solid surface more easily.
//
// Stored locally in SharedPreferences. It is NOT a motion setting: motion has
// its own tri-state control in the sensory preferences. The glass tier rule
// that reads this flag lives in `lib/widgets/glass/az_glass_tier.dart`.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReduceEffectsNotifier extends Notifier<bool> {
  /// Preference key. `az_` prefix, like the sensory family.
  static const kKey = 'az_reduce_effects';

  @override
  bool build() {
    // Off until the stored value is read. Off is the shipped default, so the
    // first frame never shows a state the member did not choose.
    _load();
    return false;
  }

  /// Set once the member flips the switch, so a slow initial read can never
  /// overwrite a choice made after it started.
  bool _chosen = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getBool(kKey);
    if (_chosen) return;
    if (stored != null && stored != state) state = stored;
  }

  Future<void> set(bool value) async {
    _chosen = true;
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kKey, value);
  }
}

/// True when the member has asked for solid chrome instead of glass.
final reduceEffectsProvider = NotifierProvider<ReduceEffectsNotifier, bool>(
  ReduceEffectsNotifier.new,
);
