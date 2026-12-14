// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: LOCAL PROGRESS
//
// What the phone remembers so the conversation can pick up after the app was
// closed. Only the position and answers that carry no secret are kept:
//
//   kept:      the step, the furthest step, the public @handle, whether the
//              account exists, whether a referral code was accepted, and what
//              the person chose on the permission steps
//   never kept: passwords, e-mail addresses, tokens, a hold id, the referral
//              code itself, identity data
//
// The server stays the authority. On resume the app asks it what it kept and
// only trusts this record for the things the server has no field for.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_models.dart';

@immutable
class OnboardingProgress {
  const OnboardingProgress({
    required this.step,
    required this.furthest,
    required this.handle,
    required this.accountCreated,
    this.referralApplied = false,
    this.permissions = const {},
    required this.savedAt,
  });

  final ConvStep step;
  final ConvStep furthest;

  /// The public handle (typed before the account exists, the account's after).
  final String? handle;
  final bool accountCreated;
  final bool referralApplied;

  /// `notifications` / `contacts` to `allow`, `not_now` or `denied`.
  final Map<String, String> permissions;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'step': step.name,
    'furthest': furthest.name,
    'handle': handle,
    'accountCreated': accountCreated,
    'referralApplied': referralApplied,
    'permissions': permissions,
    'savedAt': savedAt.toIso8601String(),
  };

  /// Null when the record is from another version or damaged: a bad record
  /// means "start fresh", never a crash.
  static OnboardingProgress? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != 1) return null;
    ConvStep? byName(Object? n) {
      for (final s in ConvStep.values) {
        if (s.name == n) return s;
      }
      return null;
    }

    final step = byName(raw['step']);
    final furthest = byName(raw['furthest']);
    final savedAt = DateTime.tryParse(raw['savedAt']?.toString() ?? '');
    if (step == null || furthest == null || savedAt == null) return null;
    final perms = raw['permissions'];
    final handle = raw['handle']?.toString();
    return OnboardingProgress(
      step: step,
      furthest: furthest,
      handle: (handle == null || handle.isEmpty) ? null : handle,
      accountCreated: raw['accountCreated'] == true,
      referralApplied: raw['referralApplied'] == true,
      permissions: perms is Map
          ? {for (final e in perms.entries) e.key.toString(): '${e.value}'}
          : const {},
      savedAt: savedAt,
    );
  }
}

abstract class OnboardingProgressStore {
  /// The saved record, or null when there is none, it is older than
  /// [maxAge], or it cannot be read.
  Future<OnboardingProgress?> load();
  Future<void> save(OnboardingProgress progress);
  Future<void> clear();
}

class PrefsOnboardingProgressStore implements OnboardingProgressStore {
  PrefsOnboardingProgressStore({
    this.maxAge = const Duration(days: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const key = 'az_onboarding_progress_v1';

  final Duration maxAge;
  final DateTime Function() _clock;

  @override
  Future<OnboardingProgress?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final p = OnboardingProgress.fromJson(jsonDecode(raw));
      if (p == null || _clock().difference(p.savedAt) > maxAge) {
        await prefs.remove(key);
        return null;
      }
      return p;
    } on FormatException {
      await prefs.remove(key);
      return null;
    }
  }

  @override
  Future<void> save(OnboardingProgress progress) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(progress.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
