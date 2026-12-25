// =============================================================================
// AZAMAN — CHANGE THE PIN, ONE STEP AT A TIME
//
//   current        the PIN of today, and nothing else. The server checks it
//   right          it says so, then goes on by itself
//   choose, again  the new PIN, twice
//   done           said only once the server has stored it
//
// An account with no PIN starts at choose. Never three rows of boxes at once
// (owner, 25 Dec 2026).
//
// The check at the first step is for the person, so they learn at once that a
// digit was wrong. What guards the PIN is still the write: it carries the
// current PIN, and the server proves it again before it replaces anything.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/pin_strength.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart'
    show unlockRefusalWords;
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/security/step_words.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { current, right, choose, again, done }

class PinChangeSteps extends ConsumerStatefulWidget {
  const PinChangeSteps({
    super.key,
    required this.tone,
    required this.hasPin,
    required this.onStale,
    required this.onSaved,
    required this.onLeave,
    this.onForgot,
    this.under,
  });

  /// How long "PIN is correct" stays before the next step.
  static const Duration sayRight = Duration(milliseconds: 900);

  final AzTwoTone tone;

  /// The server's word on whether this account has a PIN.
  final bool hasPin;

  /// The server said something that does not fit [hasPin]: ask it again.
  final VoidCallback onStale;

  /// The server stored the new PIN.
  final VoidCallback onSaved;
  final VoidCallback onLeave;

  /// Null when the server cannot help with a forgotten PIN.
  final VoidCallback? onForgot;

  /// What the page has to say besides. Only the first step has it: after that
  /// there is one question on the page and nothing else.
  final Widget? under;

  @override
  ConsumerState<PinChangeSteps> createState() => _PinChangeStepsState();
}

class _PinChangeStepsState extends ConsumerState<PinChangeSteps> {
  final _pin = TextEditingController();

  late bool _changing = widget.hasPin;
  late _Step _step = _changing ? _Step.current : _Step.choose;

  /// Kept only while this page is open. Never shown or logged.
  String _current = '';
  String _first = '';
  bool _busy = false;
  String? _error;
  Timer? _onward;

  @override
  void didUpdateWidget(PinChangeSteps old) {
    super.didUpdateWidget(old);
    if (widget.hasPin == old.hasPin || _step == _Step.done) return;
    // A first PIN cannot be made over one that exists, and the PIN of an
    // account that has none is not asked for.
    _changing = widget.hasPin;
    _current = _first = '';
    _pin.clear();
    _step = _changing ? _Step.current : _Step.choose;
  }

  @override
  void dispose() {
    _onward?.cancel();
    _current = _first = '';
    _pin.dispose();
    super.dispose();
  }

  void _go(_Step step, {String? error}) {
    if (error != null) AzamanHaptics.warn();
    setState(() {
      _busy = false;
      _step = step;
      _error = error;
      _pin.clear();
    });
  }

  void _wait() => setState(() {
    _busy = true;
    _error = null;
  });

  Future<void> _checkCurrent(String pin) async {
    if (_busy) return;
    _wait();
    String? error;
    try {
      await ref.read(appUnlockGatewayProvider).verifyPin(pin);
    } on AppUnlockRefusal catch (refusal) {
      if (!mounted) return;
      if (refusal.code == 'PIN_NOT_CONFIGURED') return _noPinAfterAll();
      error = unlockRefusalWords(refusal);
    } catch (e) {
      error = plainError(e);
    }
    if (!mounted) return;
    if (error != null) return _go(_Step.current, error: error);
    AzamanHaptics.confirm();
    _current = pin;
    setState(() {
      _busy = false;
      _step = _Step.right;
    });
    _onward = Timer(PinChangeSteps.sayRight, () {
      if (mounted) _go(_Step.choose);
    });
  }

  void _choose(String pin) {
    final weak = pin == _current
        ? 'That is the PIN you have now. Choose another one.'
        : weakPinReason(pin);
    if (weak != null) return _go(_Step.choose, error: weak);
    _first = pin;
    _go(_Step.again);
  }

  void _again(String pin) {
    if (pin != _first) {
      _first = '';
      return _go(
        _Step.choose,
        error: 'Those two were not the same. Choose your new PIN again.',
      );
    }
    unawaited(_save(pin));
  }

  Future<bool> _phoneAgrees() async {
    final phone = ref.read(phoneLockProvider);
    try {
      if (!await phone.ready) return true;
    } catch (_) {
      return true; // no answer is no lock
    }
    return phone.ask('Create your Azaman PIN', passcode: true);
  }

