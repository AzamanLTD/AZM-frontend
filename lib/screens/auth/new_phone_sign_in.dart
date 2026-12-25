// =============================================================================
// AZAMAN — EMAIL AND PIN ON A NEW PHONE
//
//   email, pin     what the person knows
//   code           what only their inbox knows: the link opens this phone by
//                  itself, or its eight digits are typed here
//   authenticator  only when the server asks for it
//
// A step of the sign-in page that slides between its own. The server never says
// whether the email and the PIN were right, so neither does this. Never a text.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/screens/auth/welcome_look.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/pin_sign_in.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { email, pin, code, authenticator }

class NewPhoneSignIn extends ConsumerStatefulWidget {
  const NewPhoneSignIn({
    super.key,
    required this.tone,
    required this.print,
    required this.markInk,
    required this.onSignedIn,
    required this.onBack,
    this.waiting,
  });

  final AzTwoTone tone;

  /// The printed ground of the chosen card, and the mark's colour on it.
  final Widget print;
  final Color markInk;

  /// This phone has asked already: straight to the code.
  final NewPhoneRequest? waiting;
  final Future<void> Function() onSignedIn;
  final VoidCallback onBack;

  @override
  ConsumerState<NewPhoneSignIn> createState() => _NewPhoneSignInState();
}

class _NewPhoneSignInState extends ConsumerState<NewPhoneSignIn> {
  final _email = TextEditingController();
  final _pin = TextEditingController();
  final _code = TextEditingController();
  final _second = TextEditingController();

  late NewPhoneRequest? _request = widget.waiting;
  late _Step _step = _request == null ? _Step.email : _Step.code;

