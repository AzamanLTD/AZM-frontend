// =============================================================================
// AZAMAN — "IS IT YOU?"
//
// The page in front of a locked app, and the same page asked once before the
// lock is turned on or off. Two ways to answer:
//
//   Azaman PIN   four digits on the page's own keys, checked by the server;
//   the phone    fingerprint, face or the phone's own passcode.
//
// A forgotten PIN is put right here, on the same page, which slides to the new
// steps and back (pin_reset_steps.dart). There is no texted code.
//
// Nobody is shut out: without a network the PIN cannot be checked, so the
// phone's own lock is offered then, and signing out is always there.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/pin_reset_steps.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The phone's own lock, as this page needs it. Tests give their own.
class PhoneLock {
  const PhoneLock();

  /// The phone can ask: a finger, a face or its passcode is set up.
  Future<bool> get ready => BiometricService().isDeviceSecure;

  /// The person lets fingerprint and face open the app.
  Future<bool> get allowed => BiometricService().isEnabled;

  /// A finger or a face is set up on the phone.
  Future<bool> get hasFinger => BiometricService().isAvailable;

  Future<void> allow(bool value) => BiometricService().setEnabled(value);

  Future<bool> ask(String reason) =>
      BiometricService().authenticate(reason: reason);
}

final phoneLockProvider = Provider<PhoneLock>((ref) => const PhoneLock());

/// Whether fingerprint and face can be used here, and whether the person lets
/// them open the app and approve payments.
final fingerprintChoiceProvider =
    FutureProvider.autoDispose<({bool possible, bool allowed})>((ref) async {
      final phone = ref.watch(phoneLockProvider);
      return (possible: await phone.hasFinger, allowed: await phone.allowed);
    });

class AppLockPage extends ConsumerStatefulWidget {
  const AppLockPage({
    super.key,
    required this.onProved,
    this.onSignOut,
    this.title = 'Azaman is locked',
    this.reason = 'Open Azaman',
  });

  final VoidCallback onProved;

  /// The way out when nothing else works. Null on the page that is asked from
  /// Settings, which has a back button instead.
  final Future<void> Function()? onSignOut;
  final String title;

  /// What the phone's own sheet says is being allowed.
  final String reason;

  @override
  ConsumerState<AppLockPage> createState() => _AppLockPageState();
}

