// =============================================================================
// AZAMAN — UNLOCK YOUR MONEY
//
// The page the launcher opens while money is locked, and the only one that asks
// anywhere else (services/money_unlock_flow.dart). In this order, always:
//
//   the phone   its fingerprint or face check comes up over the page at once.
//               Whatever opened money last time makes no difference;
//   Azaman PIN  the pad is already there, for a phone that has neither, and for
//               when the check fails or is cancelled. A key on the pad brings
//               the check back.
//
// A forgotten PIN is put right here, on the same page, which slides to the
// steps and back (pin_reset_steps.dart). An account with no PIN makes its first
// one here, and one with an authenticator can use its code.
//
// A finger or a face opens nothing until this account's own PIN was given on
// this phone (services/finger_owner.dart). After the first right PIN the page
// asks, once, whether they should open it from then on.
//
// On a money page that locked again while the person was away the page rests:
// it asks nothing until they touch it, because opening the app never asks.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/pin_strength.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/pin_reset_steps.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// In the order they slide.
enum _Step { resting, pin, create, again, authenticator, forgot, finger }

class MoneyUnlockPage extends ConsumerStatefulWidget {
  const MoneyUnlockPage({
    super.key,
    required this.onProved,
    required this.onClose,
    this.title = 'Unlock your money',
    this.reason = 'Unlock your money',
    this.resting = false,
    this.pinOnly = false,
  });

  /// The phone, or the server, said it was them.
  final VoidCallback onProved;

  /// Back to where the person was.
  final VoidCallback onClose;
  final String title;

  /// What the phone's own sheet says is being allowed.
  final String reason;

  /// Starts asking only when the person touches Unlock.
  final bool resting;

  /// Asks for the PIN and offers no finger.
  final bool pinOnly;

  @override
  ConsumerState<MoneyUnlockPage> createState() => _MoneyUnlockPageState();
}

