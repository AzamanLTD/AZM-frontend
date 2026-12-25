// =============================================================================
// AZAMAN — A NEW PIN, STEP BY STEP
//
//   ways           Google, Apple or a link by email: only what the server says
//                  this account can use
//   email          the address, when the app does not know it
//   sent           what the server said about the email
//   choose, again  the new PIN, twice
//   authenticator  only when the server asks for it
//
// One place on the page that slides between them. Used by the unlock page and
// by the page a PIN link opens. Never a text.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/pin_strength.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { ways, email, sent, choose, again, authenticator }

class PinResetSteps extends ConsumerStatefulWidget {
  const PinResetSteps({
    super.key,
    required this.tone,
    required this.onDone,
    this.onBack,
    this.ways,
    this.email,
    this.linkSecret,
    this.emailOnly = false,
    this.confirmWith,
  });

  final AzTwoTone tone;

  /// The server stored the new PIN.
  final ValueChanged<String> onDone;

  /// Leaves for the place the person came from. Null where there is none.
  final VoidCallback? onBack;

  /// What this account can use. Null asks the server what it can do at all.
  final PinResetWays? ways;

  /// The address of the account, when the app knows it.
  final String? email;

  /// A PIN link opened the app: straight to choosing the PIN.
  final String? linkSecret;

  /// Nobody has to be signed in here, so only the email way is offered.
  final bool emailOnly;

  /// Proves the person with Google or Apple. Null uses the provider alone,
  /// which needs somebody to be signed in.
  final Future<PinResetProof?> Function(SsoProvider provider)? confirmWith;

  @override
  ConsumerState<PinResetSteps> createState() => _PinResetStepsState();
}

class _PinResetStepsState extends ConsumerState<PinResetSteps> {
  final _pin = TextEditingController();
  final _address = TextEditingController();
  final _code = TextEditingController();

