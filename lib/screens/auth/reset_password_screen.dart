// =============================================================================
// AZAMAN — RESET PASSWORD
//
// For someone who forgot their password: ask for a link or a code, then give
// it back with a new password. Open to everyone, signed in or not. It signs
// nobody in: every session ends on the server, and the person signs in again.
//
// Two-tone like the other pages (AzTwoToneFrame): what to do is on the upper
// tone, the fields are on the lower one.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/services/password_reset.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  static const _minPassword = 8;

  final _to = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();
  final _authenticator = TextEditingController();

  /// Null while the server is asked, or when it could not be.
  ResetOptions? _options;
  bool _optionsFailed = false;
  bool _byEmail = true;

  /// What the server said after asking for a link or a code.
  ResetSent? _sent;
  ResetProof? _proof;
  bool _asksAuthenticator = false;

  /// The link was used or is too old: only a new one will do.
  bool _over = false;
  bool _done = false;
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    passwordResetSecret.addListener(_takeSecret);
    final secret = passwordResetSecret.value;
    if (secret == null) {
      _loadOptions();
    } else {
      _proof = ResetProof.link(secret);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => passwordResetSecret.value = null,
      );
    }
  }

  @override
  void dispose() {
    passwordResetSecret.removeListener(_takeSecret);
    for (final c in [_to, _code, _password, _again, _authenticator]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A link opened while this page is already up.
  void _takeSecret() {
    final secret = passwordResetSecret.value;
    if (secret == null) return;
    passwordResetSecret.value = null;
    if (!mounted) return;
    _clearAnswers();
    setState(() {
      _proof = ResetProof.link(secret);
      _sent = null;
      _done = false;
    });
  }

  void _clearAnswers() {
    for (final c in [_code, _password, _again, _authenticator]) {
      c.clear();
    }
    _asksAuthenticator = false;
    _over = false;
    _error = null;
  }

  Future<void> _loadOptions() async {
    setState(() {
      _options = null;
      _optionsFailed = false;
    });
    try {
      final options = await ref.read(passwordResetProvider).options();
      if (!mounted) return;
      setState(() {
        _options = options;
        _byEmail = options.email;
      });
    } catch (_) {
      if (mounted) setState(() => _optionsFailed = true);
    }
  }

  void _startAgain() {
    _clearAnswers();
    setState(() {
      _proof = null;
      _sent = null;
    });
    if (_options == null) _loadOptions();
  }

  Future<void> _ask() async {
    final to = _to.text.trim();
    if (to.isEmpty) {
      setState(
        () => _error = _byEmail
            ? 'Enter your email address.'
            : 'Enter your phone number.',
      );
      return;
    }
    await _run(() async {
      final reset = ref.read(passwordResetProvider);
      final sent = _byEmail
          ? await reset.askByEmail(to)
          : await reset.askByText(to);
      final requestId = sent.requestId;
      if (!mounted) return;
      setState(() {
        _sent = sent;
        if (!_byEmail && requestId != null) {
          _proof = ResetProof.text(requestId);
        }
      });
    });
  }

  String? _problem(ResetProof proof) {
    if (proof.texted && _code.text.trim().isEmpty) {
      return 'Enter the code we texted you.';
    }
    if (_password.text.length < _minPassword) {
      return 'Use at least $_minPassword characters.';
    }
    if (_password.text != _again.text) {
      return 'The two passwords are not the same.';
    }
    if (_asksAuthenticator && _authenticator.text.trim().isEmpty) {
      return 'Enter your authenticator code.';
    }
    return null;
  }

  Future<void> _save() async {
    final proof = _proof!;
    final problem = _problem(proof);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    await _run(() async {
      try {
        await ref
            .read(passwordResetProvider)
            .confirm(
              proof,
              code: _code.text.trim(),
              newPassword: _password.text,
              authenticatorCode: _asksAuthenticator
                  ? _authenticator.text.trim()
                  : '',
            );
        TextInput.finishAutofillContext();
        if (mounted) setState(() => _done = true);
      } on ApiException catch (e) {
        if (!mounted) rethrow;
        switch (e.code) {
          case 'RESET_TOTP_REQUIRED':
            // Being asked is not an error.
            setState(() => _asksAuthenticator = true);
          case 'RESET_TOTP_DENIED':
            _authenticator.clear();
            _asksAuthenticator = true;
            rethrow;
          case 'RESET_INVALID':
            // A mistyped code can be typed again; a link that is over cannot.
            _over = !proof.texted;
            rethrow;
          default:
            rethrow;
        }
      }
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(() => _error = plainError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The server ended every session, this phone's too.
  Future<void> _toSignIn() async {
    // With a new password no phone is known any more, and this one neither.
    unawaited(ref.read(knownPhonesProvider).forget());
    if (AuthGuard.isAuthenticated) {
      setState(() => _busy = true);
      await ref.read(authProvider).logout();
      if (!mounted) return;
    }
    context.go(AzRoutes.login);
  }

  String get _heading => _done ? 'Password changed' : 'Reset your password';

  bool get _nothingToSend =>
      _proof == null && _options == (email: false, text: false);

  String get _words {
    if (_done) {
      return 'Every device is signed out. Sign in with your new password.';
    }
    final sent = _sent;
    if (sent != null && sent.message.isNotEmpty) return sent.message;
    if (_proof != null) {
      return 'Choose a new password for your Azaman account. Every device '
          'will be signed out.';
    }
    if (_nothingToSend) {
      return 'We cannot send a reset link or a code yet. Write to '
          '$kSupportEmail from the email of your account and we will help '
          'you.';
    }
    return 'We send you a link or a code, and you choose a new password.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AzTwoToneFrame(
        title: 'Password',
        doodles: DoodlePage.marketplace,
        scrollKey: const ValueKey('reset-password-scroll'),
        showBack: true,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/');
          }
        },
        upper: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  _heading,
                  style: TextStyle(
                    color: tone.upper.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  _words,
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
        lower: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _fields(tone),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _fields(AzTwoTone tone) {
    if (_done) return [_action(tone, 'Sign in', _toSignIn)];
    final proof = _proof;
    if (proof != null) {
      return [
        if (!_over) ...[
          if (proof.texted)
            _field(
              tone,
              key: 'reset-code',
              label: 'Code from the text',
              controller: _code,
              keyboard: TextInputType.number,
              autofill: AutofillHints.oneTimeCode,
            ),
          _field(
            tone,
            key: 'reset-password',
            label: 'New password',
            hint: 'At least $_minPassword characters',
            controller: _password,
            secret: true,
            autofill: AutofillHints.newPassword,
          ),
          _field(
            tone,
            key: 'reset-again',
            label: 'New password again',
            controller: _again,
            secret: true,
            autofill: AutofillHints.newPassword,
          ),
          if (_asksAuthenticator)
            _field(
              tone,
              key: 'reset-authenticator',
              label: 'Authenticator code',
              hint: 'Or one of your backup codes',
              controller: _authenticator,
              autofill: AutofillHints.oneTimeCode,
            ),
        ],
        _problemText(tone),
        if (!_over) _action(tone, 'Save new password', _save),
        _link(
          tone,
          proof.texted ? 'Ask for a new code' : 'Ask for a new link',
          _startAgain,
        ),
      ];
    }
    if (_sent != null) {
      return [_link(tone, 'Nothing came? Ask again', _startAgain)];
    }
    if (_optionsFailed) {
      return [
        Text(
          'This page could not be loaded just now.',
          style: TextStyle(color: tone.lowerInk, fontSize: 15),
        ),
        const SizedBox(height: 12),
        _action(tone, 'Try again', _loadOptions),
      ];
    }
    final options = _options;
    if (options == null) {
      return [
        const SizedBox(height: 24),
        Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: tone.lowerInk,
              semanticsLabel: 'Loading',
            ),
          ),
        ),
      ];
    }
    if (_nothingToSend) {
      return [
        _problemText(tone),
        _action(
          tone,
          'Write to support',
          () => _run(() async {
            if (await writeToSupport() || !mounted) return;
            setState(
              () => _error =
                  'This phone has no mail app. The address is $kSupportEmail.',
            );
          }),
        ),
      ];
    }
    return [
      if (_byEmail)
        _field(
          tone,
          key: 'reset-email',
          label: 'Email address',
          controller: _to,
          keyboard: TextInputType.emailAddress,
          autofill: AutofillHints.email,
        )
      else
        _field(
          tone,
          key: 'reset-phone',
          label: 'Phone number',
          hint: 'The number you confirmed in Azaman',
          controller: _to,
          keyboard: TextInputType.phone,
          autofill: AutofillHints.telephoneNumber,
        ),
      _problemText(tone),
      _action(tone, _byEmail ? 'Email me a link' : 'Text me a code', _ask),
      if (options.email && options.text)
        _link(
          tone,
          _byEmail ? 'Use my phone number instead' : 'Use my email instead',
          () {
            _to.clear();
            setState(() {
              _byEmail = !_byEmail;
              _error = null;
            });
          },
        ),
      const SizedBox(height: 8),
      Text(
        'Joined with Google or Apple? You have no password to reset: use that '
        'button to sign in.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: tone.lowerSecondaryInk,
          fontSize: 13,
          height: 1.4,
        ),
      ),
    ];
  }

  Widget _problemText(AzTwoTone tone) {
    final error = _error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        liveRegion: true,
        child: Text(
          error,
          key: const ValueKey('reset-error'),
          style: TextStyle(color: tone.lower.danger, fontSize: 14, height: 1.4),
        ),
      ),
    );
  }

  Widget _field(
    AzTwoTone tone, {
    required String key,
    required String label,
    required TextEditingController controller,
    required String autofill,
    String? hint,
    TextInputType? keyboard,
    bool secret = false,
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
        obscureText: secret && _hidden,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: keyboard,
        autofillHints: [autofill],
        style: TextStyle(color: tone.lowerInk, fontSize: 16),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: tone.lowerSecondaryInk),
          helperText: hint,
          helperMaxLines: 3,
          helperStyle: TextStyle(color: tone.lowerSecondaryInk),
          filled: true,
          fillColor: tone.lowerCard,
          border: shape,
          enabledBorder: shape,
          disabledBorder: shape,
          focusedBorder: shape.copyWith(
            borderSide: BorderSide(color: tone.lowerInk, width: 1.5),
          ),
          suffixIcon: secret
              ? TextButton(
                  onPressed: () => setState(() => _hidden = !_hidden),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: tone.lowerInk,
                  ),
                  child: Text(_hidden ? 'Show' : 'Hide'),
                )
              : null,
        ),
      ),
    );
  }

  Widget _action(AzTwoTone tone, String label, VoidCallback onTap) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: ElevatedButton(
        onPressed: _busy ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: tone.lowerInk,
          foregroundColor: tone.lowerFill,
          disabledBackgroundColor: tone.lowerInk.withValues(alpha: 0.22),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(40),
          ),
          elevation: 0,
        ),
        child: _busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: tone.lowerFill,
                  semanticsLabel: 'One moment',
                ),
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }

  Widget _link(AzTwoTone tone, String label, VoidCallback onTap) => Center(
    child: TextButton(
      onPressed: _busy ? null : onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: tone.lowerSecondaryInk,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
