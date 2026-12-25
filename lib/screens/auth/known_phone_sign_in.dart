// =============================================================================
// AZAMAN — WELCOME BACK
//
// Signed out, on a phone the account knows: the picture, the name and the PIN.
// A step of the sign-in page, on the same printed card. "Forgot PIN?" slides in
// where the keys were. Never a text.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/auth/connect_account_sheet.dart';
import 'package:azaman/screens/auth/welcome_look.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/pin_sign_in.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/security/pin_pad.dart';
import 'package:azaman/widgets/security/pin_reset_steps.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class KnownPhoneSignIn extends ConsumerStatefulWidget {
  const KnownPhoneSignIn({
    super.key,
    required this.phone,
    required this.tone,
    required this.print,
    required this.onSignedIn,
    required this.onLeave,
  });

  final KnownPhone phone;
  final AzTwoTone tone;

  /// The printed ground of the person's card.
  final Widget print;

  /// The session is open.
  final Future<void> Function([SsoResult? result]) onSignedIn;

  /// To the other ways of signing in, and why when it was not their choice.
  final void Function([String? why]) onLeave;

  @override
  ConsumerState<KnownPhoneSignIn> createState() => _KnownPhoneSignInState();
}

class _KnownPhoneSignInState extends ConsumerState<KnownPhoneSignIn> {
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  bool _busy = false;
  bool _resetting = false;

  /// Google or Apple opened the session on the way to a new PIN.
  bool _signedIn = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _enter(String pin) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(pinSignInProvider).onKnownPhone(widget.phone, pin);
      if (!mounted) return;
      AzamanHaptics.confirm();
      await widget.onSignedIn();
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      final words = pinSignInWords(e);
      if (pinNoLongerOpens(e) ||
          e is ApiException && e.code == 'PIN_NOT_CONFIGURED') {
        widget.onLeave(words);
        return;
      }
      _pin.clear();
      setState(() => _error = words);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_error != null) _pinFocus.requestFocus();
      }
    }
  }

  Future<void> _another() async {
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Use another account?',
      message:
          'This phone forgets ${_name.isEmpty ? 'this account' : _name}. To '
          'come back to it here you sign in with Google, Apple or your email.',
      confirmLabel: 'Use another account',
      icon: HugeIconsStroke.userSwitch,
    );
    if (sure != true || !mounted) return;
    unawaited(ref.read(pinSignInProvider).forget(widget.phone));
    widget.onLeave();
  }

  /// Signed out, Google or Apple has to sign the person in before the server
  /// takes a new PIN from them. Only for this account: another address would
  /// open, or even make, another one.
  Future<PinResetProof?> _confirmWith(SsoProvider provider) async {
    final sso = ref.read(ssoServiceProvider);
    final idToken = await sso.idTokenFrom(provider);
    final theirs = emailInIdToken(idToken)?.toLowerCase();
    if (theirs == null || theirs != widget.phone.email?.toLowerCase()) {
      throw SsoException(
        'That is not the '
        '${provider == SsoProvider.google ? 'Google' : 'Apple'} account of '
        '@${widget.phone.username}. Go back and choose “Use another account” '
        'to sign in with it.',
      );
    }
    if (!mounted) return null;
    SsoResult? result;
    try {
      result = await sso.signInWithToken(ref, provider, idToken);
    } on SsoProofRequired catch (challenge) {
      if (!mounted) return null;
      switch (await showConnectAccountSheet(context, challenge)) {
        case ConnectedAnswer(result: final connected):
          result = connected;
        case ForgotPasswordAnswer():
          if (mounted) unawaited(context.push(AzRoutes.resetPassword));
        case null:
          break;
      }
    }
    if (result == null || !mounted) return null;
    if (result.user.id != widget.phone.userId) {
      await widget.onSignedIn(result);
      return null;
    }
    _signedIn = true;
    return PinResetProof.provider(provider, idToken);
  }

  String get _name => widget.phone.name.trim();

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(widget.tone);
    final small = welcomeIsSmall(context);
    final first = _name.split(RegExp(r'\s+')).first;
    return Column(
      key: const ValueKey('known-phone'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WelcomePanel(
          print: widget.print,
          child: AzAvatar(
            imageUrl: widget.phone.picture,
            name: _name.isEmpty ? widget.phone.username : _name,
            size: small ? 64 : 88,
          ),
        ),
        SizedBox(height: small ? 12 : 18),
        WelcomeHeading(
          first.isEmpty ? 'Welcome back.' : 'Welcome back, $first.',
          size: small ? 28 : 34,
          ink: look.ink,
        ),
        if (widget.phone.username.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '@${widget.phone.username}',
            textAlign: TextAlign.center,
            style: TextStyle(color: look.groundInk, fontSize: 14),
          ),
        ],
        const SizedBox(height: 14),
        StepSlider(
          step: _resetting ? 1 : 0,
          child: _resetting
              ? PinResetSteps(
                  tone: widget.tone,
                  email: widget.phone.email,
                  confirmWith: _confirmWith,
                  onDone: (_) => widget.onSignedIn(),
                  onBack: () => _signedIn
                      ? widget.onSignedIn()
                      : setState(() {
                          _resetting = false;
                          _error = null;
                        }),
                )
              : _pad(look),
        ),
      ],
    );
  }

  Widget _pad(SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          _error ?? 'Enter your PIN',
          key: const ValueKey('known-phone-says'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _error == null
                ? look.groundInk
                : readableInk(look.danger, widget.tone.lowerFill),
            fontSize: 14,
            height: 1.35,
            fontWeight: _error == null ? FontWeight.w500 : FontWeight.w600,
          ),
        ),
      ),
      const SizedBox(height: 12),
      PinPad(
        controller: _pin,
        focusNode: _pinFocus,
        fieldKey: const ValueKey('known-phone-pin'),
        ink: look.ink,
        keyFill: widget.tone.lowerCard,
        enabled: !_busy,
        hasError: _error != null,
        onCompleted: _enter,
      ),
      SizedBox(
        height: 28,
        child: _busy
            ? Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: look.groundInk,
                    semanticsLabel: 'Signing you in',
                  ),
                ),
              )
            : null,
      ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          _link(
            look,
            key: 'known-phone-forgot',
            label: 'Forgot PIN?',
            onTap: () => setState(() {
              _resetting = true;
              _pin.clear();
              _error = null;
            }),
          ),
          _link(
            look,
            key: 'known-phone-another',
            label: 'Use another account',
            onTap: _another,
          ),
        ],
      ),
    ],
  );

  Widget _link(
    SettingsLook look, {
    required String key,
    required String label,
    required VoidCallback onTap,
  }) => TextButton(
    key: ValueKey(key),
    onPressed: _busy ? null : onTap,
    style: TextButton.styleFrom(
      visualDensity: VisualDensity.standard,
      foregroundColor: look.ink,
      minimumSize: const Size(48, 48),
      shape: const StadiumBorder(),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    ),
  );
}
