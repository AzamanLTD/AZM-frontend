// lib/providers/sonar_preview_provider.dart
// =============================================================================
// AZAMAN — SONAR PREVIEW (Home top bar, owner direction 8 Dec 2026)
//
// The sonar button is shown to every unlocked member "so people know what we
// are building", even while beacon presence is not live (build gate or server
// flag off). In that mode a tap runs a short local sonar sweep — NO network
// request, NO Bluetooth, NO location — and then puts an honest Nearby card at
// the front of the reminder deck saying the feature is coming. It never
// pretends a store was found.
//
// Once presence is live the button switches to the real check and this
// provider is not used.
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long the preview sweep runs before the card appears.
const Duration kSonarPreviewSweep = Duration(milliseconds: 1600);

class SonarPreviewState {
  /// True while the rings are sweeping.
  final bool scanning;

  /// When the last sweep finished in this app session; null = never.
  final DateTime? lastSweepAt;

  const SonarPreviewState({this.scanning = false, this.lastSweepAt});
}

class SonarPreviewController extends StateNotifier<SonarPreviewState> {
  SonarPreviewController() : super(const SonarPreviewState());

  Timer? _timer;

  /// Starts a sweep; a tap during a sweep is ignored.
  void sweep({Duration duration = kSonarPreviewSweep}) {
    if (state.scanning) return;
    state = SonarPreviewState(scanning: true, lastSweepAt: state.lastSweepAt);
    _timer = Timer(duration, () {
      if (!mounted) return;
      state = SonarPreviewState(scanning: false, lastSweepAt: DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final sonarPreviewProvider =
    StateNotifierProvider<SonarPreviewController, SonarPreviewState>(
      (ref) => SonarPreviewController(),
    );

/// A one-shot request for the reminder deck to bring the card with this id
/// to the front. The deck clears it once honoured.
final reminderDeckFocusProvider = StateProvider<String?>((ref) => null);

/// The id of the preview card in the reminder deck.
const String kNearbyPreviewCardId = 'nearby-preview';
