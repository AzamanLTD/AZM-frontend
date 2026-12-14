// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: ANALYTICS (design note, section 13)
//
// The app has no product-analytics service yet (the only analytics code is the
// vendor dashboard's own report feed), so the events are defined here behind an
// interface and the default sink drops them. A real sink plugs in through
// [onboardingAnalyticsProvider] and must:
//
//   * send only with the person's analytics consent,
//   * add the random install id, app version and platform itself,
//   * never add a user id before the account exists.
//
// Nothing here can carry personal data: property values are enum words,
// counts and duration buckets. [OnboardingEvent.of] refuses anything else, so
// a handle, a referral code, an e-mail or free text cannot be passed by
// mistake.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The event names of the note's section 13.
abstract final class ObEvents {
  static const started = 'ob_started';
  static const stepViewed = 'ob_step_viewed';
  static const stepCompleted = 'ob_step_completed';
  static const handleChecked = 'ob_handle_checked';
  static const handleHold = 'ob_handle_hold';
  static const signinMethod = 'ob_signin_method';
  static const sourceSelected = 'ob_source_selected';
  static const referralResult = 'ob_referral_result';
  static const interestsSelected = 'ob_interests_selected';
  static const permissionResult = 'ob_permission_result';
  static const kycChoice = 'ob_kyc_choice';
  static const kycResult = 'ob_kyc_result';
  static const editUsed = 'ob_edit_used';
  static const offlineShown = 'ob_offline_shown';
  static const riveFallback = 'ob_rive_fallback';
  static const completed = 'ob_completed';

  static const all = <String>{
    started,
    stepViewed,
    stepCompleted,
    handleChecked,
    handleHold,
    signinMethod,
    sourceSelected,
    referralResult,
    interestsSelected,
    permissionResult,
    kycChoice,
    kycResult,
    editUsed,
    offlineShown,
    riveFallback,
    completed,
  };
}

/// Words, small numbers and bucket names only: lower-case letters, digits,
/// `_`, `,` and `-`, at most 40 characters. A `@`, a space, an e-mail or a
/// referral code (upper case) does not fit.
final RegExp _safeValue = RegExp(r'^[a-z0-9_,-]{1,40}$');

@immutable
class OnboardingEvent {
  const OnboardingEvent._(this.name, this.properties);

  final String name;
  final Map<String, String> properties;

  /// Builds an event, or throws [ArgumentError] when the name is unknown or a
  /// value could carry personal data.
  factory OnboardingEvent.of(String name, Map<String, Object> properties) {
    if (!ObEvents.all.contains(name)) {
      throw ArgumentError.value(name, 'name', 'not a section 13 event');
    }
    final out = <String, String>{};
    for (final e in properties.entries) {
      final v = '${e.value}';
      if (!_safeValue.hasMatch(v)) {
        throw ArgumentError.value(v, e.key, 'not an anonymous value');
      }
      out[e.key] = v;
    }
    return OnboardingEvent._(name, Map.unmodifiable(out));
  }

  @override
  String toString() => 'OnboardingEvent($name, $properties)';
}

abstract class OnboardingAnalytics {
  void track(OnboardingEvent event);
}

class NoopOnboardingAnalytics implements OnboardingAnalytics {
  const NoopOnboardingAnalytics();
  @override
  void track(OnboardingEvent event) {}
}

/// "under 5 s, 5 to 15, 15 to 60, over 60" as bucket words.
String durationBucket(Duration d) {
  final s = d.inSeconds;
  if (s < 5) return 'lt5s';
  if (s < 15) return '5to15s';
  if (s < 60) return '15to60s';
  return 'gt60s';
}

/// "1, 2 to 3, 4 or more".
String attemptBucket(int n) => n <= 1 ? '1' : (n <= 3 ? '2to3' : '4plus');

final onboardingAnalyticsProvider = Provider<OnboardingAnalytics>(
  (ref) => const NoopOnboardingAnalytics(),
);
