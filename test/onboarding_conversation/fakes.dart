// Shared fakes for the conversational onboarding tests.

import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_progress.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';

class FakeRepo implements OnboardingRepository {
  final List<String> calls = [];

  Future<HandleCheck> Function(String h) onCheck = (h) async => HandleFree(h);
  Future<HandleHold> Function(String h) onHold = (h) async =>
      HandleHold(handle: h, holdId: 'hold-1', expiresAt: DateTime(2100));
  Future<OnboardingAccount> Function(String h, String e, String p, String? id)
  onRegister = (h, e, p, id) async => OnboardingAccount(
    userJson: {'id': 7, 'username': h, 'email': e, 'role': 'USER'},
    token: 'tok',
  );
  Future<void> Function(HeardAbout s) onSource = (_) async {};
  // Like the server: any letter case matches, and the answer carries the code
  // as its owner spells it.
  Future<ReferralResult> Function(String c) onReferral = (c) async =>
      ReferralResult(
        ReferralOutcome.accepted,
        code: c.toUpperCase(),
        referrerHandle: 'ama',
      );
  Future<void> Function(List<Vertical>) onInterests = (_) async {};
  Future<void> Function(String) onCity = (_) async {};
  Future<void> Function() onKycLater = () async {};
  Future<KycPhase> Function() onKycStatus = () async => KycPhase.pending;
  Future<void> Function(Map<String, dynamic>) onComplete = (_) async {};
  Future<ServerOnboarding> Function() onFetch = () async =>
      const ServerOnboarding(completed: false);

  Map<String, dynamic>? lastComplete;

  @override
  Future<HandleCheck> checkHandle(String handle) {
    calls.add('check:$handle');
    return onCheck(handle);
  }

  @override
  Future<HandleHold> holdHandle(String handle) {
    calls.add('hold:$handle');
    return onHold(handle);
  }

  @override
  Future<OnboardingAccount> registerWithEmail({
    required String handle,
    required String email,
    required String password,
    String? holdId,
  }) {
    calls.add('register:$handle');
    return onRegister(handle, email, password, holdId);
  }

  @override
  Future<void> saveSource(HeardAbout source, {String? detail}) {
    calls.add('source:${source.wire}');
    return onSource(source);
  }

  @override
  Future<ReferralResult> applyReferral(String code) {
    calls.add('referral:$code');
    return onReferral(code);
  }

  @override
  Future<void> saveInterests(List<Vertical> interests) {
    calls.add('interests:${interests.map((v) => v.wire).join(',')}');
    return onInterests(interests);
  }

  @override
  Future<void> saveCity(String city) {
    calls.add('city:$city');
    return onCity(city);
  }

  @override
  Future<void> saveKycLater() {
    calls.add('kycLater');
    return onKycLater();
  }

  @override
  Future<ServerOnboarding> fetchOnboarding() {
    calls.add('fetchOnboarding');
    return onFetch();
  }

  @override
  Future<KycPhase> kycStatus() {
    calls.add('kycStatus');
    return onKycStatus();
  }

  @override
  Future<void> complete(Map<String, dynamic> answers) {
    calls.add('complete');
    lastComplete = answers;
    return onComplete(answers);
  }
}

class FakeStarter implements OnboardingSessionStarter {
  bool ok = true;
  int started = 0;

  @override
  Future<bool> start(OnboardingAccount account) async {
    started++;
    return ok;
  }
}

class FakeProgressStore implements OnboardingProgressStore {
  OnboardingProgress? saved;
  int clears = 0;

  @override
  Future<OnboardingProgress?> load() async => saved;

  @override
  Future<void> save(OnboardingProgress progress) async => saved = progress;

  @override
  Future<void> clear() async {
    clears++;
    saved = null;
  }
}

class FakePermissions implements OnboardingPermissions {
  Map<OnboardingPermission, PermissionAvailability> available = {
    OnboardingPermission.notifications: PermissionAvailability.askable,
    OnboardingPermission.contacts: PermissionAvailability.askable,
  };
  Map<OnboardingPermission, PermissionResult> results = {
    OnboardingPermission.notifications: const PermissionResult(
      PermissionOutcome.granted,
    ),
    OnboardingPermission.contacts: const PermissionResult(
      PermissionOutcome.granted,
      friendsFound: 2,
    ),
  };
  final List<OnboardingPermission> requested = [];

  @override
  Future<PermissionAvailability> availability(OnboardingPermission p) async =>
      available[p]!;

  @override
  Future<PermissionResult> request(OnboardingPermission p) async {
    requested.add(p);
    return results[p]!;
  }
}

class RecordingAnalytics implements OnboardingAnalytics {
  final List<OnboardingEvent> events = [];

  @override
  void track(OnboardingEvent event) => events.add(event);

  List<OnboardingEvent> named(String name) =>
      events.where((e) => e.name == name).toList();
}