  /// The server said that it cannot send an email.
  bool _noEmail = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    newPhoneCode.addListener(_takeLink);
    if (_request == null) {
      unawaited(_canEmail());
    } else {
      _takeLink();
    }
  }

  @override
  void dispose() {
    newPhoneCode.removeListener(_takeLink);
    _email.dispose();
    _pin.dispose();
    _code.dispose();
    _second.dispose();
    super.dispose();
  }

  /// Said before anybody types an address for nothing.
  Future<void> _canEmail() async {
    try {
      final ways = await ref.read(pinResetProvider).ways();
      if (mounted) setState(() => _noEmail = !ways.email);
    } catch (_) {
      // Not known: the server says it when it is asked for the email.
    }
  }

  /// The link in the email opened the app on the phone that asked.
  void _takeLink() {
    final code = newPhoneCode.value;
    if (code == null || _request == null || _busy) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || newPhoneCode.value != code) return;
      newPhoneCode.value = null;
      _code.text = code;
      unawaited(_confirm(code));
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _go(_Step step, {String? error}) => setState(() {
    _step = step;
    _error = error;
    _pin.clear();
    _code.clear();
  });

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await work();
    } catch (e) {
      error = pinSignInWords(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) _error = error;
    });
    if (error != null) AzamanHaptics.warn();
  }

  void _withEmail() {
    if (_email.text.trim().contains('@')) {
      _go(_Step.pin);
    } else {
      setState(() => _error = 'Enter the email address of your account.');
    }
  }

  Future<void> _ask(String pin) => _run(() async {
    try {
      _request = await ref
          .read(pinSignInProvider)
          .askForNewPhone(_email.text.trim(), pin);
      if (mounted) _go(_Step.code);
    } on ApiException catch (e) {
      _pin.clear();
      if (mounted && e.code == 'EMAIL_REQUIRED') _go(_Step.email);
      rethrow;
    }
  });

  /// The code the authenticator step goes on with.
  String _given = '';

  Future<void> _confirm(String code) async {
    final request = _request;
    if (request == null || _busy) return;
    if (DateTime.now().isAfter(request.until)) {
      _startAgain(error: 'That took too long. Start again.');
      return;
    }
    _given = code;
    await _run(() async {
      try {
        await ref
            .read(pinSignInProvider)
            .confirmNewPhone(
              request,
              code,
              authenticatorCode: _second.text.trim(),
            );
      } on ApiException catch (e) {
        if (!mounted) rethrow;
        switch (e.code) {
          case 'SSO_TOTP_REQUIRED':
            // Being asked is not an error.
            _go(_Step.authenticator);
            return;
          case 'SSO_TOTP_DENIED':
            _second.clear();
          case 'APPROVAL_INVALID':
            _second.clear();
            _go(_Step.code);
        }
        rethrow;
      }
      if (!mounted) return;
      AzamanHaptics.confirm();
      await widget.onSignedIn();
    });
  }

  void _withSecond() {
    if (_second.text.trim().isEmpty) {
      setState(() => _error = 'Enter your authenticator code.');
    } else {
      unawaited(_confirm(_given));
    }
  }

  void _startAgain({String? error}) {
    _request = null;
    _given = '';
    _second.clear();
    unawaited(ref.read(pinSignInProvider).stopWaiting());
    unawaited(_canEmail());
    _go(_Step.email, error: error);
  }

  (String, String) get _words => switch (_step) {
    _Step.email => (
      'Your email',
      _noEmail
          ? 'Azaman cannot send emails yet, and on a new phone your PIN needs '
                'one. Go back and sign in with Google or Apple.'
          : 'The address of your Azaman account. It has not been used on this '
                'phone, so we send a link there.',
    ),
    _Step.pin => ('Your PIN', _email.text.trim()),
    _Step.code => (
      'Look in your email',
      '${_request?.said ?? ''} Or type its code here.'.trim(),
    ),
    _Step.authenticator => (
      'Authenticator code',
      'Your account is guarded by an authenticator. Enter its code, or one of '
          'your backup codes.',
    ),
  };

  (String, VoidCallback) get _back => switch (_step) {
    _Step.email => ('Back', widget.onBack),
    _Step.pin => ('Back', () => _go(_Step.email)),
    _Step.code ||
    _Step.authenticator => ('Nothing came? Start again', _startAgain),
  };

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(widget.tone);
    final (title, words) = _words;
    final (backLabel, back) = _back;
    final steps = StepSlider(
      step: _step.index,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WelcomeHeading(title, size: 34, ink: look.ink),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              words,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: look.groundInk,
                fontSize: 14.5,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (_error != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const ValueKey('new-phone-error'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: readableInk(look.danger, widget.tone.lowerFill),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          ..._body(look),
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('new-phone-back'),
            look: look,
            label: backLabel,
            fill: Colors.transparent,
            ink: look.groundInk,
            onTap: _busy ? null : back,
          ),
        ],
      ),
    );
    return Column(
      key: const ValueKey('new-phone'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The keyboard needs the room.
        if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
          WelcomePanel(
            print: widget.print,
            child: StaticAzamanMark(size: 52, color: widget.markInk),
          ),
          const SizedBox(height: 18),
        ],
        steps,
      ],
    );
  }

  List<Widget> _body(SettingsLook look) => switch (_step) {
    _Step.email when _noEmail => [
      Icon(HugeIconsStroke.mail01, size: 44, color: look.groundInk),
    ],
    _Step.email => [
      _field(
        look,
        key: const ValueKey('new-phone-email'),
        controller: _email,
        label: 'Email address',
        keyboard: TextInputType.emailAddress,
        autofill: AutofillHints.email,
        onDone: _withEmail,
      ),
      const SizedBox(height: 12),
      SettingsButton(
        key: const ValueKey('new-phone-next'),
        look: look,
        solid: true,
        label: 'Continue',
        onTap: _withEmail,
      ),
    ],
    _Step.pin => [
      PinPad(
        controller: _pin,
        fieldKey: const ValueKey('new-phone-pin'),
        ink: look.ink,
        keyFill: widget.tone.lowerCard,
        enabled: !_busy,
        hasError: _error != null,
        onCompleted: _ask,
      ),
      if (_busy) _spinner(look, 'Asking for the email'),
    ],
    _Step.code => [
      AzCodeBoxes(
        controller: _code,
        fieldKey: const ValueKey('new-phone-code'),
        length: NewPhoneRequest.codeLength,
        label: 'code from the email',
        obscure: false,
        enabled: !_busy,
        hasError: _error != null,
        onCompleted: _confirm,
      ),
      const SizedBox(height: 12),
      Text(
        'Never give this code to anyone, not even to us.',
        textAlign: TextAlign.center,
        style: TextStyle(color: look.groundInk, fontSize: 13, height: 1.4),
      ),
      if (_busy) _spinner(look, 'Checking the code'),
    ],
    _Step.authenticator => [
      _field(
        look,
        key: const ValueKey('new-phone-authenticator'),
        controller: _second,
        label: 'Code',
        autofill: AutofillHints.oneTimeCode,
        onDone: _withSecond,
      ),
      const SizedBox(height: 12),
      SettingsButton(
        key: const ValueKey('new-phone-sign-in'),
        look: look,
        solid: true,
        label: 'Sign in',
        busy: _busy,
        onTap: _withSecond,
      ),
    ],
  };

  Widget _spinner(SettingsLook look, String says) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          color: look.groundInk,
          semanticsLabel: says,
        ),
      ),
    ),
  );

  Widget _field(
    SettingsLook look, {
    required Key key,
    required TextEditingController controller,
    required String label,
    required String autofill,
    required VoidCallback onDone,
    TextInputType? keyboard,
  }) {
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide.none,
    );
    return TextField(
      key: key,
      controller: controller,
      enabled: !_busy,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: keyboard,
      autofillHints: [autofill],
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => onDone(),
      style: TextStyle(color: look.ink, fontSize: 16),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: look.quietInk),
        filled: true,
        fillColor: widget.tone.lowerCard,
        border: shape,
        enabledBorder: shape,
        disabledBorder: shape,
        focusedBorder: shape.copyWith(
          borderSide: BorderSide(color: look.ink, width: 1.5),
        ),
      ),
    );
  }
}
