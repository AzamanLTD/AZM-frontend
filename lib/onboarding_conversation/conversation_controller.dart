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
import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_copy.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_progress.dart';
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

/// Where the conversation remembers its place between launches.
final onboardingProgressStoreProvider = Provider<OnboardingProgressStore>(
  (ref) => PrefsOnboardingProgressStore(),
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
    this.replayed = false,
  });

  final int id;
  final ConvStep step;
  final ThreadKind kind;
  final String text;

  /// Set on the "what you have access to" lines, for the icon.
  final Vertical? vertical;

  /// A locked answer cannot be edited (the handle after the account exists).
  final bool locked;

  /// Part of the history put back after a restart: shown at once, no lyric
  /// animation.
  final bool replayed;

  ThreadItem lock() => ThreadItem(
    id: id,
    step: step,
    kind: kind,
    text: text,
    vertical: vertical,
    locked: true,
    replayed: replayed,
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
    this.editing,
    this.furthest = ConvStep.handle,
    this.pendingReturn,
    this.needsResume = false,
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

  /// The step whose earlier answer is being changed, or null.
  final ConvStep? editing;

  /// The furthest step reached; later answers are kept while an earlier one
  /// is edited.
  final ConvStep furthest;

  /// While an edit opened a question that was not asked before (a changed
  /// source now asks for a referral code), the step to return to afterwards.
  final ConvStep? pendingReturn;

  /// The app was reopened with an account, but the server could not be asked
  /// where the person was. Nothing is assumed; the screen offers a retry.
  final bool needsResume;

  /// An answer bubble can be tapped to change it (design note, 6.2): the
  /// handle before the account exists, and source, interests and city after.
  /// The handle and sign-in method are locked once the account exists; a
  /// referral code cannot be taken back.
  bool canEdit(ThreadItem t) {
    if (t.kind != ThreadKind.answer || t.locked || busy || editing != null) {
      return false;
    }
    if (pendingReturn != null || completed || needsResume) return false;
    switch (t.step) {
      case ConvStep.handle:
        return !accountCreated && step == ConvStep.signIn;
      case ConvStep.source:
      case ConvStep.interests:
      case ConvStep.city:
        return accountCreated;
      default:
        return false;
    }
  }

  /// The header's back arrow: cancel an edit, step back before the account
  /// exists, or open the nearest earlier answer that can be changed.
  bool get canGoBack {
    if (busy || completed || needsResume) return false;
    if (editing != null) return true;
    if (!accountCreated) return step == ConvStep.signIn;
    if (pendingReturn != null) return false;
    return thread.any(canEdit);
  }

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
    ConvStep? editing,
    bool clearEditing = false,
    ConvStep? furthest,
    ConvStep? pendingReturn,
    bool clearPendingReturn = false,
    bool? needsResume,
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
    editing: clearEditing ? null : (editing ?? this.editing),
    furthest: furthest ?? this.furthest,
    pendingReturn: clearPendingReturn
        ? null
        : (pendingReturn ?? this.pendingReturn),
    needsResume: needsResume ?? this.needsResume,
  );
}

// ── Controller ──────────────────────────────────────────────────────────────

class ConversationController extends AutoDisposeNotifier<ConversationState> {
  Timer? _debounce;
  int _checkSeq = 0;
  int _nextId = 0;
  int _handleChecks = 0;
  int _skipped = 0;
  bool _resumeStarted = false;
  late DateTime _startedAt;
  late DateTime _stepStartedAt;
  final Map<String, String> _permChoices = {};

  // An edit takes the later part of the thread aside and puts it back after
  // the changed answer is confirmed (note 6.2: later answers are kept).
  List<ThreadItem> _editTail = const [];
  ThreadItem? _editOriginal;

  /// The motion tier word (full, lite, still) the screen resolved, added to
  /// every analytics event.
  String motionTier = 'full';

  OnboardingRepository get _repo => ref.read(onboardingRepositoryProvider);
  OnboardingPermissions get _perms => ref.read(onboardingPermissionsProvider);
  DateTime _now() => ref.read(onboardingClockProvider)();

