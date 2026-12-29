// =============================================================================
// THE OPENING PLAYS AS IT WAS DESIGNED
//
// From a cold start until Home stands still, and again from the sign-in page
// after signing out, the app moves fully: the logo, the first pages, the deck
// of cards and the card that flies home.
//
// An Android phone may say "no animations" because of a battery mode or a
// developer setting nobody remembers, so during the opening that word is not
// followed ([AzSensory.phoneAsks]). Somebody who needs less movement has it
// one tap away ([LessMovementLink]), and what they choose is kept. The choice
// made in the app, and an iPhone's Reduce Motion, are always followed.
// =============================================================================

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';

abstract final class AzOpening {
  /// The wallet closes over the card after it landed.
  static const _pouchCloses = Duration(milliseconds: 900);

  static Timer? _ending;

  /// Before the first frame: the opening is on, and what this person chose in
  /// Appearance is known, so somebody who wants no movement never sees any.
  static Future<void> prepare() async {
    AzSensory.opening.value = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      AzTierStore.prepare(prefs);
      AzSensory.stillChosen =
          AzTierStore.initial.override == AzTierOverride.still;
      final reduce = prefs.getInt(SensoryProvider.kReduceOverride) ?? -1;
      AzSensory.reduceMotionOverrideIsSet = reduce != -1;
      AzSensory.reduceMotionOverride = reduce == 1;
    } catch (_) {
      // Unreadable storage must not keep the app from opening.
    }
  }

  /// The sign-in page after signing out.
  static void begin() {
    _ending?.cancel();
    AzSensory.opening.value = true;
  }

  /// Home is on the screen. A card still on its way is waited for.
  static void endAtHome() {
    if (!AzSensory.opening.value) return;
    if (!WelcomeCardFlight.travelling.value) {
      AzSensory.opening.value = false;
      return;
    }
    void landed() {
      if (WelcomeCardFlight.travelling.value) return;
      WelcomeCardFlight.travelling.removeListener(landed);
      _ending?.cancel();
      _ending = Timer(_pouchCloses, () => AzSensory.opening.value = false);
    }

    WelcomeCardFlight.travelling.addListener(landed);
  }
}