  Future<void> _save(String pin) async {
    if (_busy) return;
    _wait();
    // The server asks nothing for a first PIN, and a PIN opens money. On a
    // phone with a lock of its own the person answers that first.
    if (!_changing && !await _phoneAgrees()) {
      if (!mounted) return;
      return _go(
        _Step.again,
        error:
            'Your phone did not confirm it was you, so your PIN was not saved.',
      );
    }
    if (!mounted) return;
    try {
      // One request proves the current PIN and replaces it.
      await ref.read(securityApiClientProvider).post('/security/pin/set', {
        'pin': pin,
        if (_changing) 'currentPin': _current,
      });
    } on ApiException catch (e) {
      if (mounted) _refused(e);
      return;
    } catch (e) {
      // Not known to have failed or worked: the PIN is typed again.
      if (mounted) _go(_Step.again, error: plainError(e));
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    _current = _first = '';
    _go(_Step.done);
    widget.onSaved();
  }

  /// A refusal is said as a refusal, and leads to the step that can put it
  /// right. Nothing here claims what the PIN is now: after a conflict only the
  /// server knows.
  void _refused(ApiException e) {
    void startAgain(String why) {
      _current = _first = '';
      _changing = true;
      _go(_Step.current, error: why);
    }

    switch (e.code) {
      case 'PIN_CURRENT_REQUIRED':
        startAgain('This account has a PIN. Enter it to change it.');
        widget.onStale();
      case 'PIN_REQUIRED':
        startAgain(
          'Your current PIN was missing from that request, so nothing was '
          'changed. Enter it and try again.',
        );
      case 'PIN_INVALID':
        startAgain('That is not the current PIN. Nothing was changed.');
      case 'PIN_LOCKED':
        startAgain(
          'Too many wrong attempts. Try again later. Nothing was changed.',
        );
      case 'PIN_ROTATION_CONFLICT':
        startAgain(
          'Your PIN details changed while this screen was open. This change '
          "wasn't applied. Enter the current PIN to continue.",
        );
        widget.onStale();
      case 'PIN_NOT_CONFIGURED':
        _noPinAfterAll();
      case 'PIN_FORMAT_INVALID' || 'PIN_TOO_EASY':
        _first = '';
        _go(_Step.choose, error: e.message);
      default:
        _go(_Step.again, error: e.message);
    }
  }

  void _noPinAfterAll() {
    _current = _first = '';
    _changing = false;
    _go(
      _Step.choose,
      error:
          'No Azaman PIN is set on this account yet. Nothing was changed. '
          'Choose one now.',
    );
    widget.onStale();
  }

  (String, String) get _words => switch (_step) {
    _Step.current => (
      'Enter your current PIN',
      'We check it first. Then you choose a new one.',
    ),
    _Step.right => ('PIN is correct', ''),
    _Step.choose => (
      _changing ? 'Choose a new PIN' : 'Create your PIN',
      'Four digits that are not easy to guess.',
    ),
    _Step.again => ('Type it again', 'The same four digits once more.'),
    _Step.done => (
      _changing ? 'Your PIN is changed' : 'Your PIN is set',
      'It opens your money when your finger or face will not do.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(widget.tone);
    final (title, words) = _words;
    return StepSlider(
      step: _step.index,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepWords(
            tone: widget.tone,
            title: title,
            words: words,
            error: _error,
            errorKey: const ValueKey('pin-change-error'),
          ),
          ...switch (_step) {
            _Step.right => [_tick(look)],
            _Step.done => [
              _tick(look),
              const SizedBox(height: 20),
              SettingsButton(
                key: const ValueKey('pin-change-leave'),
                look: look,
                solid: true,
                label: 'Done',
                onTap: widget.onLeave,
              ),
            ],
            _ => [_pad(look), ..._under(look)],
          },
          if (_step == (widget.hasPin ? _Step.current : _Step.choose) &&
              _first.isEmpty)
            ?widget.under,
        ],
      ),
    );
  }

  Widget _tick(SettingsLook look) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: ExcludeSemantics(
      child: Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: ShapeDecoration(
            color: widget.tone.lowerCard,
            shape: settingsShape(40),
          ),
          child: Icon(HugeIconsStroke.tick02, size: 42, color: look.good),
        ),
      ),
    ),
  );

  Widget _pad(SettingsLook look) => PinPad(
    controller: _pin,
    fieldKey: ValueKey('pin-change-${_step.name}'),
    label: switch (_step) {
      _Step.current => 'current PIN',
      _Step.again => 'new PIN, again to confirm',
      _ => 'new PIN',
    },
    ink: look.ink,
    keyFill: widget.tone.lowerCard,
    enabled: !_busy,
    hasError: _error != null,
    onCompleted: switch (_step) {
      _Step.current => _checkCurrent,
      _Step.again => _again,
      _ => _choose,
    },
  );

  List<Widget> _under(SettingsLook look) => [
    if (_busy)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: AzTurning(
            size: 24,
            color: look.groundInk,
            label: _step == _Step.current
                ? 'Checking your PIN'
                : 'Saving your new PIN',
          ),
        ),
      )
    else if (_step == _Step.again ||
        (_step == _Step.current && widget.onForgot != null)) ...[
      const SizedBox(height: 10),
      SettingsButton(
        key: ValueKey(_step == _Step.again ? 'pin-change-back' : 'pin-forgot'),
        look: look,
        label: _step == _Step.again ? 'Back' : 'Forgot PIN?',
        fill: Colors.transparent,
        ink: look.groundInk,
        onTap: _step == _Step.again ? () => _go(_Step.choose) : widget.onForgot,
      ),
    ],
  ];
}
