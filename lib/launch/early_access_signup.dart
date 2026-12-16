// =============================================================================
// AZAMAN — EARLY-ACCESS SIGN-UP
//
// The "Notify me" action on the early-access screen. One rule: the app never
// says a member is on the list until the server has said so.
//
//   idle    -> "Notify me"
//   saving  -> "Saving…"          (the request is in flight)
//   joined  -> "You're on the list" (only after the server confirmed)
//   failed  -> "Could not save. Try again."
//
// The wire is behind [EarlyAccessRepository], and matches the server:
//
//   POST   /api/early-access          { feature, email? | phone? }  201 / 200
//   GET    /api/early-access/mine     the features the signed-in member joined
//
// A signed-in member sends nothing but the feature (the account is the
// contact). Someone who is not signed in gives one email or phone number in a
// plain field. The contact is sent once and never kept on the phone or written
// to a log. "Already on the list" (200, alreadyJoined) is a success too.
//
// If the route is absent or the call fails for any reason the state is
// `failed`: nothing is kept on the phone as a stand-in, because that would be
// a promise nobody holds.
//
// Only server-confirmed ids are remembered on the phone, and a signed-in member
// is also asked (GET /mine) so a list joined on another phone shows as joined
// here. Nothing unconfirmed is ever stored.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_guard_lite.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

/// Preference key for the ids the SERVER has confirmed.
const String kEarlyAccessConfirmedKey = 'az_early_access_confirmed_v1';

/// The words, in one place so every surface says the same thing.
abstract final class EarlyAccessCopy {
  static const String notifyMe = 'Notify me';
  static const String saving = 'Saving…';
  static const String onTheList = "You're on the list";
  static const String failed = 'Could not save. Try again.';
  static const String badContact =
      'Check your email or phone number and try again.';
  static const String contactLabel = 'Email or phone number';
  static const String contactHint = 'So we can tell you when it opens';
}

/// One way to reach a member who is not signed in: an email or a phone number
/// (digits with an optional +). Built only from text that passes the same
/// checks the server makes, so a typo is caught before anything is sent.
class EarlyAccessContact {
  const EarlyAccessContact._({this.email, this.phone});

  final String? email;
  final String? phone;

  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final RegExp _phone = RegExp(r'^\+?\d{7,15}$');

  /// The contact in [raw], or null when it is neither a usable email nor phone.
  static EarlyAccessContact? parse(String raw) {
    final text = raw.trim();
    if (text.contains('@')) {
      final email = text.toLowerCase();
      return email.length <= 254 && _email.hasMatch(email)
          ? EarlyAccessContact._(email: email)
          : null;
    }
    final phone = text.replaceAll(RegExp(r'[\s\-().]'), '');
    return _phone.hasMatch(phone) ? EarlyAccessContact._(phone: phone) : null;
  }

  Map<String, dynamic> toBody() => {
    if (email != null) 'email': email,
    if (phone != null) 'phone': phone,
  };
}

/// The server turned the contact down (none given, or one it cannot use).
class EarlyAccessContactRejected implements Exception {
  const EarlyAccessContactRejected();
}

/// Talks to the server. A fake in tests, [ApiEarlyAccessRepository] in the app.
abstract class EarlyAccessRepository {
  /// Completes only when the server confirmed the sign-up (a new one or one
  /// already there); throws otherwise. [contact] is for a member who is not
  /// signed in. Throws [EarlyAccessContactRejected] when the server wants a
  /// usable contact.
  Future<void> join(LaunchFeature feature, {EarlyAccessContact? contact});

  /// The features the signed-in member has joined, as the server holds them.
  Future<Set<LaunchFeature>> mine();
}

class ApiEarlyAccessRepository implements EarlyAccessRepository {
  const ApiEarlyAccessRepository(this._api);

  final ApiClient _api;

  static const Set<String> _contactCodes = {
    'CONTACT_REQUIRED',
    'INVALID_EMAIL',
    'INVALID_PHONE',
  };

  static Map<String, dynamic>? _json(String raw) {
    try {
      final v = jsonDecode(raw);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> join(
    LaunchFeature feature, {
    EarlyAccessContact? contact,
  }) async {
    final http.Response res;
    try {
      res = await _api.post('/early-access', {
        'feature': feature.wire,
        ...?contact?.toBody(),
      });
    } on ApiException catch (e) {
      if (e.statusCode == 400 && _contactCodes.contains(e.code)) {
        throw const EarlyAccessContactRejected();
      }
      rethrow;
    }
    // 201 (new) and 200 (alreadyJoined) both say the row is stored. Anything
    // that is not the server's own { success: true } is not a confirmation.
    final body = _json(res.body);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        body == null ||
        body['success'] != true) {
      throw StateError('early-access answered ${res.statusCode}');
    }
  }

  @override
  Future<Set<LaunchFeature>> mine() async {
    final res = await _api.get('/early-access/mine');
    final body = _json(res.body);
    if (body == null || body['success'] != true || body['features'] is! List) {
      throw StateError('early-access/mine answered ${res.statusCode}');
    }
    return {
      for (final v in body['features'] as List)
        if (v is String && LaunchFeature.byWire(v) != null)
          LaunchFeature.byWire(v)!,
    };
  }
}

final earlyAccessRepositoryProvider = Provider<EarlyAccessRepository>(
  (ref) => ApiEarlyAccessRepository(ref.watch(apiClientProvider)),
);

/// Whether a member is signed in. Its own provider so tests can set it.
final earlyAccessSignedInProvider = Provider<bool>(
  (ref) => ref.watch(authProvider).isAuthenticated,
);

/// [badContact]: the email or phone was missing or not usable; nothing saved.
enum SignupPhase { idle, saving, joined, failed, badContact }

class EarlyAccessSignupState {
  const EarlyAccessSignupState({this.phases = const {}});