class _MoneyUnlockPageState extends ConsumerState<MoneyUnlockPage>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();

  late _Step _step = widget.resting ? _Step.resting : _Step.pin;

  /// What the server says this account can use. Null until it answered, and
  /// still null when it could not be reached.
  AppUnlockCapabilities? _caps;

  /// The phone has a finger or a face, and the person lets it open money.
  bool _finger = false;

  /// The phone's sheet is up. The pad under it stays as it is.
  bool _askingPhone = false;
  bool _checking = false;
  bool _proved = false;
  bool _left = false;

  /// Counts the times the person left the app. An answer to what was asked
  /// before that opens nothing: somebody else may be holding the phone.
  int _away = 0;
  String? _error;

  /// The first of the two entries of a new PIN. Never shown, sent or logged.
  String _first = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_askServer());
    unawaited(_lookAtPhone(ask: !widget.resting));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _first = '';
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused || _left) return;
    // The phone's own sheet covers the app too.
    if (_askingPhone || BiometricService.sheetUp) return;
    _away++;
    if (_step != _Step.finger) return;
    _proved = _checking = false;
    _go(_home);
  }

  // ── The phone ──────────────────────────────────────────────────────────────

  Future<void> _lookAtPhone({required bool ask}) async {
    if (widget.pinOnly) return;
    final phone = ref.read(phoneLockProvider);
    var finger = false, changed = false;
    try {
      changed = await phone.changed;
      finger = !changed && await phone.hasFinger && await phone.allowed;
    } catch (_) {
      // No answer is no fingerprint: the pad is already there.
    }
    if (!mounted) return;
    setState(() {
      _finger = finger;
      if (changed) {
        _error =
            'The fingerprints or faces on this phone have changed. Enter your '
            'PIN.';
      }
    });
    if (ask && finger) await _askPhone();
  }

  Future<void> _askPhone() async {
    if (_askingPhone || _checking || _proved) return;
    setState(() {
      _askingPhone = true;
      _error = null;
    });
    final ok = await _phoneSays(widget.reason);
    if (!mounted) return;
    setState(() => _askingPhone = false);
    // Refused or cancelled needs no words: the pad is still here.
    if (ok) _leave();
  }

  Future<bool> _phoneSays(String reason, {bool passcode = false}) async {
    try {
      return await ref.read(phoneLockProvider).ask(reason, passcode: passcode);
    } catch (_) {
      return false;
    }
  }

  void _start() {
    AzamanHaptics.nav();
    _go(_home);
    if (_finger) unawaited(_askPhone());
  }

  // ── The server ─────────────────────────────────────────────────────────────

  AppUnlockGateway get _gateway => ref.read(appUnlockGatewayProvider);

  Future<void> _askServer() async {
    AppUnlockCapabilities? caps;
    try {
      caps = await _gateway.capabilities();
    } catch (_) {
      // Not known. The pad stays: the server says it again when a PIN is sent.
    }
    if (!mounted || caps == null || !caps.known) return;
    setState(() => _caps = caps);
    // Not while they are in the middle of something else.
    if (_step == _Step.pin && _input.text.isEmpty) _go(_home, error: _error);
  }

  /// Where this account starts: its PIN, unless the server said it has none.
  _Step get _home {
    final caps = _caps;
    if (caps == null || caps.pinConfigured) return _Step.pin;
    if (caps.authenticatorConfigured) return _Step.authenticator;
    return _gateway is PinCreationGateway ? _Step.create : _Step.pin;
  }

  Future<void> _check(Future<void> Function() ask) async {
    if (_checking || _proved) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final away = _away;
    String? error;
    var noPin = false;
    try {
      await ask();
    } on AppUnlockRefusal catch (refusal) {
      error = unlockRefusalWords(refusal);
      noPin = refusal.code == 'PIN_NOT_CONFIGURED';
    } catch (_) {
      error =
          'We could not reach Azaman. Look at your connection and try again.';
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (away != _away) return _refuse('You left the app. Enter it again.');
    if (error == null) return _done();
    _refuse(error);
    if (noPin) await _askServer();
  }

  void _usePin(String pin) => unawaited(_check(() => _gateway.verifyPin(pin)));

  /// The server stored it. It opens money the way any PIN does: when the server
  /// says it is the PIN of this account.
  void _useNewPin(String pin) {
    _go(_Step.pin);
    _usePin(pin);
  }

  void _useCode(String code) =>
      unawaited(_check(() => _gateway.verifyTotp(code)));

  // ── A first PIN ────────────────────────────────────────────────────────────

  void _choose(String pin) {
    final weak = weakPinReason(pin);
    if (weak != null) return _refuse(weak);
    _first = pin;
    _go(_Step.again);
  }

  void _again(String pin) {
    if (pin != _first) {
      _go(_Step.create);
      return _refuse('Those two were not the same. Choose your PIN again.');
    }
    unawaited(_savePin(pin));
  }

  Future<void> _savePin(String pin) async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    // Making a PIN opens money. On a phone with a lock of its own the person
    // answers that first, or anyone holding the phone could make one.
    final phone = ref.read(phoneLockProvider);
    var guarded = false;
    try {
      guarded = await phone.ready;
    } catch (_) {
      // No answer is no lock.
    }
    if (!mounted) return;
    if (guarded &&
        !await _phoneSays('Create your Azaman PIN', passcode: true)) {
      if (!mounted) return;
      return _notSaved(
        'Your phone did not confirm it was you, so your PIN was not saved.',
      );
    }
    if (!mounted) return;
    final gateway = _gateway;
    if (gateway is! PinCreationGateway) return;
    final away = _away;
    var saved = false;
    try {
      await (gateway as PinCreationGateway).createPin(pin);
      saved = true;
      // What opens money is the server's word on the PIN it just stored.
      await gateway.verifyPin(pin);
    } catch (e) {
      if (!mounted) return;
      final code = e is AppUnlockRefusal ? e.code : null;
      if (!saved &&
          code != 'PIN_CURRENT_REQUIRED' &&
          code != 'PIN_ROTATION_CONFLICT') {
        return _notSaved(
          code == 'PIN_LOCKED'
              ? 'Too many tries. Your PIN was not saved. Try again later.'
              : 'Your PIN was not saved. Look at your connection and try again.',
        );
      }
      setState(() {
        _checking = false;
        _caps = const AppUnlockCapabilities(
          pinConfigured: true,
          authenticatorConfigured: false,
          phoneVerified: false,
        );
      });
      _go(_Step.pin);
      _refuse(
        saved
            ? 'Your PIN is saved. Enter it to unlock.'
            : 'This account already has a PIN. Enter it to unlock.',
      );
      return _askServer();
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (away != _away) {
      _go(_Step.pin);
      return _refuse('Your PIN is saved. Enter it to unlock.');
    }
    _done();
  }

  void _notSaved(String why) {
    setState(() => _checking = false);
    _go(_Step.create);
    _refuse(why);
  }

  // ── Moving about ───────────────────────────────────────────────────────────

  void _go(_Step step, {String? error}) => setState(() {
    if (step != _Step.again) _first = '';
    _step = step;
    _error = error;
    _input.clear();
  });

  void _refuse(String why) {
    AzamanHaptics.warn();
    setState(() {
      _error = why;
      _input.clear();
    });
    _focus.requestFocus();
  }

  /// The server said yes. Money is theirs; one question may come first.
  Future<void> _done() async {
    if (_proved) return;
    _proved = true;
    final away = _away;
    var ask = false;
    if (!widget.pinOnly) {
      final phone = ref.read(phoneLockProvider);
      try {
        ask = await phone.hasFinger && await phone.undecided;
      } catch (_) {
        // No answer is no question.
      }
    }
    if (!mounted) return;
    if (away != _away) {
      _proved = false;
      return;
    }
    ask ? _go(_Step.finger) : _leave();
  }

  void _leave() {
    if (_left) return;
    _left = _proved = true;
    AzamanHaptics.confirm();
    widget.onProved();
  }

  Future<void> _letFinger(bool yes) async {
    if (_checking || _askingPhone) return;
    final phone = ref.read(phoneLockProvider);
    final away = _away;
    setState(() => _checking = true);
    String? problem;
    try {
      if (!yes) {
        await phone.notNow();
      } else if (await phone.ask(
        'Use your fingerprint or face for your money',
      )) {
        await phone.allow(true);
      } else {
        problem = 'Your phone did not confirm it was you.';
      }
    } on PhoneLockFault catch (e) {
      problem = e.message;
    } catch (_) {
      problem = yes ? 'Not saved. Try again, or do it later.' : null;
    }
    if (!mounted || away != _away) return;
    if (problem == null) return _leave();
    setState(() {
      _checking = false;
      _error = problem;
    });
  }

  /// One step back, or null at the first one.
  VoidCallback? get _back => switch (_step) {
    _Step.again => () => _go(_Step.create),
    _Step.forgot => () => _go(_Step.pin),
    _Step.authenticator when _home != _step => () => _go(_home),
    // The PIN was right already: leaving the question is not a refusal.
    _Step.finger => _leave,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).value;
    final name = user?.username ?? '';
    final back = _back;
    return PopScope(
      canPop: back == null,
      onPopInvokedWithResult: (left, _) {
        if (!left) back?.call();
      },
      child: AzTwoToneFrame(
        title: widget.title,
        plainChips: true,
        showBack: false,
        doodles: DoodlePage.settings,
        actions: [
          AzFrameIconButton(
            key: const ValueKey('unlock-close'),
            icon: HugeIconsStroke.cancel01,
            label: 'Close',
            onTap: _step == _Step.finger ? _leave : widget.onClose,
          ),
        ],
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
                _step == _Step.resting
                    ? 'Your money locked while you were away'
                    : name.isEmpty
                    ? 'Show it is you'
                    : 'Show it is you, @$name',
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
                step: _step.index,
                child: _step == _Step.forgot
                    ? PinResetSteps(
                        tone: tone,
                        ways: _caps?.forgotPin,
                        email: user?.email,
                        onDone: _useNewPin,
                        onBack: _back,
                      )
                    : _proof(tone, SettingsLook.of(tone)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  (String, String?) get _words => switch (_step) {
    _Step.create => (
      'Create your PIN',
      _isDemo
          ? 'Demo: any four digits that are not easy to guess.'
          : 'Four digits that open your money when your finger or face will '
                'not do. Not 1234 or 0000.',
    ),
    _Step.again => ('Type it again', 'The same four digits once more.'),
    _Step.finger => (
      'Use your finger or face next time?',
      'Every fingerprint and face saved on this phone will open this account. '
          'Say yes only on your own phone.',
    ),
    _Step.authenticator => (
      'Authenticator code',
      'The six digits your authenticator app shows now.',
    ),
    _ => ('Azaman PIN', _isDemo ? 'Demo: the PIN is 1234.' : null),
  };

  bool get _isDemo => _gateway is DemoAppUnlockGateway;

  Widget _proof(AzTwoTone tone, SettingsLook look) {
    if (_step == _Step.resting) {
      return SettingsButton(
        key: const ValueKey('unlock-start'),
        look: look,
        solid: true,
        icon: _finger ? _phoneIcon : HugeIconsStroke.squareUnlock01,
        label: 'Unlock',
        onTap: _start,
      );
    }
    final (title, words) = _words;
    final caps = _caps;
    final forgot = _step == _Step.pin && caps?.forgotPin != null;
    final code = _step == _Step.pin && (caps?.authenticatorConfigured ?? false);
    final back = _back;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: _step == _Step.pin ? 15.5 : 20,
              fontWeight: _step == _Step.pin
                  ? FontWeight.w600
                  : FontWeight.w700,
            ),
          ),
        ),
        if (words != null) ...[
          const SizedBox(height: 4),
          Text(
            words,
            textAlign: TextAlign.center,
            style: TextStyle(color: look.groundInk, fontSize: 14, height: 1.4),
          ),
        ],
        const SizedBox(height: 10),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const ValueKey('unlock-error'),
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
        if (_step == _Step.finger) ...[
          const SizedBox(height: 6),
          SettingsButton(
            key: const ValueKey('unlock-finger-yes'),
            look: look,
            solid: true,
            icon: _phoneIcon,
            label: 'Yes, this is my phone',
            busy: _checking,
            onTap: () => unawaited(_letFinger(true)),
          ),
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('unlock-finger-no'),
            look: look,
            label: 'No, keep asking for my PIN',
            onTap: _checking ? null : () => unawaited(_letFinger(false)),
          ),
        ] else if (_step == _Step.authenticator) ...[
          CodeBoxTones(
            ink: look.ink,
            fill: tone.lowerCard,
            child: AzCodeBoxes(
              controller: _input,
              focusNode: _focus,
              fieldKey: const ValueKey('unlock-code'),
              length: 6,
              label: 'authenticator code',
              autofocus: true,
              oneTimeCode: true,
              obscure: false,
              enabled: !_checking,
              hasError: _error != null,
              onCompleted: _useCode,
            ),
          ),
          if (_finger) ...[
            const SizedBox(height: 16),
            SettingsButton(
              key: const ValueKey('unlock-phone'),
              look: look,
              icon: _phoneIcon,
              label: _phoneWords,
              onTap: _askPhone,
            ),
          ],
        ] else
          PinPad(
            // A new pad for each entry, so it is announced again.
            key: ValueKey(_step),
            controller: _input,
            focusNode: _focus,
            fieldKey: const ValueKey('unlock-pin'),
            label: switch (_step) {
              _Step.create => 'new PIN',
              _Step.again => 'new PIN, again to confirm',
              _ => 'Azaman PIN',
            },
            ink: look.ink,
            keyFill: tone.lowerCard,
            enabled: !_checking,
            hasError: _error != null,
            onCompleted: switch (_step) {
              _Step.create => _choose,
              _Step.again => _again,
              _ => _usePin,
            },
            phoneLockKey: const ValueKey('unlock-phone'),
            phoneLockIcon: _phoneIcon,
            phoneLockLabel: _phoneWords,
            onPhoneLock: _finger ? _askPhone : null,
          ),
        if (_checking)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Center(
              child: AzTurning(
                size: 22,
                color: look.groundInk,
                label: 'Checking',
              ),
            ),
          ),
        if (_step != _Step.finger && (forgot || code || back != null)) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: forgot && code
                ? WrapAlignment.spaceBetween
                : WrapAlignment.center,
            children: [
              if (forgot)
                _quiet(look, 'unlock-forgot-pin', 'Forgot PIN?', () {
                  _go(_Step.forgot);
                }),
              if (code)
                _quiet(look, 'unlock-use-code', 'Use authenticator', () {
                  _go(_Step.authenticator);
                }),
              if (back != null) _quiet(look, 'unlock-back', 'Back', back),
            ],
          ),
        ],
      ],
    );
  }

  Widget _quiet(
    SettingsLook look,
    String key,
    String label,
    VoidCallback onTap,
  ) => SettingsButton(
    key: ValueKey(key),
    look: look,
    label: label,
    fill: Colors.transparent,
    ink: look.groundInk,
    onTap: _checking ? null : onTap,
  );
}

