// CONNECT THIS SIGN-IN TO THE ACCOUNT THAT IS ALREADY THERE
//
// Somebody who joined with a password taps "Continue with Google" with the same
// email. The account is theirs, but Google alone does not prove it, so the
// server asks once for what they already have: the password, the authenticator
// code, or both. This sheet says that in those words. It also serves the member
// whose sign-in is connected and who only owes the authenticator code.
//
// A wrong password is answered here, with everything still in place. The sheet
// closes on success, on "Not now" and on "Forgot your password?", and on
// nothing else. "Connected" is never claimed before the server says so.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/widgets/security/backup_codes.dart'
    show looksLikeSignInCode;

/// What the person did with the sheet.
sealed class ConnectAnswer {
  const ConnectAnswer();
}

/// The server accepted the proof and the session is open.
class ConnectedAnswer extends ConnectAnswer {
  const ConnectedAnswer(this.result);
  final SsoResult result;
}

/// They do not know the password.
class ForgotPasswordAnswer extends ConnectAnswer {
  const ForgotPasswordAnswer();
}

/// Null when they left it.
Future<ConnectAnswer?> showConnectAccountSheet(
  BuildContext context,
  SsoProofRequired challenge,
) => showModalBottomSheet<ConnectAnswer>(
  context: context,
  isScrollControlled: true,
  // Dragging closes a sheet whatever it is doing; this one may be waiting for
  // the server. "Not now", the back button and a tap outside all still work.
  enableDrag: false,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _ConnectAccountSheet(challenge),
);

class _ConnectAccountSheet extends ConsumerStatefulWidget {
  const _ConnectAccountSheet(this.challenge);
  final SsoProofRequired challenge;

  @override
  ConsumerState<_ConnectAccountSheet> createState() =>
      _ConnectAccountSheetState();
}

class _ConnectAccountSheetState extends ConsumerState<_ConnectAccountSheet> {
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _hidden = true;
  bool _backupCode = false;
  bool _busy = false;
  String? _error;

  SsoProofRequired get _ask => widget.challenge;
  String get _provider =>
      _ask.provider == SsoProvider.google ? 'Google' : 'Apple';

  @override
  void dispose() {
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  String? _missing() {
    if (_ask.password && _password.text.isEmpty) {
      return 'Enter your Azaman password.';
    }
    if (_ask.authenticator && !looksLikeSignInCode(_code.text)) {
      return _backupCode
          ? 'A backup code has ten letters and digits.'
          : 'Enter the six digits from your authenticator app.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final missing = _missing();
    setState(() {
      _error = missing;
      _busy = missing == null;
    });
    if (missing != null) return;
    try {
      final result = await _ask.resume(_password.text, _code.text.trim());
      if (mounted) Navigator.of(context).pop(ConnectedAnswer(result));
    } on SsoCancelledException {
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is SsoException
            ? error.message
            : 'We could not sign you in just now. Please try again.';
        // An authenticator code works once. The password stays: retyping it
        // because of a late code would be a punishment.
        _code.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final email = _ask.email;
    final heading = _ask.password
        ? 'You already have an Azaman account'
        : 'Enter your sign-in code';
    final words = _ask.password
        ? '${email == null ? 'This $_provider email' : email} is already used '
              'in Azaman. Enter your Azaman password this one time, and from '
              'then on $_provider opens the same account.'
        : 'Your account asks for a code from your authenticator app after '
              '$_provider.';
    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          key: const ValueKey('connect-account-sheet'),
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
            child: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _marks(colors),
                  const SizedBox(height: 20),
                  Semantics(
                    header: true,
                    child: Text(
                      heading,
                      textAlign: TextAlign.center,
                      style: AzText.title.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    words,
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(
                      color: colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (_ask.password) _passwordField(colors),
                  if (_ask.authenticator) ..._codeFields(colors),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          key: const ValueKey('connect-error'),
                          textAlign: TextAlign.center,
                          style: AzText.bodyS.copyWith(color: colors.danger),
                        ),
                      ),
                    ),
                  FilledButton(
                    key: const ValueKey('connect-submit'),
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      minimumSize: const Size.fromHeight(54),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(40),
                      ),
                    ),
                    child: Text(
                      _busy
                          ? 'Checking…'
                          : _ask.password
                          ? 'Connect $_provider and sign in'
                          : 'Sign in',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      if (_ask.password)
                        _link(
                          colors,
                          'Forgot your password?',
                          () => Navigator.of(
                            context,
                          ).pop(const ForgotPasswordAnswer()),
                        ),
                      _link(
                        colors,
                        'Not now',
                        () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The provider and Azaman side by side, joined.
  Widget _marks(AzamanColors colors) {
    Widget tile(Widget mark) => Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: colors.softSurface,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
          side: BorderSide(color: colors.border),
        ),
      ),
      child: mark,
    );
    return ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          tile(
            _ask.provider == SsoProvider.google
                ? const GoogleLogo(size: 26)
                : Icon(Icons.apple, size: 30, color: colors.textPrimary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Icon(
              HugeIconsStroke.link01,
              size: 20,
              color: colors.textTertiary,
            ),
          ),
          tile(StaticAzamanMark(size: 28, color: colors.textPrimary)),
        ],
      ),
    );
  }

