// =============================================================================
// PASSWORD, for whichever account opens it.
//
// Someone who joined with Google or Apple has no password, and used to be
// asked for the one they never had. They set a first one here: they sign in
// with that provider once more, and the server takes the password only with
// that proof.
//
//   POST /security/set-password   { newPassword, provider, idToken }
//
// Every other device is signed out by it; this phone keeps the new sign-in the
// server gives back.
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/change_password_screen.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/security/provider_proof.dart';

/// Opens the page this account can use: change the password, or set a first
/// one. When the server does not say, it is the change page, and the server
/// has the last word there.
class PasswordPage extends ConsumerWidget {
  const PasswordPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(signInMethodsProvider);
    if (answer.isLoading && !answer.hasValue) {
      return SettingsPage(
        title: 'Password',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Center(
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: look.groundInk,
                semanticsLabel: 'Checking how you sign in',
              ),
            ),
          ),
        ),
      );
    }
    final methods = answer.valueOrNull;
    return methods != null && methods.canSetPassword
        ? SetPasswordScreen(methods: methods)
        : const ChangePasswordScreen();
  }
}

class SetPasswordScreen extends ConsumerStatefulWidget {
  const SetPasswordScreen({super.key, required this.methods, this.ssoGateway});

  final SignInMethods methods;

  /// Google's or Apple's own sheet; tests replace it.
  final SsoGateway? ssoGateway;

  @override
  ConsumerState<SetPasswordScreen> createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends ConsumerState<SetPasswordScreen> {
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final password = _new.text;
    if (password.length < 8) {
      setState(() => _problem = 'Use at least 8 characters.');
      return;
    }
    if (password != _again.text) {
      setState(() => _problem = 'The two passwords are not the same.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    var saved = false;
    try {
      final proof = await askProviderProof(
        context,
        widget.methods,
        gateway: widget.ssoGateway,
      );
      if (proof != null) {
        final api = ref.read(securityApiClientProvider);
        final res = await api.post('/security/set-password', {
          'newPassword': password,
          'provider': proof.provider,
          'idToken': proof.idToken,
        });
        saved = true;
        final body = jsonDecode(res.body);
        if (body is Map) {
          await api.keepSession(
            accessToken: (body['accessToken'] ?? body['token'])?.toString(),
            refreshToken: body['refreshToken']?.toString(),
          );
        }
      }
    } on SsoCancelledException {
      // Closed by the person: nothing was sent and nothing changed.
    } on SsoNotConfiguredException catch (e) {
      problem = e.reason;
    } on SsoException catch (e) {
      problem = e.message;
    } catch (e) {
      // Once the server has the password, a phone that could not keep the new
      // sign-in only means signing in again.
      if (!saved) problem = 'Not saved. ${plainError(e)}';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    if (!saved) return;
    ref
      ..invalidate(signInMethodsProvider)
      ..invalidate(signedInDevicesProvider);
    AzamanHaptics.confirm();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Password saved. Your other devices are signed out.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.methods;
    final name = m.google && m.apple
        ? 'Google or Apple'
        : m.apple
        ? 'Apple'
        : 'Google';
    return AzLeaveGuard(
      fields: [_new, _again],
      sending: _busy,
      child: SettingsPage(
        title: 'Set a password',
        scrollKey: const ValueKey('set-password-scroll'),
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsCard(
              tone: tone,
              dividers: false,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'You sign in with $name and have no password yet. '
                          'With one you can also sign in with your email.',
                          style: TextStyle(
                            color: look.quietInk,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _field(look, _new, 'New password', eye: true),
                        const SizedBox(height: 10),
                        _field(look, _again, 'The same password again'),
                        const SizedBox(height: 16),
                        SettingsButton(
                          key: const ValueKey('set-password-save'),
                          look: look,
                          solid: true,
                          label: 'Confirm with $name and save',
                          busy: _busy,
                          onTap: _save,
                        ),
                        if (_problem != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _problem!,
                                style: TextStyle(
                                  color: look.danger,
                                  fontSize: 13.5,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            SettingsNote(
              'Your other devices are signed out when it is saved.',
              look: look,
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    SettingsLook look,
    TextEditingController controller,
    String label, {
    bool eye = false,
  }) => TextField(
    controller: controller,
    enabled: !_busy,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: const [AutofillHints.newPassword],
    style: TextStyle(color: look.ink, fontSize: 16),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: look.quietInk),
      floatingLabelStyle: TextStyle(color: look.ink),
      filled: true,
      fillColor: look.iconTint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: look.ink, width: 1.6),
      ),
      suffixIcon: eye
          ? IconButton(
              tooltip: _hidden ? 'Show passwords' : 'Hide passwords',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden ? HugeIconsStroke.viewOffSlash : HugeIconsStroke.view,
                color: look.quietInk,
                size: 20,
              ),
            )
          : null,
    ),
  );
}