bool get _isApple =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

IconData get _phoneIcon =>
    _isApple ? HugeIconsStroke.faceId : HugeIconsStroke.fingerPrint;

String get _phoneWords =>
    _isApple ? 'Use Face ID or Touch ID' : 'Use fingerprint or face';

/// Why the server did not take a PIN or a code, in words the person can act on.
String unlockRefusalWords(AppUnlockRefusal refusal) {
  final left = refusal.attemptsLeft;
  final tail = left == null
      ? ''
      : ' $left ${left == 1 ? 'try' : 'tries'} left.';
  return switch (refusal.code) {
    'PIN_INVALID' => 'That PIN is not right.$tail',
    'PIN_LOCKED' =>
      'Too many wrong PINs. The PIN is locked for now. Wait a while.',
    'PIN_NOT_CONFIGURED' => 'No Azaman PIN is set for this account yet.',
    'PIN_REQUIRED' || 'PIN_FORMAT_INVALID' => 'Your PIN is four digits.',
    'TOTP_INVALID' => 'That code is not right.$tail',
    'TOTP_REPLAYED' => 'That code was already used. Wait for the next one.',
    'TOTP_LOCKED' =>
      'Too many wrong codes. The authenticator is locked for now.',
    'TOTP_REQUIRED' => 'Enter the six digits.',
    'TOTP_NOT_CONFIGURED' =>
      'Two-step sign-in is not on, so there is no code to enter.',
    // Nothing was wrong with what was typed, so it must not be blamed.
    'APP_UNLOCK_STATE_UNAVAILABLE' =>
      'We could not check that just now. What you typed may be right: try '
          'again in a minute.',
    _ => 'We could not check that just now. Try again.',
  };
}
