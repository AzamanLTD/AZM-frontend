// =============================================================================
// AZAMAN — EARLY-ACCESS INTEREST (kept on this phone)
//
// The "Tell me when it's ready" action. The backend has no early-access route
// yet (see AZM-Planning/design-notes/2026-12-14_waitlist-backend-needs.md), so
// the interest is kept on this phone and nothing is sent. The screen says
// exactly that: it is never shown as "joined" or "on the list", because the
// server has not confirmed anything.
//
// When the route exists, a sender is wired into [EarlyAccessInterest.save] and
// the saved ids are sent; the state then gains a "confirmed" step that only the
// server's answer can set.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';

/// Preference key. `az_` prefix, like the other local preferences.
const String kEarlyAccessInterestKey = 'az_early_access_interest_v1';

class EarlyAccessState {
  const EarlyAccessState({this.loaded = false, this.savedOnPhone = const {}});

  /// False until the saved interest has been read from the phone.
  final bool loaded;

  /// Features the member asked to hear about, kept on this phone only.
  final Set<String> savedOnPhone;

  bool isSavedOnPhone(LaunchFeature f) => savedOnPhone.contains(f.id);
}

class EarlyAccessInterest extends Notifier<EarlyAccessState> {
  bool _changed = false;

  @override
  EarlyAccessState build() {
    _load();
    return const EarlyAccessState();
  }

  Future<void> _load() async {
    var stored = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = _decode(prefs.getString(kEarlyAccessInterestKey));
    } catch (_) {
      // Unreadable storage: start empty, still "loaded".
    }
    if (_changed) {
      state = EarlyAccessState(
        loaded: true,
        savedOnPhone: {...stored, ...state.savedOnPhone},
      );
      return;
    }
    state = EarlyAccessState(loaded: true, savedOnPhone: stored);
  }

  static Set<String> _decode(String? raw) {
    if (raw == null) return <String>{};
    try {
      final json = jsonDecode(raw);
      if (json is! List) return <String>{};
      return {
        for (final v in json)
          if (v is String && LaunchFeature.byId(v) != null) v,
      };
    } catch (_) {
      return <String>{};
    }
  }

  /// Keeps the interest on this phone. Returns false when it could not be
  /// stored, so the screen never claims a save that did not happen.
  Future<bool> save(LaunchFeature feature) async {
    final next = {...state.savedOnPhone, feature.id};
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(
        kEarlyAccessInterestKey,
        jsonEncode(next.toList()..sort()),
      );
      if (!ok) return false;
    } catch (_) {
      return false;
    }
    _changed = true;
    state = EarlyAccessState(loaded: true, savedOnPhone: next);
    return true;
  }
}

final earlyAccessInterestProvider =
    NotifierProvider<EarlyAccessInterest, EarlyAccessState>(
      EarlyAccessInterest.new,
    );
