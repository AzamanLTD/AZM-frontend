// =============================================================================
// AZAMAN — CHANGE THE PASSWORD, ONE STEP AT A TIME
//
//   current   the password of today, and nothing else. The server checks it
//   right     it says so, then goes on by itself
//   choose    the new password, and the same again
//   done      said only once the server has stored it
//
//   POST /security/password/verify   { currentPassword }
//   POST /security/change-password   { currentPassword, newPassword }
//
// The check is for the person. What guards the password is the change itself:
// it carries the current one and the server proves it again. The change ends
// every sign-in of the account and gives this phone a new one, which is kept.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInput;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;

import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/security/password_box.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/security/step_words.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { current, right, choose, done }

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  static const int shortest = 8;

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();

  _Step _step = _Step.current;
  bool _hidden = true;
  bool _busy = false;
  String? _error;
  Timer? _onward;

  @override
  void dispose() {
    _onward?.cancel();
    _current.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  void _go(_Step step, {String? error}) {
    if (error != null) AzamanHaptics.warn();
    setState(() {
      _busy = false;
      if (step != _step) _hidden = true;
      _step = step;
      _error = error;
    });
  }

  void _wait() => setState(() {
    _busy = true;
    _error = null;
  });

  Future<void> _check() async {
    if (_busy || _step != _Step.current) return;
    if (_current.text.isEmpty) {
      return _go(_Step.current, error: 'Enter your current password.');
    }
    _wait();
    try {
      await ref.read(securityApiClientProvider).post(
        '/security/password/verify',
        {'currentPassword': _current.text},
      );
    } catch (e) {
      if (!mounted) return;
      // A server from before this check existed. Nothing is claimed about the
      // password: it is proved when the new one is saved.
      if (e is ApiException &&
          e.statusCode == 404 &&
          e.code != 'USER_NOT_FOUND') {
        return _go(_Step.choose);
      }
      return _refused(e, _Step.current);
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    _go(_Step.right);
    _onward = Timer(StepTick.sayRight, () {
      if (mounted) _go(_Step.choose);
    });
  }

  Future<void> _save() async {
    if (_busy || _step != _Step.choose) return;
    final next = _new.text;
    final wrong = next.length < ChangePasswordScreen.shortest
        ? 'Use at least ${ChangePasswordScreen.shortest} characters.'
        : next == _current.text
        ? 'That is the password you have now. Choose another one.'
        : next != _again.text
        ? 'Those two are not the same.'
        : null;
    if (wrong != null) return _go(_Step.choose, error: wrong);
    _wait();
    final api = ref.read(securityApiClientProvider);
    try {
      final res = await api.post('/security/change-password', {
        'currentPassword': _current.text,
        'newPassword': next,
      });
      await _keepSignIn(api, res.body);
    } catch (e) {
      if (mounted) _refused(e, _Step.choose);
      return;
    }
    if (!mounted) return;
    // The phone's password keeper offers to store the new one.
    TextInput.finishAutofillContext();
    AzamanHaptics.confirm();
    for (final box in [_current, _new, _again]) {
      box.clear();
    }
    _go(_Step.done);
    ref
      ..invalidate(signInMethodsProvider)
      ..invalidate(signedInDevicesProvider);
  }

  /// The password is stored by now. A phone that cannot keep the new sign-in
  /// has to sign in again, which is no reason to say it was not saved.
  Future<void> _keepSignIn(ApiClient api, String answer) async {
    try {
      final body = jsonDecode(answer);
      if (body is! Map) return;
      await api.keepSession(
        accessToken: (body['accessToken'] ?? body['token'])?.toString(),
        refreshToken: body['refreshToken']?.toString(),
      );
    } catch (e) {
      debugPrint('[Password] The new sign-in was not kept: $e');
    }
  }

  /// A refusal leads to the step that can put it right.
  void _refused(Object e, _Step at) {
    final code = e is ApiException ? e.code : null;
    switch (code) {
      case 'PASSWORD_INCORRECT':
        _current.clear();
        _go(
          _Step.current,
          error: at == _Step.current
              ? 'That is not your current password.'
              : 'That is not your current password. Nothing was changed.',
        );
      case 'PASSWORD_NOT_SET':
        // The page that opened this one shows the right page instead.
        _go(_Step.current, error: plainError(e));
        ref.invalidate(signInMethodsProvider);
      default:
        _go(at, error: plainError(e));
    }
  }

  (String, String) get _words => switch (_step) {
    _Step.current => (
      'Enter your current password',
      'We check it first. Then you choose a new one.',
    ),
    _Step.right => ('Password is correct', ''),
    _Step.choose => (
      'Choose a new password',
      'At least ${ChangePasswordScreen.shortest} characters.',
    ),
    _Step.done => (
      'Your password is changed',
      'Your other devices are signed out.',
    ),
  };

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    // The password of today is not work that can be lost.
    fields: [_new, _again],
    sending: _busy && _step == _Step.choose,
    finished: _step == _Step.done,
    child: SettingsPage(
      title: 'Password',
      scrollKey: const ValueKey('change-password-scroll'),
      lower: (context, tone, look) {
        final (title, words) = _words;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: StepSlider(
              step: _step.index,
              child: AutofillGroup(
                onDisposeAction: AutofillContextAction.cancel,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StepWords(
                      tone: tone,
                      title: title,
                      words: words,
                      error: _error,
                      errorKey: const ValueKey('change-password-error'),
                    ),
                    ...switch (_step) {
                      _Step.current => _askCurrent(tone, look),
                      _Step.right => [StepTick(tone: tone)],
                      _Step.choose => _askNew(tone, look),
                      _Step.done => [
                        StepTick(tone: tone),
                        const SizedBox(height: 20),
                        SettingsButton(
                          key: const ValueKey('change-password-leave'),
                          look: look,
                          solid: true,
                          label: 'Done',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    },
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  List<Widget> _askCurrent(AzTwoTone tone, SettingsLook look) => [
    PasswordBox(
      key: const ValueKey('change-password-current'),
      look: look,
      fill: tone.lowerCard,
      controller: _current,
      label: 'Current password',
      isNew: false,
      hidden: _hidden,
      enabled: !_busy,
      onEye: () => setState(() => _hidden = !_hidden),
      onDone: _check,
    ),
    const SizedBox(height: 16),
    SettingsButton(
      key: const ValueKey('change-password-check'),
      look: look,
      solid: true,
      label: 'Continue',
      busy: _busy,
      onTap: _check,
    ),
    const SizedBox(height: 8),
    SettingsButton(
      key: const ValueKey('change-password-forgot'),
      look: look,
      label: 'Forgot password?',
      fill: Colors.transparent,
      ink: look.groundInk,
      onTap: _busy ? null : () => context.push(AzRoutes.resetPassword),
    ),
  ];

  List<Widget> _askNew(AzTwoTone tone, SettingsLook look) => [
    PasswordBox(
      key: const ValueKey('change-password-new'),
      look: look,
      fill: tone.lowerCard,
      controller: _new,
      label: 'New password',
      hidden: _hidden,
      enabled: !_busy,
      onEye: () => setState(() => _hidden = !_hidden),
    ),
    const SizedBox(height: 10),
    PasswordBox(
      key: const ValueKey('change-password-again'),
      look: look,
      fill: tone.lowerCard,
      controller: _again,
      label: 'The same password again',
      hidden: _hidden,
      enabled: !_busy,
      onDone: _save,
    ),
    const SizedBox(height: 16),
    SettingsButton(
      key: const ValueKey('change-password-save'),
      look: look,
      solid: true,
      label: 'Save',
      busy: _busy,
      onTap: _save,
    ),
  ];
}
