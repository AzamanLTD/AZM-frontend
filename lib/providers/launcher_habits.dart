// =============================================================================
// AZAMAN — HOW THIS PERSON USES THE LAUNCHER
//
// Two small things kept on the phone:
//
//   * how many times the actions were opened by holding. A hold cannot be
//     seen, so a line above the launcher says it is there, until the person has
//     done it twice. After that the line never comes back.
//   * whether the actions also open with one tap. For somebody who cannot hold
//     a finger still: a tap goes Home as always, and a tap while already on
//     Home opens the actions.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class LauncherHabits {
  const LauncherHabits({
    this.loaded = false,
    this.holds = 0,
    this.oneTap = false,
  });

  /// False until the phone's own memory was read: nothing is claimed before.
  final bool loaded;
  final int holds;
  final bool oneTap;

  static const int learnedAfter = 2;

  /// Whether the line about holding is still needed.
  bool get teach => loaded && !oneTap && holds < learnedAfter;

  LauncherHabits copyWith({bool? loaded, int? holds, bool? oneTap}) =>
      LauncherHabits(
        loaded: loaded ?? this.loaded,
        holds: holds ?? this.holds,
        oneTap: oneTap ?? this.oneTap,
      );
}

class LauncherHabitsController extends StateNotifier<LauncherHabits> {
  LauncherHabitsController() : super(const LauncherHabits()) {
    _load();
  }

  static const _holdsKey = 'azaman_launcher_holds';
  static const _oneTapKey = 'azaman_launcher_one_tap';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      state = LauncherHabits(
        loaded: true,
        holds: (prefs.getInt(_holdsKey) ?? 0) + state.holds,
        oneTap: prefs.getBool(_oneTapKey) ?? state.oneTap,
      );
    } catch (e) {
      debugPrint('[Launcher] habits could not be read: $e');
    }
  }

  Future<void> openedByHolding() async {
    if (state.holds >= LauncherHabits.learnedAfter) return;
    state = state.copyWith(holds: state.holds + 1);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_holdsKey, state.holds);
  }

  Future<void> setOneTap(bool on) async {
    state = state.copyWith(oneTap: on);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_oneTapKey, on);
  }
}

final launcherHabitsProvider =
    StateNotifierProvider<LauncherHabitsController, LauncherHabits>(
      (ref) => LauncherHabitsController(),
    );