  final Map<String, SignupPhase> phases;

  SignupPhase phaseOf(LaunchFeature f) => phases[f.id] ?? SignupPhase.idle;
}

class EarlyAccessSignup extends Notifier<EarlyAccessSignupState> {
  bool _disposed = false;

  @override
  EarlyAccessSignupState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    // Signing in later: ask the server what this member already joined.
    ref.listen<bool>(earlyAccessSignedInProvider, (_, signedIn) {
      if (signedIn) refreshMine();
    });
    // Start after build has returned: the first step of _load has nothing to
    // await in a demo session and would otherwise read `state` before the
    // provider has one (a StateError).
    scheduleMicrotask(_load);
    return const EarlyAccessSignupState();
  }

  Future<void> _load() async {
    var confirmed = <String>{};
    // Demo sign-ups live only in the demo session, never on the phone.
    if (!demoSessionActive) {
      try {
        final prefs = await SharedPreferences.getInstance();
        confirmed = _decode(prefs.getString(kEarlyAccessConfirmedKey));
      } catch (_) {
        // Unreadable storage: nobody is shown as joined.
      }
    }
    if (_disposed) return;
    _markJoined(confirmed);
    await refreshMine();
  }

  /// Marks [ids] joined, never overwriting what the member is doing right now.
  void _markJoined(Iterable<String> ids) {
    final next = Map<String, SignupPhase>.of(state.phases);
    for (final id in ids) {
      final now = next[id];
      if (now == null ||
          now == SignupPhase.idle ||
          now == SignupPhase.failed ||
          now == SignupPhase.badContact) {
        next[id] = SignupPhase.joined;
      }
    }
    if (next.length == state.phases.length &&
        next.entries.every((e) => state.phases[e.key] == e.value)) {
      return;
    }
    state = EarlyAccessSignupState(phases: next);
  }

  /// For a signed-in member: reads GET /mine so a list joined elsewhere shows
  /// "You're on the list" and nobody is asked twice. Any failure (offline,
  /// signed out, server down) leaves what the phone already knows.
  Future<void> refreshMine() async {
    if (!ref.read(earlyAccessSignedInProvider)) return;
    try {
      final mine = await ref.read(earlyAccessRepositoryProvider).mine();
      if (_disposed) return;
      final ids = mine.map((f) => f.id).toList();
      _markJoined(ids);
      if (ids.isNotEmpty) await _rememberAll(ids);
    } catch (_) {
      // Keep the local memory.
    }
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

  void _set(LaunchFeature f, SignupPhase p) {
    state = EarlyAccessSignupState(phases: {...state.phases, f.id: p});
  }

  /// Asks the server to add the member to [feature]'s list. Safe to call
  /// again after a failure; ignored while saving or once joined.
  ///
  /// [contactText] is what the member typed. It is only used when nobody is
  /// signed in, is checked before anything is sent, and is never stored.
  Future<void> join(LaunchFeature feature, {String? contactText}) async {
    final now = state.phaseOf(feature);
    if (now == SignupPhase.saving || now == SignupPhase.joined) return;
    EarlyAccessContact? contact;
    if (!ref.read(earlyAccessSignedInProvider)) {
      contact = EarlyAccessContact.parse(contactText ?? '');
      if (contact == null) {
        _set(feature, SignupPhase.badContact);
        return;
      }
    }
    _set(feature, SignupPhase.saving);
    try {
      await ref
          .read(earlyAccessRepositoryProvider)
          .join(feature, contact: contact);
    } on EarlyAccessContactRejected {
      if (!_disposed) _set(feature, SignupPhase.badContact);
      return;
    } catch (_) {
      if (!_disposed) _set(feature, SignupPhase.failed);
      return;
    }
    if (_disposed) return;
    _set(feature, SignupPhase.joined);
    await _remember(feature);
  }

  Future<void> _remember(LaunchFeature feature) => _rememberAll([feature.id]);

  Future<void> _rememberAll(Iterable<String> more) async {
    if (demoSessionActive) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = _decode(prefs.getString(kEarlyAccessConfirmedKey))
        ..addAll(more);
      await prefs.setString(
        kEarlyAccessConfirmedKey,
        jsonEncode(ids.toList()..sort()),
      );
    } catch (_) {
      // The server has it; only the local memory is lost.
    }
  }
}

final earlyAccessSignupProvider =
    NotifierProvider<EarlyAccessSignup, EarlyAccessSignupState>(
      EarlyAccessSignup.new,
    );
