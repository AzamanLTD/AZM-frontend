// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE SCREEN
//
// One question at a time, in a thread of lines that flow like lyrics. It is
// the one sign-up: the tour hands off to it, and every step turns like a page
// of the tour (lib/widgets/liquid_turn).
//
// Layout (two-tone): the upper tone carries the header, the progress ticks and
// the greeter (or the celebration); the lower tone carries the thread and the
// action bar that rides the keyboard. No glow, no decorative shadow.
//
// Everything the person has answered is shown only after the server said so
// (see conversation_controller.dart). Unknown values show "—".
// =============================================================================

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_action_bar.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_copy.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_rive.dart';
import 'package:azaman/onboarding_conversation/conversation_widgets.dart';
import 'package:azaman/onboarding_conversation/lyric_flow.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/liquid_turn/az_liquid_turn.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ConversationOnboardingScreen extends ConsumerStatefulWidget {
  const ConversationOnboardingScreen({
    super.key,
    this.onFinished,
    this.onExistingAccount,
  });

  /// Called once the server confirmed the set-up. Defaults to Home, where the
  /// design note (step 11) sends the person after "Open Azaman".
  final VoidCallback? onFinished;

  /// Called when Google or Apple signed in to an account that already existed.
  final VoidCallback? onExistingAccount;

  @override
  ConsumerState<ConversationOnboardingScreen> createState() =>
      _ConversationOnboardingScreenState();
}

