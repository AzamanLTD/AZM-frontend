// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE ONLY PLACE THAT TALKS TO THE SERVER
//
// The controller and the screens never see HTTP. They see
// [OnboardingRepository]. The routes follow backend PR #490
// (feat/onboarding-endpoints, not merged when this was written):
//
//   GET  /handles/check?handle=      AVAILABLE | TAKEN | INVALID (+ suggestions)
//   POST /handles/hold {handle, deviceId}   a 10 minute hold, NOT ownership
//   POST /auth/register              + handleHoldId
//   POST /referrals/apply {code}     signed in; refusals carry a code
//   PUT  /users/onboarding           {howHeard, howHeardDetail, interests}
//   POST /users/onboarding/complete  same answers
//
// Until #490 is deployed those routes answer 404, which becomes
// [OnboardingUnavailable]: the conversation says it cannot do that yet and
// saves nothing. A city and the KYC "later" choice have no server field in
// #490; the server lists such fields under `ignored`, which is also treated as
// "not saved". Nothing here reports success unless the server said it kept the
// answer.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/services/api_client.dart';

abstract class OnboardingRepository {
  Future<HandleCheck> checkHandle(String handle);
  Future<HandleHold> holdHandle(String handle);
  Future<OnboardingAccount> registerWithEmail({
    required String handle,
    required String email,
    required String password,
    String? holdId,
  });
  Future<void> saveSource(HeardAbout source, {String? detail});
  Future<ReferralResult> applyReferral(String code);
  Future<void> saveInterests(List<Vertical> interests);

  /// No server field yet (#490 lists none): answers [OnboardingUnavailable].
  Future<void> saveCity(String city);

  /// No server field yet: answers [OnboardingUnavailable].
  Future<void> saveKycLater();

  /// `GET /users/onboarding`: what the server kept, for resuming. Needs a
  /// session; an expired one answers [OnboardingServerError] with 401.
  Future<ServerOnboarding> fetchOnboarding();

  /// `GET /kyc/status`.
  Future<KycPhase> kycStatus();

  /// `POST /users/onboarding/complete`.
  Future<void> complete(Map<String, dynamic> answers);
}

/// One random id per install (16 to 64 characters of letters, digits, `_`,
/// `-`), sent with a handle hold so a hold belongs to a device.
abstract class DeviceIdStore {
  Future<String> get();
}

class PrefsDeviceIdStore implements DeviceIdStore {
  static const key = 'az_onboarding_device_id';
  static const _alphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  @override
  Future<String> get() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(key);
    if (existing != null &&
        RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(existing)) {
      return existing;
    }
    final rnd = Random.secure();
    final id = List.generate(
      32,
      (_) => _alphabet[rnd.nextInt(_alphabet.length)],
    ).join();
    await prefs.setString(key, id);
    return id;
  }
}

class HttpOnboardingRepository implements OnboardingRepository {
  HttpOnboardingRepository(this._api, {DeviceIdStore? deviceIds})
    : _deviceIds = deviceIds ?? PrefsDeviceIdStore();

  final ApiClient _api;
  final DeviceIdStore _deviceIds;