class _AppLockPageState extends ConsumerState<AppLockPage>
    with WidgetsBindingObserver {
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();

  /// Null until each is known.
  bool? _phoneReady;
  bool _phoneAllowed = false;

  /// Null while it is asked, and when the server could not be reached.
  bool? _pinSet;
  bool _asked = false;
  PinResetWays? _forgotPin;

  /// On the steps to a new PIN, and the link that brought the person there.
  bool _resetting = false;
  String? _link;

  bool _busy = false;
  String? _error;
  bool _leaving = false;

  /// The phone's sheet opens by itself once. After a cancel it waits for a tap.
  bool _openedPhone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pinResetSecret.addListener(_takeLink);
    _takeLink();
    unawaited(_lookAtPhone());
    unawaited(_askServer());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pinResetSecret.removeListener(_takeLink);
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _openPhoneOnce();
  }

  /// A PIN link opened the app while it is locked: its page is behind this one,
  /// so the new PIN is chosen here.
  void _takeLink() {
    final secret = pinResetSecret.value;
    if (secret == null || widget.onSignOut == null) return;
    _link = secret;
    _resetting = true;
    // Read while the page is built, so it is let go after.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pinResetSecret.value == secret) pinResetSecret.value = null;
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// The server stored a new PIN. Google and Apple proved the account that is
  /// signed in here; a link proves the account it was sent to, which can be
  /// another one, so then the PIN itself has to open this one.
  Future<void> _newPin(String pin) async {
    final byLink = _link != null;
    setState(() {
      _resetting = false;
      _link = null;
      _pinSet = true;
      _error = null;
    });
    if (!byLink) return _proved();
    await _usePin(
      pin,
      wrong:
          'The new PIN is set for the account the link was sent to. Enter the '
          'PIN of this account.',
    );
  }

  Future<void> _lookAtPhone() async {
    final phone = ref.read(phoneLockProvider);
    var ready = false;
    var allowed = false;
    try {
      ready = await phone.ready;
      allowed = await phone.allowed;
    } catch (_) {
      // No answer is no phone lock.
    }
    if (!mounted) return;
    setState(() {
      _phoneReady = ready;
      _phoneAllowed = allowed;
    });
    _openPhoneOnce();
  }

  Future<void> _askServer() async {
    bool? set;
    PinResetWays? forgot;
    try {
      final caps = await ref.read(appUnlockGatewayProvider).capabilities();
      if (caps.known) set = caps.pinConfigured;
      forgot = caps.forgotPin;
    } catch (_) {
      // Not known. The page offers the phone's own lock then.
    }
    if (!mounted) return;
    setState(() {
      _pinSet = set;
      _forgotPin = forgot;
      _asked = true;
    });
    _openPhoneOnce();
  }

  /// The person chose a PIN over the phone, and there is one to ask for.
  bool get _pinOnly => !_phoneAllowed && _pinSet == true;
  bool get _offerPhone => _phoneReady == true && !_pinOnly;
  bool get _offerPin => _pinSet == true;

  void _openPhoneOnce() {
    if (_openedPhone || _busy || _resetting || _phoneReady != true) return;
    // Without the person's word for the phone, wait to hear about the PIN.
    if (!_phoneAllowed && !_asked) return;
    if (!_offerPhone) return;
    // The sheet can only open while the app is in front.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _openedPhone = true;
    unawaited(_usePhone());
  }

  Future<void> _usePhone() async {
    if (_busy) return;
    final lock = ref.read(appLockProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    lock.proving = true;
    var ok = false;
    try {
      ok = await ref.read(phoneLockProvider).ask(widget.reason);
    } catch (_) {
      // Refused or cancelled: the page is still here.
    } finally {
      lock.proving = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _proved();
  }

  Future<void> _usePin(String pin, {String? wrong}) async {
    if (_busy || pin.length != 4) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await ref.read(appUnlockGatewayProvider).verifyPin(pin);
    } on AppUnlockRefusal catch (refusal) {
      error = refusal.code == 'PIN_INVALID' && wrong != null
          ? wrong
          : pinRefusalWords(refusal);
      if (refusal.code == 'PIN_NOT_CONFIGURED') _pinSet = false;
    } catch (_) {
      error =
          'Your PIN could not be checked. Look at your connection and try '
          'again.';
      // The phone's own lock needs no connection.
      _phoneAllowed = true;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error != null) _pin.clear();
    });
    if (error == null) {
      _proved();
    } else {
      AzamanHaptics.warn();
      _pinFocus.requestFocus();
    }
  }

  void _proved() {
    AzamanHaptics.confirm();
    widget.onProved();
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await widget.onSignOut!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).value;
    final name = user?.username ?? '';
    return AzTwoToneFrame(
      title: widget.title,
      plainChips: true,
      showBack: widget.onSignOut == null,
      doodles: DoodlePage.settings,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Center(
                child: name.isEmpty
                    ? AzLogoMark(
                        size: const Size(72, 70),
                        outlineColor: tone.upper.textPrimary,
                        fillColor: tone.upper.textPrimary,
                        fill1: 1,
                        fill2: 1,
                        fill3: 1,
                      )
                    : AzAvatar(
                        imageUrl: user?.profilePictureUrl,
                        name: name,
                        size: 72,
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              name.isEmpty ? 'Show it is you' : 'Show it is you, @$name',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: StepSlider(
              step: _resetting ? 1 : 0,
              child: _resetting
                  ? PinResetSteps(
                      tone: tone,
                      ways: _forgotPin,
                      email: user?.email,
                      linkSecret: _link,
                      onDone: _newPin,
                      onBack: () => setState(() {
                        _resetting = false;
                        _link = null;
                        _error = null;
                      }),
                    )
                  : _proof(tone, SettingsLook.of(tone)),
            ),
          ),
        ),
      ),
    );
  }

  /// The PIN, the phone's own lock, and the way out.
  Widget _proof(AzTwoTone tone, SettingsLook look) {
    final looking = _phoneReady == null || (!_asked && !_offerPhone);
    final nothing = !looking && !_offerPhone && !_offerPin;
    final forgot = _offerPin && _forgotPin != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (looking)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: look.groundInk,
                  semanticsLabel: 'Checking how you unlock',
                ),
              ),
            ),
          ),
        if (_offerPin) ...[
          Text(
            'Azaman PIN',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: readableInk(look.danger, tone.lowerFill),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ),
        if (_offerPin)
          PinPad(
            controller: _pin,
            focusNode: _pinFocus,
            fieldKey: const ValueKey('app-lock-pin'),
            ink: look.ink,
            keyFill: tone.lowerCard,
            enabled: !_busy,
            hasError: _error != null,
            onCompleted: _usePin,
            phoneLockKey: const ValueKey('app-lock-phone'),
            onPhoneLock: _offerPhone ? _usePhone : null,
          )
        else if (_offerPhone)
          SettingsButton(
            key: const ValueKey('app-lock-phone'),
            look: look,
            solid: true,
            icon: HugeIconsStroke.fingerPrint,
            label: _phoneAllowed
                ? 'Use fingerprint, face or passcode'
                : 'Use your phone’s lock',
            busy: _busy,
            onTap: _usePhone,
          ),
        if (nothing)
          SettingsNote(
            _pinSet == null
                ? 'We could not reach Azaman to check your PIN, and '
                      'this phone has no lock of its own. Try again '
                      'when you are back online.'
                : 'This phone has no lock of its own and your '
                      'account has no Azaman PIN.',
            look: look,
          ),
        if (_asked && _pinSet == null) ...[
          const SizedBox(height: 12),
          SettingsButton(
            look: look,
            label: nothing ? 'Try again' : 'Use my PIN instead',
            fill: tone.lowerCard,
            onTap: () {
              setState(() => _asked = false);
              unawaited(_askServer());
            },
          ),
        ],
        if (!_leaving && (forgot || widget.onSignOut != null)) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: forgot && widget.onSignOut != null
                ? WrapAlignment.spaceBetween
                : WrapAlignment.center,
            children: [
              if (forgot)
                SettingsButton(
                  key: const ValueKey('app-lock-forgot-pin'),
                  look: look,
                  label: 'Forgot PIN?',
                  fill: Colors.transparent,
                  ink: look.groundInk,
                  onTap: _busy
                      ? null
                      : () => setState(() {
                          _resetting = true;
                          _error = null;
                          _pin.clear();
                        }),
                ),
              if (widget.onSignOut != null)
                SettingsButton(
                  look: look,
                  label: 'Sign out',
                  fill: Colors.transparent,
                  ink: look.groundInk,
                  onTap: () => setState(() => _leaving = true),
                ),
            ],
          ),
        ],
        if (_leaving && widget.onSignOut != null) ...[
          const SizedBox(height: 12),
          SettingsCard(
            tone: tone,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Sign out of Azaman? Anything you have not '
                      'sent is lost, and you sign in again to come '
                      'back.',
                      style: TextStyle(
                        color: look.ink,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SettingsButton(
                      key: const ValueKey('app-lock-sign-out'),
                      look: look,
                      label: 'Sign out',
                      fill: look.dangerTint,
                      ink: look.danger,
                      busy: _busy,
                      onTap: _signOut,
                    ),
                    const SizedBox(height: 8),
                    SettingsButton(
                      look: look,
                      label: 'Stay',
                      onTap: () => setState(() => _leaving = false),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Why a PIN was not taken, in words the person can act on.
String pinRefusalWords(AppUnlockRefusal refusal) {
  final left = refusal.attemptsLeft;
  return switch (refusal.code) {
    'PIN_INVALID' =>
      'That PIN is not right.'
          '${left == null ? '' : ' $left ${left == 1 ? 'try' : 'tries'} left.'}',
    'PIN_LOCKED' =>
      'Too many wrong PINs. Wait a while, or use your phone’s lock.',
    'PIN_NOT_CONFIGURED' => 'No Azaman PIN is set for this account yet.',
    'PIN_REQUIRED' || 'PIN_FORMAT_INVALID' => 'Your PIN is four digits.',
    _ => 'Your PIN could not be checked just now. Try again.',
  };
}

/// Asks once whether it is really the person. True only when they proved it.
Future<bool> askIfItIsYou(
  BuildContext context, {
  required String title,
  required String reason,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => AppLockPage(
          title: title,
          reason: reason,
          onProved: () => Navigator.of(context).pop(true),
        ),
      ),
    ) ??
    false;