  @override
  ConversationState build() {
    ref.onDispose(() => _debounce?.cancel());
    _startedAt = _stepStartedAt = _now();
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
    bool replayed = false,
  }) => ThreadItem(
    id: _nextId++,
    step: step,
    kind: kind,
    text: text,
    vertical: vertical,
    locked: locked,
    replayed: replayed,
  );

  List<ThreadItem> _with(List<ThreadItem> add) => [...state.thread, ...add];

  void _enter(ConvStep step, List<ThreadItem> add, {ConversationState? base}) {
    final b = base ?? state;
    state = b.copyWith(
      step: step,
      thread: [...b.thread, ...add],
      busy: false,
      clearNotice: true,
      furthest: step.index > b.furthest.index ? step : b.furthest,
    );
    _stepStartedAt = _now();
    _track(ObEvents.stepViewed, {'chapter': step.chapter});
    _persist();
  }

  // ── analytics (anonymous; see conversation_analytics.dart) ───────────────

  void _track(String name, [Map<String, Object> props = const {}]) {
    final OnboardingEvent event;
    try {
      event = OnboardingEvent.of(name, {
        'step': state.step.id,
        'tier': motionTier,
        ...props,
      });
    } on ArgumentError {
      // Personal data must never leave the phone. Loud in debug, silent in
      // release (the event is simply dropped).
      assert(false, 'onboarding event $name carried a non-anonymous value');
      return;
    }
    try {
      ref.read(onboardingAnalyticsProvider).track(event);
    } catch (_) {
      // A broken sink never breaks the conversation.
    }
  }

  /// One question answered or skipped: duration bucket and whether skipped.
  void _completed(ConvStep step, {bool skipped = false}) {
    if (skipped) _skipped++;
    _track(ObEvents.stepCompleted, {
      'step': step.id,
      'duration': durationBucket(_now().difference(_stepStartedAt)),
      'skipped': skipped ? 'yes' : 'no',
    });
  }

  // ── local progress (position only; see conversation_progress.dart) ───────

  void _persist() {
    final s = state;
    if (s.completed) return;
    final handle = s.accountCreated
        ? s.accountHandle
        : (s.hold?.handle ?? (s.handleDraft.isEmpty ? null : s.handleDraft));
    // Nothing worth keeping before a name is typed.
    if (!s.accountCreated && handle == null) return;
    final p = OnboardingProgress(
      step: s.step,
      furthest: s.furthest,
      handle: handle,
      accountCreated: s.accountCreated,
      referralApplied: s.referralApplied,
      permissions: Map.unmodifiable(_permChoices),
      savedAt: _now(),
    );
    _storeCall((st) => st.save(p));
  }

  void _storeCall(Future<void> Function(OnboardingProgressStore) op) {
    try {
      unawaited(
        op(ref.read(onboardingProgressStoreProvider)).catchError((_) {}),
      );
    } catch (_) {
      // Remembering the place is a convenience, never a requirement.
    }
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
      _track(ObEvents.offlineShown);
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
    String? result; // the anonymous word for analytics; never the handle
    try {
      final r = await _repo.checkHandle(h);
      // A slow answer about older text must never enable the wrong name.
      if (seq != _checkSeq || r.handle != state.handleDraft) return;
      switch (r) {
        case HandleFree():
          phase = HandleCheckPhase.free;
          checked = r.handle;
          result = 'free';
        case HandleTaken():
          phase = HandleCheckPhase.taken;
          suggestions = r.suggestions;
          result = 'taken';
        case HandleInvalid():
          phase = HandleCheckPhase.invalid;
          problem = r.problem;
          result = r.problem == HandleProblem.reserved ? 'reserved' : 'invalid';
      }
    } on OnboardingOffline {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.offline;
      result = 'offline';
    } on OnboardingRateLimited {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.rateLimited;
      result = 'rate_limited';
    } on OnboardingUnavailable {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.unavailable;
    } catch (_) {
      if (seq != _checkSeq) return;
      phase = HandleCheckPhase.failed;
    }
    if (result != null) {
      _handleChecks++;
      _track(ObEvents.handleChecked, {
        'result': result,
        'attempts': attemptBucket(_handleChecks),
      });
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
      _track(ObEvents.handleHold, {'result': 'lost'});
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
    _track(ObEvents.handleHold, {'result': 'held'});
    _completed(ConvStep.handle);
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

  /// Back arrow. Cancels an edit; before the account exists it goes one stage
  /// up; after it, it opens the nearest earlier answer that can be changed.
  void back() {
    if (state.busy) return;
    if (state.editing != null) {
      cancelEdit();
      return;
    }
    if (state.accountCreated) {
      for (var i = state.thread.length - 1; i >= 0; i--) {
        if (state.canEdit(state.thread[i])) {
          editAnswer(state.thread[i]);
          return;
        }
      }
      return;
    }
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
          _backToHandle();
        }
      default:
        break;
    }
  }

  /// Back to the name, kept as typed. The hold stays on the server until it
  /// runs out; sending again takes a fresh one, and the name is checked again.
  void _backToHandle() {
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

  /// Coming back to the app (or the screen) with a name held: if the hold has
  /// run out it is asked for again, never assumed. A name someone else took
  /// in the meantime sends the person back to pick again, answer kept.
  Future<void> revalidateHold() async {
    final hold = state.hold;
    if (state.step != ConvStep.signIn ||
        state.accountCreated ||
        hold == null ||
        state.busy ||
        !hold.isExpired(_now())) {
      return;
    }
    await _guard(() async {
      final fresh = await _repo.holdHandle(hold.handle);
      state = state.copyWith(hold: fresh);
    });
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
    if (!ok) {
      // A lost hold goes back to the name; that is not a sign-in failure.
      if (state.step == ConvStep.signIn) {
        _track(ObEvents.signinMethod, {'method': 'email', 'result': 'failed'});
      }
      return;
    }
    if (!sessionOk) {
      _track(ObEvents.signinMethod, {'method': 'email', 'result': 'failed'});
      state = state.copyWith(
        notice:
            'Your account is ready but we could not sign you in. '
            'Try signing in from the start.',
        noticeKind: NoticeKind.error,
      );
      return;
    }
    _track(ObEvents.signinMethod, {'method': 'email', 'result': 'ok'});
    _accountReady(account!.handle);
  }

  /// A Google or Apple sign-in finished (the SSO service opened the session).
  /// An existing account skips the conversation.
  void ssoSucceeded({
    required String? username,
    required bool isNewUser,
    String? method,
  }) {
    if (method != null) {
      _track(ObEvents.signinMethod, {'method': method, 'result': 'ok'});
    }
    if (!isNewUser) {
      state = state.copyWith(existingAccount: true, busy: false);
      return;
    }
    _accountReady(username);
  }

  void ssoFailed(String message, {String? method}) {
    if (method != null) {
      _track(ObEvents.signinMethod, {'method': method, 'result': 'failed'});
    }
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
    _completed(ConvStep.signIn);
    _enter(ConvStep.celebration, [
      for (final l in ConversationCopy.sayCelebration(handle))
        _item(ConvStep.celebration, ThreadKind.say, l),
    ], base: base);
  }

  // ── 3 and 4. celebration, access ──────────────────────────────────────────

  void continueFromCelebration() {
    if (state.step != ConvStep.celebration) return;
    _completed(ConvStep.celebration);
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
    _completed(ConvStep.access);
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
    _track(ObEvents.sourceSelected, {'option': choice.wire.toLowerCase()});
    _completed(ConvStep.source, skipped: skip);
    final answer = _item(ConvStep.source, ThreadKind.answer, choice.label);
    if (state.editing == ConvStep.source) {
      _finishSourceEdit(choice, answer);
      return;
    }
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

  /// A changed source. Later answers stay. A referral question that no longer
  /// applies goes (unless a code was already accepted: the server has no way
  /// to take a code back, so it stays); one that newly applies is asked now,
  /// and the rest of the thread comes back after it.
  void _finishSourceEdit(HeardAbout choice, ThreadItem answer) {
    final ret = state.furthest;
    var rest = _editTail;
    final hadQuestion = rest.any((t) => t.step == ConvStep.referral);
    final applied = state.referralApplied;
    final base = state.copyWith(savedSource: choice, clearEditing: true);
    if (!choice.asksForReferralCode && hadQuestion && !applied) {
      rest = rest.where((t) => t.step != ConvStep.referral).toList();
    }
    if (choice.asksForReferralCode && !hadQuestion && !applied) {
      _editTail = rest;
      _editOriginal = null;
      state = base.copyWith(
        step: ConvStep.referral,
        thread: [
          ...base.thread,
          answer,
          for (final l in ConversationCopy.sayReferral)
            _item(ConvStep.referral, ThreadKind.say, l),
        ],
        pendingReturn: ret,
        busy: false,
        clearNotice: true,
      );
      _stepStartedAt = _now();
      _persist();
      return;
    }
    _finishEdit(base, answer, rest);
  }

  /// Puts the changed answer and everything after it back, and returns to the
  /// furthest step.
  void _finishEdit(
    ConversationState base,
    ThreadItem answer, [
    List<ThreadItem>? rest,
  ]) {
    final tail = rest ?? _editTail;
    _editTail = const [];
    _editOriginal = null;
    state = base.copyWith(
      clearEditing: true,
      step: base.furthest,
      thread: [...base.thread, answer, ...tail],
      busy: false,
      clearNotice: true,
    );
    _persist();
  }

  // ── tap a bubble to change an earlier answer (note 6.2) ───────────────────

  void editAnswer(ThreadItem item) {
    if (!state.canEdit(item)) return;
    _track(ObEvents.editUsed, {'step': item.step.id});
    if (item.step == ConvStep.handle) {
      _backToHandle();
      return;
    }
    final idx = state.thread.indexWhere((t) => t.id == item.id);
    if (idx < 0) return;
    _editTail = state.thread.sublist(idx + 1);
    _editOriginal = item;
    state = state.copyWith(
      editing: item.step,
      step: item.step,
      thread: state.thread.sublist(0, idx),
      source: state.savedSource,
      interests: {...?state.savedInterests},
      city: state.savedCity,
      clearNotice: true,
    );
    _stepStartedAt = _now();
  }

  /// Leaves an edit with the old answer and everything after it as it was.
  void cancelEdit() {
    if (state.editing == null) return;
    final original = _editOriginal;
    final rest = _editTail;
    _editTail = const [];
    _editOriginal = null;
    state = state.copyWith(
      clearEditing: true,
      step: state.furthest,
      thread: [...state.thread, ?original, ...rest],
      source: state.savedSource,
      interests: {...?state.savedInterests},
      city: state.savedCity,
      clearNotice: true,
    );
  }

  // ── 6. referral code (only after a recommendation) ────────────────────────

  Future<void> submitReferral(String raw) async {
    if (state.step != ConvStep.referral || state.busy) return;
    // An issued code or a friend's username, often typed with its "@". The
    // server matches either in any letter case.
    final code = raw.replaceAll(RegExp(r'\s'), '').replaceFirst('@', '');
    if (!RegExp(r'^[A-Za-z0-9_]{3,30}$').hasMatch(code)) {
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
    _track(ObEvents.referralResult, {
      'result': switch (result!.outcome) {
        ReferralOutcome.accepted => 'accepted',
        ReferralOutcome.unknown => 'unknown',
        ReferralOutcome.cannotUse => 'blocked',
        ReferralOutcome.tooManyTries => 'rate_limited',
      },
    });
    switch (result!.outcome) {
      case ReferralOutcome.accepted:
        _completed(ConvStep.referral);
        final base = state.copyWith(
          referralPhase: ReferralPhase.accepted,
          referralApplied: true,
          referrerHandle: result!.referrerHandle,
          thread: _with([
            _item(ConvStep.referral, ThreadKind.answer, result!.code ?? code),
            _item(
              ConvStep.referral,
              ThreadKind.say,
              ConversationCopy.referralAccepted(result!.referrerHandle),
            ),
          ]),
        );
        _afterReferral(base);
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
    _completed(ConvStep.referral, skipped: true);
    _afterReferral(state);
  }

  /// Normally on to the interests question. When the question was asked
  /// because an edit changed the source, the thread that was set aside comes
  /// back and the person returns to where they were.
  void _afterReferral(ConversationState base) {
    final back = base.pendingReturn;
    if (back == null) {
      _toInterests(base);
      return;
    }
    final rest = _editTail;
    _editTail = const [];
    state = base.copyWith(
      step: back,
      thread: [...base.thread, ...rest],
      clearPendingReturn: true,
      referralPhase: ReferralPhase.idle,
      busy: false,
      clearNotice: true,
    );
    _persist();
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
    final editing = state.editing == ConvStep.interests;
    if (editing && skip) return; // an edit is a change, not a skip
    final chosen = skip
        ? <Vertical>[]
        : (Vertical.values.where(state.interests.contains).toList());
    if (!skip && chosen.isEmpty) return;
    final ok = await _guard(() => _repo.saveInterests(chosen));
    if (!ok) return;
    _track(ObEvents.interestsSelected, {
      'count': chosen.length,
      'verticals': chosen.isEmpty
          ? 'none'
          : chosen.map((v) => v.wire).join(','),
    });
    _completed(ConvStep.interests, skipped: skip);
    final label = chosen.isEmpty
        ? 'Not sure yet'
        : chosen.map((v) => v.label).join(', ');
    final answer = _item(ConvStep.interests, ThreadKind.answer, label);
    if (editing) {
      _finishEdit(state.copyWith(savedInterests: chosen), answer);
      return;
    }
    _enter(ConvStep.city, [
      answer,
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
    final editing = state.editing == ConvStep.city;
    if (editing && skip) return;
    if (skip) {
      // A skipped city stays unknown ("—"), never a default city.
      _completed(ConvStep.city, skipped: true);
      await _toPermissions(state);
      return;
    }
    final c = state.city;
    if (c == null) return;
    final ok = await _guard(() => _repo.saveCity(c));
    if (!ok) return;
    _completed(ConvStep.city);
    final answer = _item(ConvStep.city, ThreadKind.answer, c);
    if (editing) {
      _finishEdit(state.copyWith(savedCity: c), answer);
      return;
    }
    await _toPermissions(state.copyWith(savedCity: c, thread: _with([answer])));
  }

  // ── 9. permissions, one at a time ─────────────────────────────────────────
  //
  // Each is asked only when the system has not been asked yet, with its honest
  // reason, and "Not now" is always there. A permission that is already
  // decided is not asked again (asking would do nothing), and a failure of the
  // plugin ends the step, never the conversation.

  Future<PermissionAvailability> _availability(OnboardingPermission p) async {
    try {
      return await _perms.availability(p);
    } catch (_) {
      return PermissionAvailability.unavailable;
    }
  }

  Future<void> _toPermissions(ConversationState base) async {
    // The check is quick, but the buttons must not fire twice meanwhile.
    state = base.copyWith(busy: true, clearNotice: true);
    await _toNotifications();
  }

  Future<void> _toNotifications() async {
    final a = await _availability(OnboardingPermission.notifications);
    if (a == PermissionAvailability.askable) {
      _enter(ConvStep.permNotifications, _lines(ConvStep.permNotifications));
    } else {
      await _toContacts();
    }
  }

  Future<void> _toContacts() async {
    final a = await _availability(OnboardingPermission.contacts);
    if (a == PermissionAvailability.askable) {
      _enter(ConvStep.permContacts, _lines(ConvStep.permContacts));
    } else {
      _toKyc(state);
    }
  }

  /// "Allow" asks the system; "Not now" just moves on. The answer bubble
  /// appears only after the system has answered.
  Future<void> decidePermission({required bool allow}) async {
    final step = state.step;
    final OnboardingPermission perm;
    if (step == ConvStep.permNotifications) {
      perm = OnboardingPermission.notifications;
    } else if (step == ConvStep.permContacts) {
      perm = OnboardingPermission.contacts;
    } else {
      return;
    }
    if (state.busy) return;
    final key = perm.name;
    final extra = <ThreadItem>[];
    String answerText;
    String result;
    if (!allow) {
      answerText = ConversationCopy.notNow;
      result = 'not_now';
    } else {
      state = state.copyWith(busy: true, clearNotice: true);
      PermissionResult r;
      try {
        r = await _perms.request(perm);
      } catch (_) {
        r = const PermissionResult(PermissionOutcome.unavailable);
      }
      switch (r.outcome) {
        case PermissionOutcome.granted:
          result = 'allow';
          answerText = perm == OnboardingPermission.notifications
              ? ConversationCopy.notificationsOn
              : ConversationCopy.contactsAllowed;
          if (perm == OnboardingPermission.contacts) {
            extra.add(
              _item(
                step,
                ThreadKind.say,
                r.noNumber
                    ? ConversationCopy.contactHasNoNumber
                    : r.friendsFound == null
                    ? ConversationCopy.contactsUnknown
                    : ConversationCopy.friendsFound(r.friendsFound!),
              ),
            );
          }
        case PermissionOutcome.lookupFailed:
          result = 'allow';
          answerText = ConversationCopy.contactsAllowed;
          extra.add(_item(step, ThreadKind.say, ConversationCopy.lookupFailed));
        case PermissionOutcome.denied:
        case PermissionOutcome.unavailable:
          result = 'denied';
          answerText = ConversationCopy.notNow;
          extra.add(
            _item(
              step,
              ThreadKind.say,
              perm == OnboardingPermission.contacts
                  ? ConversationCopy.contactsLater
                  : ConversationCopy.permissionLater,
            ),
          );
      }
    }
    _permChoices[key] = result;
    _track(ObEvents.permissionResult, {'permission': key, 'result': result});
    _completed(step, skipped: !allow);
    state = state.copyWith(
      busy: false,
      thread: _with([_item(step, ThreadKind.answer, answerText), ...extra]),
    );
    if (step == ConvStep.permNotifications) {
      await _toContacts();
    } else {
      _toKyc(state);
    }
  }

  // ── 10. verify now or later ───────────────────────────────────────────────

  void _toKyc(ConversationState base) {
    _enter(ConvStep.kyc, [
      for (final l in ConversationCopy.sayKyc)
        _item(ConvStep.kyc, ThreadKind.say, l),
    ], base: base);
  }

  /// "Verify now": the screen opens the existing identity screen. This only
  /// records that the check was started; the Seal waits for the server's word.
  void beginKyc() {
    if (state.step != ConvStep.kyc) return;
    if (!state.kycStarted) _track(ObEvents.kycChoice, {'choice': 'now'});
    state = state.copyWith(kycStarted: true, clearNotice: true);
  }

  /// Asks the server where the identity check stands. The Seal follows this,
  /// never the provider's own success screen.
  Future<void> refreshKyc() async {
    if (state.step != ConvStep.kyc) return;
    KycPhase? phase;
    final ok = await _guard(() async => phase = await _repo.kycStatus());
    if (ok && phase != null) {
      state = state.copyWith(kyc: phase);
      final word = switch (phase!) {
        KycPhase.verified => 'confirmed',
        KycPhase.pending => 'pending',
        KycPhase.rejected => 'rejected',
        _ => null,
      };
      if (word != null) _track(ObEvents.kycResult, {'result': word});
    }
  }

  Future<void> kycLater() async {
    if (state.step != ConvStep.kyc) return;
    final ok = await _guard(_repo.saveKycLater);
    if (!ok) return;
    _track(ObEvents.kycChoice, {'choice': 'later'});
    _completed(ConvStep.kyc, skipped: true);
    _toDone(
      state.copyWith(
        savedKycLater: true,
        thread: _with([_item(ConvStep.kyc, ThreadKind.answer, 'Later')]),
      ),
    );
  }

  void continueAfterKyc() {
    if (state.step != ConvStep.kyc || state.kyc != KycPhase.verified) return;
    _completed(ConvStep.kyc);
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
    _completed(ConvStep.done);
    _track(ObEvents.completed, {
      'duration': durationBucket(_now().difference(_startedAt)),
      'skipped': _skipped,
    });
    // Done is done: nothing to resume any more.
    _storeCall((st) => st.clear());
    state = state.copyWith(completed: true);
  }

  // ── resume after the app was closed ───────────────────────────────────────
  //
  // Before the account exists only the typed name comes back, and it is
  // checked with the server again (a hold is never assumed to still be
  // there). After the account exists the SERVER says what it kept; the local
  // record only supplies what the server has no field for (how far the person
  // got, whether a code was accepted, the permission choices).

  Future<void> resume() async {
    if (_resumeStarted) return;
    _resumeStarted = true;
    OnboardingProgress? p;
    try {
      p = await ref.read(onboardingProgressStoreProvider).load();
    } catch (_) {
      p = null;
    }
    if (p == null) {
      _track(ObEvents.started, {'entry': 'first_launch'});
      _track(ObEvents.stepViewed, {'chapter': 0});
      return;
    }
    _track(ObEvents.started, {'entry': 'resumed'});
    if (!p.accountCreated) {
      _track(ObEvents.stepViewed, {'chapter': 0});
      final h = HandleRules.normalise(p.handle ?? '');
      if (h.isNotEmpty) onHandleChanged(h); // checked again, not assumed
      return;
    }
    await _resumeWithAccount(p);
  }

  /// Offered when the server could not be asked: try again.
  Future<void> retryResume() async {
    if (!state.needsResume || state.busy) return;
    _resumeStarted = false;
    state = state.copyWith(needsResume: false, clearNotice: true);
    await resume();
  }

  Future<void> _resumeWithAccount(OnboardingProgress p) async {
    state = state.copyWith(busy: true, clearNotice: true);
    ServerOnboarding server;
    try {
      server = await _repo.fetchOnboarding();
    } on OnboardingServerError catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        // The session is gone, so the record means nothing: start clean.
        _storeCall((st) => st.clear());
        state = _fresh().copyWith(
          notice: ConversationCopy.signedOut,
          noticeKind: NoticeKind.error,
        );
        return;
      }
      _resumeFailed(ConversationCopy.serverTrouble, NoticeKind.error);
      return;
    } on OnboardingOffline {
      _track(ObEvents.offlineShown);
      _resumeFailed(ConversationCopy.resumeOffline, NoticeKind.offline);
      return;
    } catch (_) {
      _resumeFailed(ConversationCopy.serverTrouble, NoticeKind.error);
      return;
    }
    if (server.completed) {
      _storeCall((st) => st.clear());
      state = state.copyWith(busy: false, completed: true);
      return;
    }
    _permChoices
      ..clear()
      ..addAll(p.permissions);
    final target = _resumeTarget(p, server);
    final heard = server.howHeard;
    final past = target.index;
    final replay = <ThreadItem>[
      if (p.handle != null)
        _item(
          ConvStep.handle,
          ThreadKind.answer,
          '@${p.handle}',
          locked: true,
          replayed: true,
        ),
      if (heard != null && past > ConvStep.source.index) ...[
        ..._lines(ConvStep.source, replayed: true),
        _item(ConvStep.source, ThreadKind.answer, heard.label, replayed: true),
      ],
      if (heard != null &&
          heard.asksForReferralCode &&
          past > ConvStep.referral.index &&
          p.furthest.index >= ConvStep.referral.index) ...[
        ..._lines(ConvStep.referral, replayed: true),
        if (p.referralApplied)
          _item(
            ConvStep.referral,
            ThreadKind.answer,
            ConversationCopy.codeAdded,
            replayed: true,
          ),
      ],
      if (past > ConvStep.interests.index) ...[
        ..._lines(ConvStep.interests, replayed: true),
        if (server.interests != null)
          _item(
            ConvStep.interests,
            ThreadKind.answer,
            server.interests!.map((v) => v.label).join(', '),
            replayed: true,
          ),
      ],
      if (past > ConvStep.city.index) ..._lines(ConvStep.city, replayed: true),
    ];
    var base = state.copyWith(
      accountCreated: true,
      accountHandle: p.handle,
      referralApplied: p.referralApplied,
      savedSource: heard,
      savedInterests: server.interests,
      thread: replay,
      furthest: p.furthest,
      step: ConvStep.handle,
      busy: false,
    );
    if (target == ConvStep.kyc) {
      // Where the identity check stands is the server's to say.
      try {
        final phase = await _repo.kycStatus();
        base = base.copyWith(
          kyc: phase,
          kycStarted:
              phase == KycPhase.pending ||
              phase == KycPhase.verified ||
              phase == KycPhase.rejected,
        );
      } catch (_) {
        // Unknown stays unknown; the Seal keeps waiting.
      }
    }
    state = base;
    await _enterStep(target);
  }

  void _resumeFailed(String message, NoticeKind kind) {
    state = state.copyWith(
      busy: false,
      needsResume: true,
      thread: [
        _item(ConvStep.handle, ThreadKind.say, ConversationCopy.welcomeBack),
      ],
      notice: message,
      noticeKind: kind,
    );
  }

  ConversationState _fresh() {
    final lines = ConversationCopy.sayHandle();
    return ConversationState(
      thread: [
        for (final l in lines) _item(ConvStep.handle, ThreadKind.say, l),
        _item(ConvStep.handle, ThreadKind.hint, ConversationCopy.handleHint),
      ],
    );
  }

  /// The first step the server has not confirmed (or the local record says
  /// was not finished). The server wins where it has a field.
  ConvStep _resumeTarget(OnboardingProgress p, ServerOnboarding server) {
    final heard = server.howHeard;
    if (heard == null) return ConvStep.source; // never kept, so ask again
    var t = p.furthest;
    if (t.index <= ConvStep.source.index) {
      t = heard.asksForReferralCode && !p.referralApplied
          ? ConvStep.referral
          : ConvStep.interests;
    }
    if (t == ConvStep.referral &&
        (!heard.asksForReferralCode || p.referralApplied)) {
      t = ConvStep.interests;
    }
    if (t.index <= ConvStep.interests.index && server.interests != null) {
      t = ConvStep.city;
    }
    return t;
  }

  Future<void> _enterStep(ConvStep t) async {
    switch (t) {
      case ConvStep.permNotifications:
        state = state.copyWith(busy: true);
        await _toNotifications();
      case ConvStep.permContacts:
        state = state.copyWith(busy: true);
        await _toContacts();
      case ConvStep.kyc:
        _toKyc(state);
      case ConvStep.done:
        _toDone(state);
      default:
        _enter(t, _lines(t));
    }
  }

  /// The say and hint lines of a step, for resuming and the permission beats.
  List<ThreadItem> _lines(ConvStep s, {bool replayed = false}) {
    ThreadItem say(String t) => _item(s, ThreadKind.say, t, replayed: replayed);
    ThreadItem hint(String t) =>
        _item(s, ThreadKind.hint, t, replayed: replayed);
    switch (s) {
      case ConvStep.source:
        return [
          for (final l in ConversationCopy.saySource) say(l),
          hint(ConversationCopy.sourceHint),
        ];
      case ConvStep.referral:
        return [for (final l in ConversationCopy.sayReferral) say(l)];
      case ConvStep.interests:
        return [
          for (final l in ConversationCopy.sayInterests) say(l),
          hint(ConversationCopy.interestsHint),
        ];
      case ConvStep.city:
        return [for (final l in ConversationCopy.sayCity) say(l)];
      case ConvStep.permNotifications:
        return [
          for (final l in ConversationCopy.sayNotifications) say(l),
          hint(ConversationCopy.notificationsHint),
        ];
      case ConvStep.permContacts:
        return [
          for (final l in ConversationCopy.sayContacts) say(l),
          hint(ConversationCopy.contactsHint),
        ];
      default:
        return const [];
    }
  }
}

final conversationControllerProvider =
    NotifierProvider.autoDispose<ConversationController, ConversationState>(
      ConversationController.new,
    );
