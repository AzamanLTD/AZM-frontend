// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE CONTROLLER
//
// One state machine for the whole conversation. Its rules, from the design
// note:
//
//   * An answer becomes a bubble, and counts as saved, ONLY after the server
//     answered success. While a call is in flight there is no bubble.
//   * Nothing is queued silently. Offline keeps the person's text and says so.
//   * "Free" is not "mine": only a hold the server returned counts, and only
//     an account the server created starts the celebration.
//   * The newest handle check wins: an answer for older text is thrown away.
//   * Unknown values show "—", never a guess.
//
// The controller never touches HTTP (see conversation_repository.dart) and
// never builds widgets.
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/onboarding_conversation/conversation_copy.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// ── Collaborators that can be swapped in tests ──────────────────────────────

/// Turns a server-created account into the app's signed-in session.
abstract class OnboardingSessionStarter {
  Future<bool> start(OnboardingAccount account);
}

class AppSessionStarter implements OnboardingSessionStarter {
  AppSessionStarter(this._ref);
  final Ref _ref;

  @override
  Future<bool> start(OnboardingAccount account) async {
    const storage = FlutterSecureStorage();
    final user = User.fromJson({...account.userJson, 'token': account.token});
    await storage.write(key: 'auth_token', value: account.token);
    final rt = account.refreshToken;
    if (rt != null) await storage.write(key: 'refresh_token', value: rt);
    await storage.write(key: 'user_id', value: user.id);
    await storage.write(key: 'user_role', value: user.role.toLowerCase());
    final status = await _ref.read(authProvider).setSessionFromLogin(user);
    return status == AuthStatus.authenticated;
  }
}

final onboardingSessionStarterProvider = Provider<OnboardingSessionStarter>(
  (ref) => AppSessionStarter(ref),
);

/// How long the person pauses typing before the handle is checked.
final onboardingHandleDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 400),
);

final onboardingClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

// ── State ───────────────────────────────────────────────────────────────────

enum ThreadKind { say, hint, answer }

class ThreadItem {
  const ThreadItem({
    required this.id,
    required this.step,
    required this.kind,
    required this.text,
    this.vertical,
    this.locked = false,
  });

  final int id;
  final ConvStep step;
  final ThreadKind kind;
  final String text;

  /// Set on the "what you have access to" lines, for the icon.
  final Vertical? vertical;

  /// A locked answer cannot be edited (the handle after the account exists).
  final bool locked;

  ThreadItem lock() => ThreadItem(
    id: id,
    step: step,
    kind: kind,
    text: text,
    vertical: vertical,
    locked: true,
  );
}

enum ReferralPhase {
  idle,
  checking,
  accepted,
  unknown,
  cannotUse,
  tooMany,
  badFormat,
}

enum NoticeKind { none, offline, error, unavailable }

class ConversationState {
  const ConversationState({
    this.step = ConvStep.handle,
    this.signInStage = SignInStage.choose,
    this.thread = const [],
    this.handleDraft = '',
    this.handlePhase = HandleCheckPhase.idle,
    this.handleProblem,
    this.checkedHandle,
    this.suggestions = const [],
    this.hold,
    this.accountHandle,
    this.accountCreated = false,
    this.existingAccount = false,
    this.busy = false,
    this.online = true,
    this.notice,
    this.noticeKind = NoticeKind.none,
    this.source,
    this.interests = const {},
    this.city,
    this.savedSource,
    this.savedInterests,
    this.savedCity,
    this.savedKycLater = false,
    this.referralPhase = ReferralPhase.idle,
    this.referrerHandle,
    this.referralApplied = false,
    this.kycStarted = false,
    this.kyc = KycPhase.unknown,
    this.completed = false,
  });

  final ConvStep step;
  final SignInStage signInStage;
  final List<ThreadItem> thread;

  // Handle step.
  final String handleDraft;
  final HandleCheckPhase handlePhase;
  final HandleProblem? handleProblem;

  /// The handle the last "free" answer was for.
  final String? checkedHandle;
  final List<String> suggestions;
  final HandleHold? hold;