class _ConversationOnboardingScreenState
    extends ConsumerState<ConversationOnboardingScreen>
    with WidgetsBindingObserver {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  final LyricSkip _skip = LyricSkip();
  String _email = '';
  bool _hidePassword = true;

  /// True while the person is moving on; false after Back. Sets which side
  /// the page turn comes from.
  bool _forward = true;

  ConversationController get _ctrl =>
      ref.read(conversationControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final online = ref.read(connectivityProvider).value;
      if (online != null) _ctrl.setOnline(online);
      _focus.requestFocus();
      _resume();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _text.dispose();
    _focus.dispose();
    _skip.dispose();
    super.dispose();
  }

  /// Picks up where the person left off: the server is asked what it kept and
  /// a name typed before sign-in is checked again.
  Future<void> _resume() async {
    await _ctrl.resume();
    if (!mounted) return;
    final s = ref.read(conversationControllerProvider);
    if (s.step == ConvStep.handle && s.handleDraft.isNotEmpty) {
      _text.value = TextEditingValue(
        text: s.handleDraft,
        selection: TextSelection.collapsed(offset: s.handleDraft.length),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ctrl.revalidateHold();
    final s = ref.read(conversationControllerProvider);
    if (state == AppLifecycleState.resumed &&
        s.step == ConvStep.kyc &&
        s.kycStarted &&
        s.kyc != KycPhase.verified) {
      _ctrl.refreshKyc();
    }
  }

  bool _isTextStep(ConversationState s) =>
      s.step == ConvStep.handle ||
      s.step == ConvStep.referral ||
      (s.step == ConvStep.signIn &&
          (s.signInStage == SignInStage.emailAddress ||
              s.signInStage == SignInStage.emailPassword));

  void _onStateChange(ConversationState? prev, ConversationState next) {
    final moved =
        prev == null ||
        prev.step != next.step ||
        prev.signInStage != next.signInStage;
    if (moved) {
      if (prev != null) {
        _forward =
            next.step.index > prev.step.index ||
            (next.step == prev.step &&
                next.signInStage.index >= prev.signInStage.index);
      }
      if (next.step == ConvStep.handle) {
        _text.value = TextEditingValue(
          text: next.handleDraft,
          selection: TextSelection.collapsed(offset: next.handleDraft.length),
        );
      } else {
        _text.clear();
      }
      if (_isTextStep(next)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focus.requestFocus();
        });
      } else {
        _focus.unfocus();
      }
      if (prev != null && prev.step != next.step) _announce(next);
    }
    if (next.completed && !(prev?.completed ?? false)) {
      (widget.onFinished ?? () => context.go(AzRoutes.shell))();
    }
    if (next.existingAccount && !(prev?.existingAccount ?? false)) {
      (widget.onExistingAccount ?? () => context.go(AzRoutes.shell))();
    }
  }

  /// A step's lines are read once, as one announcement, not word by word.
  void _announce(ConversationState s) {
    final lines = s.thread
        .where((t) => t.step == s.step && t.kind != ThreadKind.answer)
        .map((t) => t.text)
        .join(' ');
    if (lines.isEmpty) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      lines,
      Directionality.of(context),
    );
  }

  // ── sign-in with Google or Apple ──────────────────────────────────────────

  Future<void> _sso(SsoProvider provider) async {
    final ctrl = _ctrl;
    final method = provider == SsoProvider.google ? 'google' : 'apple';
    ctrl.setBusy(true);
    try {
      final svc = ref.read(ssoServiceProvider);
      final res = provider == SsoProvider.google
          ? await svc.signInWithGoogle(ref)
          : await svc.signInWithApple(ref);
      ctrl.setBusy(false);
      ctrl.ssoSucceeded(
        username: res.user.username,
        isNewUser: res.isNewUser,
        method: method,
      );
    } on SsoCancelledException {
      ctrl.setBusy(false);
    } on SsoNotConfiguredException catch (e) {
      ctrl.ssoFailed(e.reason, method: method);
    } on SsoException catch (e) {
      ctrl.ssoFailed(e.message, method: method);
    } catch (_) {
      ctrl.ssoFailed(ConversationCopy.serverTrouble, method: method);
    }
  }

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(conversationControllerProvider);
    final theme = ref.watch(themeProvider);
    // Two tones, like Home and the tour: the mode's panel colour above, the
    // member's card colour below, each with its own ink.
    final tone = AzTwoTone.of(theme);
    final upperColors = tone.upper;
    final colors = tone.lower;
    final tier = azTierOf(context, ref);
    final anim = ref.watch(onboardingAnimationsProvider);
    _ctrl.motionTier = tier.name;

    ref.listen<ConversationState>(
      conversationControllerProvider,
      _onStateChange,
    );
    ref.listen<AsyncValue<bool>>(connectivityProvider, (_, next) {
      final v = next.value;
      if (v != null) _ctrl.setOnline(v);
    });

    final mq = MediaQuery.of(context);
    final scale = mq.textScaler.scale(16) / 16;
    final availableH = mq.size.height - mq.viewInsets.bottom;
    final short = availableH < 520;
    final showGreeter = scale < 1.3 && !short;
    final upperInk = upperColors.textPrimary;
    // On a tall phone the greeter takes the room the thread would leave
    // empty while it is still short (the name and sign-in questions); later
    // the thread needs the room. Decided from the full height, not the
    // keyboard's, so the mark never jumps when the keyboard opens.
    final tall = mq.size.height > 720 && s.step.index <= ConvStep.signIn.index;

    final mood = switch (s.handlePhase) {
      HandleCheckPhase.free => 1,
      HandleCheckPhase.taken || HandleCheckPhase.invalid => 2,
      _ => 0,
    };

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: tone.upperFill,
      body: AzLiquidTurnHost(
        // Keep questions and answers on one canvas between chapter changes.
        turnKey: s.step.index < ConvStep.celebration.index
            ? 0
            : s.step == ConvStep.celebration
            ? 1
            : 2,
        forward: _forward,
        tier: tier,
        bandColor: azLiquidBandColor(theme),
        child: Column(
          children: [
            // ── upper tone ──
            Stack(
              children: [
                Positioned.fill(
                  child: AzDoodleWallpaper(
                    page: DoodlePage.home,
                    ink: upperInk,
                    fadeBottom: AzTwoToneFrame.doodleFade,
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      children: [
                        ConvHeader(
                          state: s,
                          colors: upperColors,
                          onBack: _ctrl.back,
                          onSignIn: s.step == ConvStep.handle
                              ? () => context.go(AzRoutes.login)
                              : null,
                        ),
                        if (s.step == ConvStep.celebration && scale < 1.6)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: anim.build(
                              context,
                              SlotRequest(
                                slot: OnboardingSlot.celebrate,
                                tier: tier,
                                accent: colors.accent,
                                ink: upperInk,
                                size: short ? 72 : 120,
                                handle: s.accountHandle,
                              ),
                            ),
                          )
                        else if (showGreeter)
                          Padding(
                            padding: EdgeInsets.only(
                              top: tall ? 16 : 0,
                              bottom: tall ? 24 : 12,
                            ),
                            child: anim.build(
                              context,
                              SlotRequest(
                                slot: OnboardingSlot.greeter,
                                tier: tier,
                                accent: colors.accent,
                                ink: upperInk,
                                size: tall ? 96 : 56,
                                listening: _focus.hasFocus,
                                mood: mood,
                                offline: !s.online,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            // ── lower tone ──
            Expanded(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: tone.lowerFill,
                  shape: const ContinuousRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(40),
                    ),
                  ),
                ),
                child: PrintField(
                  child: Column(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          // Finishes the lines still arriving. Never touches
                          // focus, so the keyboard stays where it is.
                          onTap: _skip.finishAll,
                          child: ConvThread(
                            state: s,
                            colors: colors,
                            tier: tier,
                            skip: _skip,
                            choices: _choices(context, s, colors, tier),
                            onEdit: _ctrl.editAnswer,
                          ),
                        ),
                      ),
                      _bar(context, s, colors, tier, anim),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── the choices that live in the thread ───────────────────────────────────

  Widget _choices(
    BuildContext context,
    ConversationState s,
    AzamanColors colors,
    AzTier tier,
  ) {
    switch (s.step) {
      case ConvStep.signIn:
        if (s.signInStage != SignInStage.choose) return const SizedBox.shrink();
        final apple = ConvMethodRow(
          id: 'apple',
          colors: colors,
          leading: Icon(
            HugeIconsStroke.apple01,
            size: 24,
            color: colors.textPrimary,
          ),
          title: 'Continue with Apple',
          onTap: s.busy ? null : () => _sso(SsoProvider.apple),
        );
        final google = ConvMethodRow(
          id: 'google',
          colors: colors,
          leading: const GoogleLogo(size: 22),
          title: 'Continue with Google',
          onTap: s.busy ? null : () => _sso(SsoProvider.google),
        );
        final ios = defaultTargetPlatform == TargetPlatform.iOS;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Phone sign-up needs server routes that do not exist yet, so it
            // is shown honestly as unavailable instead of pretending.
            ConvMethodRow(
              id: 'phone',
              colors: colors,
              leading: Icon(
                HugeIconsStroke.smartPhone01,
                size: 24,
                color: colors.textTertiary,
              ),
              title: 'Phone number',
              subtitle: 'Not available yet',
              onTap: null,
            ),
            if (ios) ...[apple, google] else ...[google, apple],
            ConvMethodRow(
              id: 'email',
              colors: colors,
              leading: Icon(
                HugeIconsStroke.mail01,
                size: 24,
                color: colors.textPrimary,
              ),
              title: 'Email and password',
              onTap: s.busy ? null : _ctrl.chooseEmail,
            ),
          ],
        );
      case ConvStep.source:
        return ConvChipGroup<HeardAbout>(
          colors: colors,
          values: [
            for (final v in HeardAbout.values)
              if (v != HeardAbout.noAnswer) v,
          ],
          label: (v) => v.label,
          isSelected: (v) => s.source == v,
          onTap: _ctrl.selectSource,
          idOf: (v) => v.wire,
        );
      case ConvStep.interests:
        return ConvChipGroup<Vertical>(
          colors: colors,
          values: Vertical.values,
          label: (v) => v.label,
          icon: verticalIcon,
          isSelected: (v) => s.interests.contains(v),
          onTap: _ctrl.toggleInterest,
          idOf: (v) => v.wire,
        );
      case ConvStep.city:
        return ConvChipGroup<String>(
          colors: colors,
          values: kOnboardingCities,
          label: (v) => v,
          isSelected: (v) => s.city == v,
          onTap: _ctrl.selectCity,
          idOf: (v) => v.toLowerCase().replaceAll(' ', '_'),
        );
      case ConvStep.permNotifications:
      case ConvStep.permContacts:
        return Align(
          alignment: Alignment.centerLeft,
          child: ExcludeSemantics(
            child: Container(
              key: const Key('conv-permission-icon'),
              width: 64,
              height: 64,
              decoration: ShapeDecoration(
                color: colors.accent.withValues(alpha: 0.14),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
              child: Icon(
                s.step == ConvStep.permNotifications
                    ? HugeIconsStroke.notification01
                    : HugeIconsStroke.contact01,
                size: 30,
                color: colors.accent,
              ),
            ),
          ),
        );
      case ConvStep.kyc:
        final seal = switch (s.kyc) {
          KycPhase.verified => AzSealState.confirmed,
          KycPhase.rejected => AzSealState.failed,
          _ => AzSealState.waiting,
        };
        final text = switch (s.kyc) {
          KycPhase.verified => 'Verified.',
          KycPhase.rejected =>
            'We could not verify you. You can try again or do it later.',
          KycPhase.pending => 'Waiting for the check to finish.',
          _ => s.kycStarted ? 'Checking the status.' : null,
        };
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              ExcludeSemantics(
                child: AzSeal(
                  key: const Key('conv-kyc-seal'),
                  state: seal,
                  accent: colors.accent,
                  size: 96,
                  animate: tier == AzTier.full,
                ),
              ),
              if (text != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      text,
                      key: const Key('conv-kyc-status'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // ── the action bar for the current step ───────────────────────────────────

  BarTextField _field(
    AzamanColors colors, {
    required String hint,
    required ValueChanged<String> onChanged,
    required ValueChanged<String> onSubmitted,
    String? prefix,
    bool obscure = false,
    TextInputType keyboard = TextInputType.text,
    TextCapitalization caps = TextCapitalization.none,
    Iterable<String>? hints,
    TextInputAction action = TextInputAction.send,
    Widget? suffix,
    int? maxLength,
  }) => BarTextField(
    controller: _text,
    focusNode: _focus,
    colors: colors,
    hint: hint,
    prefix: prefix,
    obscure: obscure,
    keyboardType: keyboard,
    textCapitalization: caps,
    autofillHints: hints,
    textInputAction: action,
    suffix: suffix,
    maxLength: maxLength,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );

  Widget _bar(
    BuildContext context,
    ConversationState s,
    AzamanColors colors,
    AzTier tier,
    OnboardingAnimationSet anim,
  ) {
    final noticeIcon = switch (s.noticeKind) {
      NoticeKind.offline => HugeIconsStroke.wifiOff01,
      _ => HugeIconsStroke.alert02,
    };
    Widget? input;
    Widget? status;
    var send = SendState.disabled;
    VoidCallback? onSend;
    var actions = <BarAction>[];

    if (s.needsResume) {
      return ConversationActionBar(
        colors: colors,
        tier: tier,
        animations: anim,
        notice: s.notice,
        noticeIcon: noticeIcon,
        sendState: SendState.disabled,
        actions: [
          BarAction(
            id: 'retry',
            label: 'Try again',
            primary: true,
            busy: s.busy,
            onPressed: s.busy ? null : _ctrl.retryResume,
          ),
        ],
      );
    }

    final editing = s.editing == s.step;
    switch (s.step) {
      case ConvStep.handle:
        input = _field(
          colors,
          hint: 'yourname',
          prefix: '@',
          hints: const [AutofillHints.newUsername],
          maxLength: 40,
          onChanged: _ctrl.onHandleChanged,
          onSubmitted: (_) => _ctrl.submitHandle(),
        );
        status = ConvHandleStatus(
          state: s,
          colors: colors,
          tier: tier,
          animations: anim,
          onPick: (h) {
            _ctrl.pickSuggestion(h);
            _text.value = TextEditingValue(
              text: h,
              selection: TextSelection.collapsed(offset: h.length),
            );
          },
        );
        send = s.busy
            ? SendState.busy
            : (s.canSendHandle && s.online
                  ? SendState.ready
                  : SendState.disabled);
        onSend = _ctrl.submitHandle;
      case ConvStep.signIn:
        if (s.signInStage == SignInStage.emailAddress) {
          input = _field(
            colors,
            hint: 'Email',
            keyboard: TextInputType.emailAddress,
            hints: const [AutofillHints.email],
            action: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _sendEmail(),
          );
          send = EmailRules.looksValid(_text.text)
              ? SendState.ready
              : SendState.disabled;
          onSend = _sendEmail;
        } else if (s.signInStage == SignInStage.emailPassword) {
          input = _field(
            colors,
            hint: 'Password',
            obscure: _hidePassword,
            hints: const [AutofillHints.newPassword],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _sendPassword(),
            suffix: SizedBox.square(
              dimension: kBarTarget,
              child: IconButton(
                key: const Key('conv-password-toggle'),
                tooltip: _hidePassword ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(
                  _hidePassword
                      ? HugeIconsStroke.view
                      : HugeIconsStroke.viewOff,
                  size: 22,
                  color: colors.textSecondary,
                ),
              ),
            ),
          );
          status = ConvPasswordChecklist(password: _text.text, colors: colors);
          send = s.busy
              ? SendState.busy
              : (PasswordRules.ok(_text.text) && s.online
                    ? SendState.ready
                    : SendState.disabled);
          onSend = _sendPassword;
        }
      case ConvStep.celebration:
        actions = [
          BarAction(
            id: 'continue',
            label: 'Continue',
            primary: true,
            onPressed: _ctrl.continueFromCelebration,
          ),
        ];
      case ConvStep.access:
        actions = [
          BarAction(
            id: 'continue',
            label: 'Continue',
            primary: true,
            onPressed: _ctrl.continueFromAccess,
          ),
        ];
      case ConvStep.source:
        actions = editing
            ? _editActions(
                s,
                changed: s.source != null && s.source != s.savedSource,
                onSave: () => _ctrl.submitSource(),
              )
            : [
                BarAction(
                  id: 'continue',
                  label: 'Continue',
                  primary: true,
                  busy: s.busy,
                  onPressed: s.source == null
                      ? null
                      : () => _ctrl.submitSource(),
                ),
                BarAction(
                  id: 'skip',
                  label: "I'd rather not say",
                  onPressed: s.busy
                      ? null
                      : () => _ctrl.submitSource(skip: true),
                ),
              ];
      case ConvStep.referral:
        input = _field(
          colors,
          hint: 'Code or username',
          caps: TextCapitalization.none,
          maxLength: 32,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _ctrl.submitReferral(_text.text),
        );
        status = ConvReferralStatus(state: s, colors: colors);
        send = s.busy
            ? SendState.busy
            : (_text.text.trim().length >= 3 && s.online
                  ? SendState.ready
                  : SendState.disabled);
        onSend = () => _ctrl.submitReferral(_text.text);
        actions = [
          BarAction(
            id: 'skip',
            label: "I don't have it",
            onPressed: s.busy ? null : _ctrl.skipReferral,
          ),
        ];
      case ConvStep.interests:
        actions = editing
            ? _editActions(
                s,
                changed:
                    s.interests.isNotEmpty &&
                    !_sameInterests(s.interests, s.savedInterests),
                onSave: () => _ctrl.submitInterests(),
              )
            : [
                BarAction(
                  id: 'continue',
                  label: 'Continue',
                  primary: true,
                  busy: s.busy,
                  onPressed: s.interests.isEmpty
                      ? null
                      : () => _ctrl.submitInterests(),
                ),
                BarAction(
                  id: 'skip',
                  label: 'Not sure yet',
                  onPressed: s.busy
                      ? null
                      : () => _ctrl.submitInterests(skip: true),
                ),
              ];
      case ConvStep.city:
        actions = editing
            ? _editActions(
                s,
                changed: s.city != null && s.city != s.savedCity,
                onSave: () => _ctrl.submitCity(),
              )
            : [
                BarAction(
                  id: 'continue',
                  label: 'Continue',
                  primary: true,
                  busy: s.busy,
                  onPressed: s.city == null ? null : () => _ctrl.submitCity(),
                ),
                BarAction(
                  id: 'skip',
                  label: 'Skip',
                  onPressed: s.busy ? null : () => _ctrl.submitCity(skip: true),
                ),
              ];
      case ConvStep.permNotifications:
      case ConvStep.permContacts:
        actions = [
          BarAction(
            id: 'allow',
            // Contacts opens a picker, so the button says so.
            label: s.step == ConvStep.permContacts
                ? ConversationCopy.chooseContact
                : 'Allow',
            primary: true,
            busy: s.busy,
            onPressed: s.busy
                ? null
                : () => _ctrl.decidePermission(allow: true),
          ),
          BarAction(
            id: 'not-now',
            label: 'Not now',
            onPressed: s.busy
                ? null
                : () => _ctrl.decidePermission(allow: false),
          ),
        ];
      case ConvStep.kyc:
        if (s.kyc == KycPhase.verified) {
          actions = [
            BarAction(
              id: 'continue',
              label: 'Continue',
              primary: true,
              onPressed: _ctrl.continueAfterKyc,
            ),
          ];
        } else {
          actions = [
            BarAction(
              id: 'verify',
              label: !s.kycStarted
                  ? 'Verify now'
                  : (s.kyc == KycPhase.rejected ? 'Try again' : 'Check status'),
              primary: true,
              busy: s.busy,
              onPressed: !s.kycStarted || s.kyc == KycPhase.rejected
                  ? _openKyc
                  : _ctrl.refreshKyc,
            ),
            BarAction(
              id: 'later',
              label: 'Later',
              onPressed: s.busy ? null : _ctrl.kycLater,
            ),
          ];
        }
      case ConvStep.done:
        actions = [
          BarAction(
            id: 'open',
            label: 'Open Azaman',
            primary: true,
            busy: s.busy,
            onPressed: _ctrl.finish,
          ),
        ];
    }

    return ConversationActionBar(
      colors: colors,
      tier: tier,
      animations: anim,
      status: status,
      notice: s.notice,
      noticeIcon: noticeIcon,
      input: input,
      sendState: send,
      onSend: onSend,
      actions: actions,
    );
  }

  List<BarAction> _editActions(
    ConversationState s, {
    required bool changed,
    required VoidCallback onSave,
  }) => [
    BarAction(
      id: 'save',
      label: 'Save change',
      primary: true,
      busy: s.busy,
      onPressed: changed && !s.busy ? onSave : null,
    ),
    BarAction(
      id: 'cancel',
      label: 'Cancel',
      onPressed: s.busy ? null : _ctrl.cancelEdit,
    ),
  ];

  bool _sameInterests(Set<Vertical> now, List<Vertical>? saved) =>
      now.length == (saved?.length ?? 0) && now.containsAll(saved ?? const []);

  /// Opens the identity screen (it uses `/kyc/status` and `/kyc/initialize`),
  /// then asks the server where the check stands.
  Future<void> _openKyc() async {
    _ctrl.beginKyc();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const KycVerificationScreen()),
    );
    if (mounted) await _ctrl.refreshKyc();
  }

  void _sendEmail() {
    final e = _text.text.trim();
    _email = e;
    _ctrl.submitEmail(e);
  }

  void _sendPassword() {
    _ctrl.submitPassword(_email, _text.text);
  }
}