  Widget _passwordField(AzamanColors colors) => _field(
    colors,
    key: 'connect-password',
    label: 'Azaman password',
    controller: _password,
    autofill: AutofillHints.password,
    secret: true,
    last: !_ask.authenticator,
  );

  List<Widget> _codeFields(AzamanColors colors) => [
    if (_backupCode)
      _field(
        colors,
        key: 'connect-backup-code',
        label: 'Backup code',
        controller: _code,
        last: true,
      )
    else ...[
      if (_ask.password)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Code from your authenticator app',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
        ),
      AzCodeBoxes(
        fieldKey: const ValueKey('connect-code'),
        controller: _code,
        length: 6,
        obscure: false,
        oneTimeCode: true,
        autofocus: !_ask.password,
        enabled: !_busy,
        hasError: _error != null && _code.text.isEmpty,
        label: 'authenticator code',
        // With a password above it the person may still be typing there.
        onCompleted: _ask.password ? null : (_) => _submit(),
        onSubmitted: (_) => _submit(),
      ),
    ],
    Align(
      child: _link(
        colors,
        _backupCode
            ? 'Use the authenticator app'
            : 'Use one of your backup codes',
        () => setState(() {
          _backupCode = !_backupCode;
          _error = null;
          _code.clear();
        }),
      ),
    ),
    const SizedBox(height: 4),
  ];

  Widget _field(
    AzamanColors colors, {
    required String key,
    required String label,
    required TextEditingController controller,
    String? autofill,
    bool secret = false,
    bool last = false,
  }) {
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        key: ValueKey(key),
        controller: controller,
        enabled: !_busy,
        autofocus: true,
        obscureText: secret && _hidden,
        enableSuggestions: false,
        autocorrect: false,
        textCapitalization: secret
            ? TextCapitalization.none
            : TextCapitalization.characters,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _submit() : null,
        autofillHints: autofill == null ? null : [autofill],
        style: TextStyle(color: colors.textPrimary, fontSize: 16),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: colors.textSecondary),
          filled: true,
          fillColor: colors.softSurface,
          border: shape,
          enabledBorder: shape,
          disabledBorder: shape,
          focusedBorder: shape.copyWith(
            borderSide: BorderSide(color: colors.accent, width: 1.5),
          ),
          suffixIcon: secret
              ? TextButton(
                  onPressed: () => setState(() => _hidden = !_hidden),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: colors.textPrimary,
                  ),
                  child: Text(_hidden ? 'Show' : 'Hide'),
                )
              : null,
        ),
      ),
    );
  }

  Widget _link(AzamanColors colors, String label, VoidCallback onTap) =>
      TextButton(
        onPressed: _busy ? null : onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: colors.textSecondary,
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      );
}