  late PinResetWays? _ways = widget.ways;
  bool _waysFailed = false;
  _Step _step = _Step.ways;
  PinResetProof? _proof;
  String _first = '';
  String _said = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _takeLink();
    if (_proof == null && _ways == null) unawaited(_askWays());
  }

  @override
  void didUpdateWidget(PinResetSteps old) {
    super.didUpdateWidget(old);
    // Another link opened while this page was up.
    if (widget.linkSecret != old.linkSecret) _takeLink();
  }

  void _takeLink() {
    final secret = widget.linkSecret;
    if (secret == null) return;
    _proof = PinResetProof.link(secret);
    _first = '';
    _pin.clear();
    _code.clear();
    _error = null;
    _step = _Step.choose;
  }

  @override
  void dispose() {
    _first = '';
    _pin.dispose();
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _askWays() async {
    setState(() => _waysFailed = false);
    try {
      final ways = await ref.read(pinResetProvider).ways();
      if (!mounted) return;
      setState(
        () => _ways = widget.emailOnly
            ? PinResetWays(email: ways.email, google: false, apple: false)
            : ways,
      );
    } catch (_) {
      if (mounted) setState(() => _waysFailed = true);
    }
  }

  void _go(_Step step, {String? error}) => setState(() {
    _step = step;
    _error = error;
    _pin.clear();
  });

  /// One thing at a time, and why it did not work.
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await work();
    } on SsoCancelledException {
      // They closed the sheet. That needs no words.
    } on SsoNotConfiguredException catch (e) {
      error = e.reason;
    } on SsoException catch (e) {
      error = e.message;
    } catch (e) {
      error = pinResetWords(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) _error = error;
    });
    if (error != null) AzamanHaptics.warn();
  }

  Future<void> _byProvider(SsoProvider provider) => _run(() async {
    final PinResetProof? proof;
    if (widget.confirmWith != null) {
      proof = await widget.confirmWith!(provider);
    } else {
      final gateway = ref.read(ssoGatewayProvider);
      proof = PinResetProof.provider(
        provider,
        provider == SsoProvider.google
            ? await gateway.acquireGoogleIdToken()
            : await gateway.acquireAppleIdToken(),
      );
    }
    if (!mounted || proof == null) return;
    _proof = proof;
    _go(_Step.choose);
  });

  Future<void> _byEmail(String email) {
    if (!email.contains('@')) {
      setState(() => _error = 'Enter the email address of your account.');
      return Future.value();
    }
    return _run(() async {
      final said = await ref.read(pinResetProvider).askByEmail(email);
      if (!mounted) return;
      _said = said;
      _go(_Step.sent);
    });
  }

  void _emailWay() {
    final known = widget.email ?? '';
    if (known.contains('@')) {
      unawaited(_byEmail(known));
    } else {
      _go(_Step.email);
    }
  }

  void _choose(String pin) {
    final weak = weakPinReason(pin);
    if (weak != null) {
      AzamanHaptics.warn();
      _go(_Step.choose, error: weak);
      return;
    }
    _first = pin;
    _go(_Step.again);
  }

  void _again(String pin) {
    if (pin != _first) {
      _first = '';
      AzamanHaptics.warn();
      _go(
        _Step.choose,
        error: 'Those two were not the same. Choose your new PIN again.',
      );
      return;
    }
    unawaited(_save());
  }

  Future<void> _save() async {
    final proof = _proof;
    final pin = _first;
    if (proof == null || pin.isEmpty) return;
    var saved = false;
    await _run(() async {
      try {
        await ref
            .read(pinResetProvider)
            .confirm(proof, newPin: pin, authenticatorCode: _code.text.trim());
        saved = true;
      } on ApiException catch (e) {
        if (!mounted) rethrow;
        switch (e.code) {
          case 'RESET_TOTP_REQUIRED':
            // Being asked is not an error.
            _go(_Step.authenticator);
          case 'RESET_TOTP_DENIED' || 'TOTP_LOCKED':
            _code.clear();
            rethrow;
          case 'PIN_TOO_EASY' || 'PIN_FORMAT_INVALID':
            _first = '';
            _go(_Step.choose);
            rethrow;
          case 'RESET_INVALID' ||
              'REAUTH_FAILED' ||
              'REAUTH_STALE' ||
              'REAUTH_REQUIRED':
            // The proof is spent: only a new one will do.
            _first = '';
            _proof = null;
            _code.clear();
            _go(_Step.ways);
            if (_ways == null) unawaited(_askWays());
            rethrow;
          default:
            // Not known to have failed or worked: the PIN is typed again.
            _pin.clear();
            rethrow;
        }
      }
    });
    if (saved && mounted) {
      AzamanHaptics.confirm();
      widget.onDone(pin);
    }
  }

  /// One step back, or out.
  VoidCallback? get _back => switch (_step) {
    _Step.ways => widget.onBack,
    _Step.email || _Step.sent => () => _go(_Step.ways),
    _Step.choose =>
      widget.linkSecret != null && widget.onBack == null
          ? null
          : () => _go(_Step.ways),
    _Step.again || _Step.authenticator => () {
      _first = '';
      _go(_Step.choose);
    },
  };

  (String, String) get _words => switch (_step) {
    _Step.ways => (
      'Forgot your PIN?',
      _ways?.any == false
          ? 'Azaman cannot send emails yet. '
                '${widget.emailOnly ? 'Sign in with Google or Apple, then use '
                          '“Forgot PIN?” where your money unlocks. Or write' : 'Write'} to '
                '$kSupportEmail and we will help you.'
          : 'Show it is you, then choose a new one.',
    ),
    _Step.email => (
      'Your email',
      'The address of your Azaman account. We send a link to it.',
    ),
    _Step.sent => ('Look in your email', _said),
    _Step.choose => (
      'Choose a new PIN',
      'Four digits that are not easy to guess.',
    ),
    _Step.again => ('Type it again', 'The same four digits once more.'),
    _Step.authenticator => (
      'Authenticator code',
      'Your account is guarded by an authenticator. Enter its code, or one of '
          'your backup codes.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(widget.tone);
    final (title, words) = _words;
    final back = _back;
    return StepSlider(
      step: _step.index,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: look.ink,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (words.isNotEmpty) ...[
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              child: Text(
                words,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: look.groundInk,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (_error != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const ValueKey('pin-reset-error'),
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
          if (back != null) ...[
            const SizedBox(height: 10),
            SettingsButton(
              key: const ValueKey('pin-reset-back'),
              look: look,
              label: _step == _Step.sent ? 'Nothing came? Try again' : 'Back',
              fill: Colors.transparent,
              ink: look.groundInk,
              onTap: _busy ? null : back,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _body(SettingsLook look) => switch (_step) {
    _Step.ways => _wayRows(look),
    _Step.email => [
      _field(
        look,
        key: const ValueKey('pin-reset-email'),
        controller: _address,
        label: 'Email address',
        keyboard: TextInputType.emailAddress,
        autofill: AutofillHints.email,
        onDone: (value) => _byEmail(value.trim()),
      ),
      const SizedBox(height: 12),
      SettingsButton(
        look: look,
        solid: true,
        label: 'Email me a link',
        busy: _busy,
        onTap: () => _byEmail(_address.text.trim()),
      ),
    ],
    _Step.sent => [
      Icon(HugeIconsStroke.mail01, size: 44, color: look.groundInk),
      const SizedBox(height: 6),
    ],
    _Step.choose => [
      PinPad(
        controller: _pin,
        fieldKey: const ValueKey('pin-reset-new'),
        label: 'new PIN',
        ink: look.ink,
        keyFill: widget.tone.lowerCard,
        enabled: !_busy,
        hasError: _error != null,
        onCompleted: _choose,
      ),
    ],
    _Step.again => [
      PinPad(
        controller: _pin,
        fieldKey: const ValueKey('pin-reset-again'),
        label: 'new PIN, again to confirm',
        ink: look.ink,
        keyFill: widget.tone.lowerCard,
        enabled: !_busy,
        hasError: _error != null,
        onCompleted: _again,
      ),
      if (_busy) _spinner(look, 'Saving your new PIN'),
    ],
    _Step.authenticator => [
      _field(
        look,
        key: const ValueKey('pin-reset-authenticator'),
        controller: _code,
        label: 'Code',
        autofill: AutofillHints.oneTimeCode,
        onDone: (_) => _save(),
      ),
      const SizedBox(height: 12),
      SettingsButton(
        look: look,
        solid: true,
        label: 'Save my new PIN',
        busy: _busy,
        onTap: () {
          if (_code.text.trim().isEmpty) {
            setState(() => _error = 'Enter your authenticator code.');
          } else {
            unawaited(_save());
          }
        },
      ),
    ],
  };

  List<Widget> _wayRows(SettingsLook look) {
    final ways = _ways;
    if (_waysFailed) {
      return [
        SettingsButton(
          look: look,
          solid: true,
          label: 'No connection. Try again',
          onTap: _askWays,
        ),
      ];
    }
    if (ways == null) return [_spinner(look, 'Looking at how to help')];
    if (!ways.any) {
      return [
        SettingsButton(
          look: look,
          solid: true,
          label: 'Write to support',
          onTap: () => _run(() async {
            if (await writeToSupport(subject: 'I forgot my Azaman PIN') ||
                !mounted) {
              return;
            }
            setState(
              () => _error =
                  'This phone has no mail app. The address is $kSupportEmail.',
            );
          }),
        ),
      ];
    }
    return [
      if (ways.google)
        WayButton(
          key: const ValueKey('pin-reset-google'),
          tone: widget.tone,
          leading: const GoogleLogo(size: 22),
          label: 'Confirm with Google',
          onTap: _busy ? null : () => _byProvider(SsoProvider.google),
        ),
      if (ways.apple)
        WayButton(
          key: const ValueKey('pin-reset-apple'),
          tone: widget.tone,
          leading: Icon(Icons.apple, size: 26, color: look.ink),
          label: 'Confirm with Apple',
          onTap: _busy ? null : () => _byProvider(SsoProvider.apple),
        ),
      if (ways.email)
        WayButton(
          key: const ValueKey('pin-reset-by-email'),
          tone: widget.tone,
          leading: Icon(HugeIconsStroke.mail01, size: 22, color: look.ink),
          label: 'Email me a link',
          onTap: _busy ? null : _emailWay,
        )
      else
        SettingsNote('Azaman cannot send emails yet.', look: look),
      if (_busy) _spinner(look, 'One moment'),
    ];
  }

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
    required ValueChanged<String> onDone,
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
      onSubmitted: onDone,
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

/// One way to show it is you: a mark, its words, and where it goes.
class WayButton extends StatelessWidget {
  const WayButton({
    super.key,
    required this.tone,
    required this.leading,
    required this.label,
    required this.onTap,
  });

  final AzTwoTone tone;
  final Widget leading;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: Material(
          color: tone.lowerCard,
          shape: settingsShape(24),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    AzamanHaptics.nav();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    SizedBox(width: 28, child: Center(child: leading)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      HugeIconsStroke.arrowRight01,
                      size: 20,
                      color: look.quietInk,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