  // Account.
  final String? accountHandle;
  final bool accountCreated;

  /// The person signed in to an account that already existed.
  final bool existingAccount;

  // Cross-cutting.
  final bool busy;
  final bool online;
  final String? notice;
  final NoticeKind noticeKind;

  // Selections not yet confirmed by the server.
  final HeardAbout? source;
  final Set<Vertical> interests;
  final String? city;

  // Answers the server has confirmed. Null means "not answered" (shown "—").
  final HeardAbout? savedSource;
  final List<Vertical>? savedInterests;
  final String? savedCity;
  final bool savedKycLater;

  final ReferralPhase referralPhase;
  final String? referrerHandle;
  final bool referralApplied;

  final bool kycStarted;
  final KycPhase kyc;
  final bool completed;

  bool get canSendHandle =>
      !busy &&
      handlePhase == HandleCheckPhase.free &&
      checkedHandle != null &&
      checkedHandle == handleDraft;

  ConversationState copyWith({
    ConvStep? step,
    SignInStage? signInStage,
    List<ThreadItem>? thread,
    String? handleDraft,
    HandleCheckPhase? handlePhase,
    HandleProblem? handleProblem,
    bool clearHandleProblem = false,
    String? checkedHandle,
    bool clearCheckedHandle = false,
    List<String>? suggestions,
    HandleHold? hold,
    bool clearHold = false,
    String? accountHandle,
    bool? accountCreated,
    bool? existingAccount,
    bool? busy,
    bool? online,
    String? notice,
    NoticeKind? noticeKind,
    bool clearNotice = false,
    HeardAbout? source,
    Set<Vertical>? interests,
    String? city,
    HeardAbout? savedSource,
    List<Vertical>? savedInterests,
    String? savedCity,
    bool? savedKycLater,
    ReferralPhase? referralPhase,
    String? referrerHandle,
    bool? referralApplied,
    bool? kycStarted,
    KycPhase? kyc,
    bool? completed,
  }) => ConversationState(
    step: step ?? this.step,
    signInStage: signInStage ?? this.signInStage,
    thread: thread ?? this.thread,
    handleDraft: handleDraft ?? this.handleDraft,
    handlePhase: handlePhase ?? this.handlePhase,
    handleProblem: clearHandleProblem
        ? null
        : (handleProblem ?? this.handleProblem),
    checkedHandle: clearCheckedHandle
        ? null
        : (checkedHandle ?? this.checkedHandle),
    suggestions: suggestions ?? this.suggestions,
    hold: clearHold ? null : (hold ?? this.hold),
    accountHandle: accountHandle ?? this.accountHandle,
    accountCreated: accountCreated ?? this.accountCreated,
    existingAccount: existingAccount ?? this.existingAccount,
    busy: busy ?? this.busy,
    online: online ?? this.online,
    notice: clearNotice ? null : (notice ?? this.notice),
    noticeKind: clearNotice ? NoticeKind.none : (noticeKind ?? this.noticeKind),
    source: source ?? this.source,
    interests: interests ?? this.interests,
    city: city ?? this.city,
    savedSource: savedSource ?? this.savedSource,
    savedInterests: savedInterests ?? this.savedInterests,
    savedCity: savedCity ?? this.savedCity,
    savedKycLater: savedKycLater ?? this.savedKycLater,
    referralPhase: referralPhase ?? this.referralPhase,
    referrerHandle: referrerHandle ?? this.referrerHandle,
    referralApplied: referralApplied ?? this.referralApplied,
    kycStarted: kycStarted ?? this.kycStarted,
    kyc: kyc ?? this.kyc,
    completed: completed ?? this.completed,
  );
}

// ── Controller ──────────────────────────────────────────────────────────────

class ConversationController extends AutoDisposeNotifier<ConversationState> {
  Timer? _debounce;
  int _checkSeq = 0;
  int _nextId = 0;

  OnboardingRepository get _repo => ref.read(onboardingRepositoryProvider);