  /// Runs [call], turning transport failures and status codes into the
  /// conversation's own errors. 404 and 405 mean the route is not deployed.
  Future<Map<String, dynamic>> _run(
    String what,
    Future<http.Response> Function() call, {
    bool routeMayBeMissing = false,
  }) async {
    try {
      final res = await call();
      return _decode(res.body);
    } on ApiException catch (e) {
      if (e.statusCode == 429) throw const OnboardingRateLimited();
      // A 404 with a known code is an answer ("UNKNOWN_CODE"), not a missing
      // route; only a bare 404 or 405 means the route is not there.
      if (routeMayBeMissing &&
          (e.statusCode == 405 || (e.statusCode == 404 && e.code == null))) {
        throw OnboardingUnavailable(what);
      }
      throw OnboardingServerError(
        e.message,
        code: e.code,
        statusCode: e.statusCode,
      );
    } on SocketException {
      throw const OnboardingOffline();
    } on http.ClientException {
      throw const OnboardingOffline();
    } on TimeoutException {
      throw const OnboardingOffline();
    }
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final d = jsonDecode(body);
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  // ── handle ────────────────────────────────────────────────────────────────

  @override
  Future<HandleCheck> checkHandle(String handle) async {
    final d = await _run(
      'the name check',
      () => _api.get(
        '/handles/check?handle=${Uri.encodeQueryComponent(handle)}',
        requireAuth: false,
      ),
      routeMayBeMissing: true,
    );
    switch (d['status']?.toString()) {
      case 'AVAILABLE':
        return HandleFree(handle);
      case 'TAKEN':
        final s = d['suggestions'];
        return HandleTaken(
          handle,
          suggestions: s is List
              ? s.map((e) => e.toString()).take(3).toList()
              : const [],
        );
      case 'INVALID':
        return HandleInvalid(handle, switch (d['reason']?.toString()) {
          'TOO_SHORT' => HandleProblem.tooShort,
          'TOO_LONG' => HandleProblem.tooLong,
          'RESERVED' => HandleProblem.reserved,
          _ => HandleProblem.badCharacter,
        });
      default:
        // A status the phone does not know is not "free".
        throw const OnboardingServerError(
          'We could not check that name. Try again.',
        );
    }
  }

  @override
  Future<HandleHold> holdHandle(String handle) async {
    final deviceId = await _deviceIds.get();
    try {
      final d = await _run(
        'holding a name',
        () => _api.post('/handles/hold', {
          'handle': handle,
          'deviceId': deviceId,
        }, requireAuth: false),
        routeMayBeMissing: true,
      );
      final id = d['holdId']?.toString();
      final expires = DateTime.tryParse(d['expiresAt']?.toString() ?? '');
      if (d['held'] != true || id == null || id.isEmpty || expires == null) {
        throw const OnboardingServerError(
          'We could not hold that name. Try again.',
        );
      }
      return HandleHold(handle: handle, holdId: id, expiresAt: expires);
    } on OnboardingServerError catch (e) {
      if (e.statusCode == 409 || e.code == 'HANDLE_TAKEN') {
        throw const HandleLost();
      }
      rethrow;
    }
  }

  // ── account ───────────────────────────────────────────────────────────────

  @override
  Future<OnboardingAccount> registerWithEmail({
    required String handle,
    required String email,
    required String password,
    String? holdId,
  }) async {
    try {
      final d = await _run(
        'sign up',
        () => _api.post('/auth/register', {
          'username': handle,
          'email': email,
          'password': password,
          if (holdId != null) 'handleHoldId': holdId,
        }, requireAuth: false),
      );
      final token = (d['accessToken'] ?? d['token'] ?? '').toString();
      final user = d['user'];
      if (d['success'] != true || token.isEmpty || user is! Map) {
        throw OnboardingServerError(
          d['message']?.toString() ?? 'We could not create your account.',
        );
      }
      final rt = d['refreshToken']?.toString();
      return OnboardingAccount(
        userJson: Map<String, dynamic>.from(user),
        token: token,
        refreshToken: (rt == null || rt.isEmpty) ? null : rt,
      );
    } on OnboardingServerError catch (e) {
      if (e.code == 'HANDLE_HOLD_EXPIRED' || e.code == 'HANDLE_TAKEN') {
        throw const HandleLost();
      }
      rethrow;
    }
  }

  // ── answers ───────────────────────────────────────────────────────────────

  /// PUTs [body] and checks the server kept every key in [mustKeep]: a key it
  /// lists under `ignored` was not saved.
  Future<void> _putAnswer(
    String what,
    Map<String, dynamic> body, {
    List<String> mustKeep = const [],
  }) async {
    final d = await _run(
      what,
      () => _api.put('/users/onboarding', body),
      routeMayBeMissing: true,
    );
    if (d['success'] == false) {
      throw OnboardingServerError(
        d['message']?.toString() ?? 'We could not save that. Try again.',
      );
    }
    final data = d['data'] is Map ? d['data'] as Map : const {};
    final ignored = data['ignored'];
    final ignoredKeys = ignored is Map
        ? ignored.keys.map((k) => k.toString()).toSet()
        : (ignored is List
              ? ignored.map((k) => k.toString()).toSet()
              : <String>{});
    if (mustKeep.any(ignoredKeys.contains)) throw OnboardingUnavailable(what);
  }

  @override
  Future<void> saveSource(HeardAbout source, {String? detail}) => _putAnswer(
    'saving how you heard about us',
    {
      'howHeard': source.wire,
      if (detail != null && source == HeardAbout.other)
        'howHeardDetail': detail,
    },
    mustKeep: const ['howHeard'],
  );

  @override
  Future<void> saveInterests(List<Vertical> interests) => _putAnswer(
    'saving what you will use first',
    {'interests': interests.map((v) => v.server).toList()},
    mustKeep: const ['interests'],
  );

  // The server has no city or "verify later" field yet (see #490). Say so
  // instead of pretending the answer was kept.
  @override
  Future<void> saveCity(String city) =>
      throw const OnboardingUnavailable('saving your city');

  @override
  Future<void> saveKycLater() =>
      throw const OnboardingUnavailable('saving your choice');

  @override
  Future<ReferralResult> applyReferral(String code) async {
    try {
      final d = await _run(
        'adding the code',
        () => _api.post('/referrals/apply', {'code': code}),
        routeMayBeMissing: true,
      );
      final ref = d['referrer'];
      final handle = ref is Map ? ref['username']?.toString() : null;
      return ReferralResult(
        ReferralOutcome.accepted,
        code: d['code']?.toString(),
        referrerHandle: (handle == null || handle.isEmpty) ? null : handle,
      );
    } on OnboardingRateLimited {
      return const ReferralResult(ReferralOutcome.tooManyTries);
    } on OnboardingServerError catch (e) {
      switch (e.code) {
        case 'UNKNOWN_CODE':
          return const ReferralResult(ReferralOutcome.unknown);
        case 'ALREADY_HAS_CODE':
        case 'WINDOW_CLOSED':
        case 'CODE_NOT_USABLE':
          return const ReferralResult(ReferralOutcome.cannotUse);
      }
      rethrow;
    }
  }

  // ── resume ────────────────────────────────────────────────────────────────

  @override
  Future<ServerOnboarding> fetchOnboarding() async {
    final d = await _run(
      'reading your progress',
      () => _api.get('/users/onboarding'),
    );
    final data = d['data'];
    if (d['success'] == false || data is! Map) {
      throw const OnboardingServerError(
        'We could not read your progress. Try again.',
      );
    }
    final answers = data['answers'];
    final a = answers is Map ? answers : const {};
    HeardAbout? howHeard;
    for (final h in HeardAbout.values) {
      if (h.wire == a['howHeard']) howHeard = h;
    }
    List<Vertical>? interests;
    final raw = a['interests'];
    if (raw is List) {
      final list = [
        for (final v in Vertical.values)
          if (raw.map((e) => e.toString().toUpperCase()).contains(v.server)) v,
      ];
      interests = list.isEmpty ? null : list;
    }
    return ServerOnboarding(
      completed: data['completed'] == true,
      howHeard: howHeard,
      interests: interests,
    );
  }

  // ── KYC status and completion ─────────────────────────────────────────────

  @override
  Future<KycPhase> kycStatus() async {
    final d = await _run('identity status', () => _api.get('/kyc/status'));
    final kyc = d['kyc'];
    if (kyc is Map) return kycPhaseFromWire(kyc['status']?.toString());
    return KycPhase.unknown;
  }

  @override
  Future<void> complete(Map<String, dynamic> answers) async {
    final d = await _run(
      'finishing set-up',
      () => _api.post('/users/onboarding/complete', answers),
    );
    if (d['success'] == false) {
      throw OnboardingServerError(
        d['message']?.toString() ?? 'We could not finish. Try again.',
      );
    }
  }
}

final onboardingRepositoryProvider = Provider<OnboardingRepository>(
  (ref) => HttpOnboardingRepository(ref.watch(apiClientProvider)),
);