  @override
  ConversationState build() {
    ref.onDispose(() => _debounce?.cancel());
    final lines = ConversationCopy.sayHandle();
    final thread = <ThreadItem>[
      for (final l in lines) _item(ConvStep.handle, ThreadKind.say, l),
      _item(ConvStep.handle, ThreadKind.hint, ConversationCopy.handleHint),
    ];
    return ConversationState(thread: thread);
  }

  ThreadItem _item(
    ConvStep step,
    ThreadKind kind,
    String text, {
    Vertical? vertical,
    bool locked = false,
  }) => ThreadItem(
    id: _nextId++,
    step: step,
    kind: kind,
    text: text,
    vertical: vertical,
    locked: locked,
  );

  List<ThreadItem> _with(List<ThreadItem> add) => [...state.thread, ...add];

  void _enter(ConvStep step, List<ThreadItem> add, {ConversationState? base}) {
    state = (base ?? state).copyWith(
      step: step,
      thread: [...(base ?? state).thread, ...add],
      busy: false,
      clearNotice: true,
    );
  }

  // ── plumbing ──────────────────────────────────────────────────────────────

  /// Runs one server call with the shared busy and error handling. Returns
  /// true only when it finished without an error.
  Future<bool> _guard(Future<void> Function() body) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearNotice: true);
    try {
      await body();
      state = state.copyWith(busy: false);
      return true;
    } on OnboardingOffline {
      state = state.copyWith(
        busy: false,
        notice: ConversationCopy.offline,
        noticeKind: NoticeKind.offline,
      );
    } on OnboardingRateLimited {
      state = state.copyWith(
        busy: false,
        notice: ConversationCopy.rateLimited,
        noticeKind: NoticeKind.error,
      );
    } on OnboardingUnavailable catch (e) {
      state = state.copyWith(
        busy: false,
        notice: ConversationCopy.unavailable(e.what),
        noticeKind: NoticeKind.unavailable,
      );
    } on OnboardingServerError catch (e) {
      final serverSide = (e.statusCode ?? 0) >= 500;
      state = state.copyWith(
        busy: false,
        notice: serverSide ? ConversationCopy.serverTrouble : e.message,
        noticeKind: NoticeKind.error,
      );
    } on HandleLost {
      _handleLostBackToStart();
    } catch (_) {
      state = state.copyWith(
        busy: false,
        notice: ConversationCopy.serverTrouble,
        noticeKind: NoticeKind.error,
      );
    }
    return false;
  }

  void _handleLostBackToStart() {
    final h = state.handleDraft;
    state = state.copyWith(
      step: ConvStep.handle,
      signInStage: SignInStage.choose,
      thread: [
        ...state.thread.where(
          (t) => t.step != ConvStep.signIn && !_isHandleAnswer(t),
        ),
        _item(ConvStep.handle, ThreadKind.say, ConversationCopy.holdLost),
      ],
      busy: false,
      clearHold: true,
      handlePhase: HandleCheckPhase.idle,
      clearCheckedHandle: true,
      clearNotice: true,
    );
    if (h.isNotEmpty) _scheduleCheck(h, immediate: true);
  }

  bool _isHandleAnswer(ThreadItem t) =>
      t.step == ConvStep.handle && t.kind == ThreadKind.answer;

  // ── connectivity ──────────────────────────────────────────────────────────

  /// Fed from the connectivity stream. Coming back online clears the offline
  /// notice and re-runs a handle check that was waiting.
  void setOnline(bool online) {
    if (online == state.online) return;
    state = state.copyWith(
      online: online,
      clearNotice: online && state.noticeKind == NoticeKind.offline,
    );
    if (online &&
        state.step == ConvStep.handle &&
        state.handleDraft.isNotEmpty &&
        state.handlePhase == HandleCheckPhase.offline) {
      _scheduleCheck(state.handleDraft, immediate: true);
    }
  }

  // ── 1. handle ─────────────────────────────────────────────────────────────

  void onHandleChanged(String raw) {
    if (state.step != ConvStep.handle) return;
    final h = HandleRules.normalise(raw);
    _debounce?.cancel();
    _checkSeq++; // anything in flight is now about older text
    final problem = HandleRules.problemWith(h);
    if (h.isEmpty) {
      state = state.copyWith(
        handleDraft: h,
        handlePhase: HandleCheckPhase.idle,
        clearHandleProblem: true,
        clearCheckedHandle: true,
        suggestions: const [],
        clearNotice: true,
      );
      return;
    }
    if (problem != null) {
      state = state.copyWith(
        handleDraft: h,
        handlePhase: HandleCheckPhase.invalid,
        handleProblem: problem,
        clearCheckedHandle: true,
        suggestions: const [],
        clearNotice: true,
      );
      return;
    }
    state = state.copyWith(
      handleDraft: h,
      handlePhase: HandleCheckPhase.idle,
      clearHandleProblem: true,
      clearCheckedHandle: true,
      suggestions: const [],
      clearNotice: true,
    );
    _scheduleCheck(h);
  }

  void _scheduleCheck(String h, {bool immediate = false}) {
    _debounce?.cancel();
    if (!state.online) {
      state = state.copyWith(handlePhase: HandleCheckPhase.offline);
      return;
    }
    final wait = immediate
        ? Duration.zero
        : ref.read(onboardingHandleDebounceProvider);
    _debounce = Timer(wait, () => _runCheck(h));
  }

  Future<void> _runCheck(String h) async {
    final seq = ++_checkSeq;
    state = state.copyWith(handlePhase: HandleCheckPhase.checking);
    HandleCheckPhase phase;
    HandleProblem? problem;
    var suggestions = const <String>[];
    String? checked;
    try {
      final r = await _repo.checkHandle(h);
      // A slow answer about older text must never enable the wrong name.
      if (seq != _checkSeq || r.handle != state.handleDraft) return;
      switch (r) {
        case HandleFree():
          phase = HandleCheckPhase.free;
          checked = r.handle;
        case HandleTaken():
          phase = HandleCheckPhase.taken;
          suggestions = r.suggestions;
        case HandleInvalid():
          phase = HandleCheckPhase.invalid;
          problem = r.problem;
      }
    } on OnboardingOffline {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.offline;
    } on OnboardingRateLimited {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.rateLimited;
    } on OnboardingUnavailable {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.unavailable;
    } catch (_) {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.failed;
    }
    state = state.copyWith(
      handlePhase: phase,
      handleProblem: problem,
      clearHandleProblem: problem == null,
      checkedHandle: checked,
      clearCheckedHandle: checked == null,
      suggestions: suggestions,
    );
  }

  /// A tapped suggestion becomes the draft and is checked like typed text.
  void pickSuggestion(String handle) => onHandleChanged(handle);

  /// Send on the handle step: ask the server to hold the name.
  Future<void> submitHandle() async {
    if (!state.canSendHandle) return;
    final h = state.handleDraft;
    HandleHold? hold;
    var lost = false;
    final ok = await _guard(() async {
      try {
        hold = await _repo.holdHandle(h);
      } on HandleLost {
        lost = true;
      }
    });
    if (lost) {
      state = state.copyWith(
        busy: false,
        handlePhase: HandleCheckPhase.taken,
        clearCheckedHandle: true,
        thread: _with([
          _item(ConvStep.handle, ThreadKind.say, ConversationCopy.justTaken),
        ]),
      );
      // Fresh, close names come from a new check of the same text.
      _scheduleCheck(h, immediate: true);
      return;
    }
    if (!ok || hold == null) return;
    _enter(ConvStep.signIn, [
      _item(ConvStep.handle, ThreadKind.answer, '@$h'),
      for (final l in ConversationCopy.saySignIn(h))
        _item(ConvStep.signIn, ThreadKind.say, l),
      _item(ConvStep.signIn, ThreadKind.hint, ConversationCopy.signInHint),
    ], base: state.copyWith(hold: hold, signInStage: SignInStage.choose));
  }

  // ── 2. sign in ────────────────────────────────────────────────────────────

  void chooseEmail() {
    if (state.step != ConvStep.signIn) return;
    state = state.copyWith(
      signInStage: SignInStage.emailAddress,
      clearNotice: true,
    );
  }

  /// Back arrow: one stage up while the account does not exist yet.
  void back() {
    if (state.accountCreated) return;
    switch (state.step) {
      case ConvStep.signIn:
        if (state.signInStage == SignInStage.emailPassword) {
          state = state.copyWith(
            signInStage: SignInStage.emailAddress,
            clearNotice: true,
          );
        } else if (state.signInStage == SignInStage.emailAddress) {
          state = state.copyWith(
            signInStage: SignInStage.choose,
            clearNotice: true,
          );
        } else {
          // Back to the name, kept as typed. The hold stays on the server
          // until it runs out; sending again takes a fresh one.
          state = state.copyWith(
            step: ConvStep.handle,
            signInStage: SignInStage.choose,
            thread: state.thread
                .where((t) => t.step != ConvStep.signIn && !_isHandleAnswer(t))
                .toList(),
            clearHold: true,
            handlePhase: HandleCheckPhase.idle,
            clearCheckedHandle: true,
            clearNotice: true,
          );
          _scheduleCheck(state.handleDraft, immediate: true);
        }
      default:
        break;
    }
  }

  /// The email answer. Moves to the password question when it looks right.
  bool submitEmail(String email) {
    if (state.step != ConvStep.signIn ||
        state.signInStage != SignInStage.emailAddress) {
      return false;
    }
    if (!EmailRules.looksValid(email)) {
      state = state.copyWith(
        notice: 'That email does not look right.',
        noticeKind: NoticeKind.error,
      );
      return false;
    }
    state = state.copyWith(
      signInStage: SignInStage.emailPassword,
      clearNotice: true,
    );
    return true;
  }

  /// The password answer: creates the account. The celebration starts only
  /// when the server has created it and the session is open.
  Future<void> submitPassword(String email, String password) async {
    if (state.step != ConvStep.signIn ||
        state.signInStage != SignInStage.emailPassword ||
        !PasswordRules.ok(password)) {
      return;
    }
    final h = state.handleDraft;
    OnboardingAccount? account;
    var sessionOk = false;
    final ok = await _guard(() async {
      var hold = state.hold;
      final now = ref.read(onboardingClockProvider)();
      if (hold == null || hold.isExpired(now)) {
        hold = await _repo.holdHandle(h); // may throw HandleLost
        state = state.copyWith(hold: hold);
      }
      account = await _repo.registerWithEmail(
        handle: h,
        email: email.trim(),
        password: password,
        holdId: hold.holdId,
      );
      sessionOk = await ref
          .read(onboardingSessionStarterProvider)
          .start(account!);
    });
    if (!ok) return;
    if (!sessionOk) {
      state = state.copyWith(
        notice:
            'Your account is ready but we could not sign you in. '
            'Try signing in from the start.',
        noticeKind: NoticeKind.error,
      );
      return;
    }
    _accountReady(account!.handle);
  }

  /// A Google or Apple sign-in finished (the SSO service opened the session).
  /// An existing account skips the conversation.
  void ssoSucceeded({required String? username, required bool isNewUser}) {
    if (!isNewUser) {
      state = state.copyWith(existingAccount: true, busy: false);
      return;
    }
    _accountReady(username);
  }

  void ssoFailed(String message) {
    state = state.copyWith(
      busy: false,
      notice: message,
      noticeKind: NoticeKind.error,
    );
  }

  void setBusy(bool busy) => state = state.copyWith(busy: busy);

  void _accountReady(String? handle) {
    final locked = [
      for (final t in state.thread) _isHandleAnswer(t) ? t.lock() : t,
    ];
    final base = state.copyWith(
      accountCreated: true,
      accountHandle: handle,
      thread: locked,
      clearHold: true,
    );
    _enter(ConvStep.celebration, [
      for (final l in ConversationCopy.sayCelebration(handle))
        _item(ConvStep.celebration, ThreadKind.say, l),
    ], base: base);
  }

  // ── 3 and 4. celebration, access ──────────────────────────────────────────

  void continueFromCelebration() {
    if (state.step != ConvStep.celebration) return;
    _enter(ConvStep.access, [
      _item(ConvStep.access, ThreadKind.say, ConversationCopy.accessIntro),
      for (final e in ConversationCopy.accessLines.entries)
        _item(ConvStep.access, ThreadKind.say, e.value, vertical: e.key),
      for (final l in ConversationCopy.accessClosing)
        _item(ConvStep.access, ThreadKind.say, l),
    ]);
  }

  void continueFromAccess() {
    if (state.step != ConvStep.access) return;
    _enter(ConvStep.source, [
      for (final l in ConversationCopy.saySource)
        _item(ConvStep.source, ThreadKind.say, l),
      _item(ConvStep.source, ThreadKind.hint, ConversationCopy.sourceHint),
    ]);
  }

  // ── 5. how did you hear ───────────────────────────────────────────────────

  void selectSource(HeardAbout s) {
    if (state.step != ConvStep.source || state.busy) return;
    state = state.copyWith(source: s, clearNotice: true);
  }

  Future<void> submitSource({bool skip = false}) async {
    if (state.step != ConvStep.source) return;
    final choice = skip ? HeardAbout.noAnswer : state.source;
    if (choice == null) return;
    final ok = await _guard(() => _repo.saveSource(choice));
    if (!ok) return;
    final answer = _item(ConvStep.source, ThreadKind.answer, choice.label);
    final base = state.copyWith(savedSource: choice, thread: _with([answer]));
    if (choice.asksForReferralCode) {
      _enter(ConvStep.referral, [
        for (final l in ConversationCopy.sayReferral)
          _item(ConvStep.referral, ThreadKind.say, l),
      ], base: base);
    } else {
      _toInterests(base);
    }
  }

  // ── 6. referral code (only after a recommendation) ────────────────────────

  Future<void> submitReferral(String raw) async {
    if (state.step != ConvStep.referral || state.busy) return;
    final code = raw.replaceAll(RegExp(r'\s'), '').toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{4,16}$').hasMatch(code)) {
      state = state.copyWith(referralPhase: ReferralPhase.badFormat);
      return;
    }
    ReferralResult? result;
    state = state.copyWith(referralPhase: ReferralPhase.checking);
    final ok = await _guard(() async {
      result = await _repo.applyReferral(code);
    });
    if (!ok || result == null) {
      state = state.copyWith(referralPhase: ReferralPhase.idle);
      return;
    }
    switch (result!.outcome) {
      case ReferralOutcome.accepted:
        final base = state.copyWith(
          referralPhase: ReferralPhase.accepted,
          referralApplied: true,
          referrerHandle: result!.referrerHandle,
          thread: _with([
            _item(ConvStep.referral, ThreadKind.answer, code),
            _item(
              ConvStep.referral,
              ThreadKind.say,
              ConversationCopy.referralAccepted(result!.referrerHandle),
            ),
          ]),
        );
        _toInterests(base);
      case ReferralOutcome.unknown:
        state = state.copyWith(referralPhase: ReferralPhase.unknown);
      case ReferralOutcome.cannotUse:
        state = state.copyWith(referralPhase: ReferralPhase.cannotUse);
      case ReferralOutcome.tooManyTries:
        state = state.copyWith(referralPhase: ReferralPhase.tooMany);
    }
  }

  void skipReferral() {
    if (state.step != ConvStep.referral || state.busy) return;
    _toInterests(state);
  }

  // ── 7. what will you use first ────────────────────────────────────────────

  void _toInterests(ConversationState base) {
    _enter(ConvStep.interests, [
      for (final l in ConversationCopy.sayInterests)
        _item(ConvStep.interests, ThreadKind.say, l),
      _item(
        ConvStep.interests,
        ThreadKind.hint,
        ConversationCopy.interestsHint,
      ),
    ], base: base);
  }

  void toggleInterest(Vertical v) {
    if (state.step != ConvStep.interests || state.busy) return;
    final next = {...state.interests};
    next.contains(v) ? next.remove(v) : next.add(v);
    state = state.copyWith(interests: next, clearNotice: true);
  }

  Future<void> submitInterests({bool skip = false}) async {
    if (state.step != ConvStep.interests) return;
    final chosen = skip
        ? <Vertical>[]
        : (Vertical.values.where(state.interests.contains).toList());
    if (!skip && chosen.isEmpty) return;
    final ok = await _guard(() => _repo.saveInterests(chosen));
    if (!ok) return;
    final label = chosen.isEmpty
        ? 'Not sure yet'
        : chosen.map((v) => v.label).join(', ');
    _enter(ConvStep.city, [
      _item(ConvStep.interests, ThreadKind.answer, label),
      for (final l in ConversationCopy.sayCity)
        _item(ConvStep.city, ThreadKind.say, l),
    ], base: state.copyWith(savedInterests: chosen));
  }

  // ── 8. where are you ──────────────────────────────────────────────────────

  void selectCity(String c) {
    if (state.step != ConvStep.city || state.busy) return;
    state = state.copyWith(city: c, clearNotice: true);
  }

  Future<void> submitCity({bool skip = false}) async {
    if (state.step != ConvStep.city) return;
    if (skip) {
      // A skipped city stays unknown ("—"), never a default city.
      _toKyc(state);
      return;
    }
    final c = state.city;
    if (c == null) return;
    final ok = await _guard(() => _repo.saveCity(c));
    if (!ok) return;
    _toKyc(
      state.copyWith(
        savedCity: c,
        thread: _with([_item(ConvStep.city, ThreadKind.answer, c)]),
      ),
    );
  }

  void _toKyc(ConversationState base) {
    _enter(ConvStep.kyc, [
      for (final l in ConversationCopy.sayKyc)
        _item(ConvStep.kyc, ThreadKind.say, l),
    ], base: base);
  }

  // ── 10. verify now or later ───────────────────────────────────────────────

  /// "Verify now": the screen opens the existing identity screen. This only
  /// records that the check was started; the Seal waits for the server's word.
  void beginKyc() {
    if (state.step != ConvStep.kyc) return;
    state = state.copyWith(kycStarted: true, clearNotice: true);
  }

  /// Asks the server where the identity check stands. The Seal follows this,
  /// never the provider's own success screen.
  Future<void> refreshKyc() async {
    if (state.step != ConvStep.kyc) return;
    KycPhase? phase;
    final ok = await _guard(() async => phase = await _repo.kycStatus());
    if (ok && phase != null) state = state.copyWith(kyc: phase);
  }

  Future<void> kycLater() async {
    if (state.step != ConvStep.kyc) return;
    final ok = await _guard(_repo.saveKycLater);
    if (!ok) return;
    _toDone(
      state.copyWith(
        savedKycLater: true,
        thread: _with([_item(ConvStep.kyc, ThreadKind.answer, 'Later')]),
      ),
    );
  }

  void continueAfterKyc() {
    if (state.step != ConvStep.kyc || state.kyc != KycPhase.verified) return;
    _toDone(state);
  }

  // ── 11. done ──────────────────────────────────────────────────────────────

  void _toDone(ConversationState base) {
    _enter(ConvStep.done, [
      for (final l in ConversationCopy.sayDone(base.accountHandle))
        _item(ConvStep.done, ThreadKind.say, l),
    ], base: base);
  }

  Future<void> finish() async {
    if (state.step != ConvStep.done) return;
    // Only answers the server confirmed earlier. A city and the KYC choice
    // have no server field yet, so they are not sent.
    final answers = <String, dynamic>{
      if (state.savedSource != null) 'howHeard': state.savedSource!.wire,
      if (state.savedInterests != null)
        'interests': state.savedInterests!.map((v) => v.server).toList(),
    };
    final ok = await _guard(() => _repo.complete(answers));
    if (!ok) {
      if (state.noticeKind == NoticeKind.error) {
        state = state.copyWith(notice: ConversationCopy.couldNotFinish);
      }
      return;
    }
    state = state.copyWith(completed: true);
  }
}

final conversationControllerProvider =
    NotifierProvider.autoDispose<ConversationController, ConversationState>(
      ConversationController.new,
    );
