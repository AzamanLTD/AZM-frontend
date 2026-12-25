import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/animated_qr_dust.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/security/backup_codes.dart';

/// Two-step sign-in: the authenticator, and the backup codes for the day it is
/// not at hand.
class TwoStepScreen extends ConsumerStatefulWidget {
  const TwoStepScreen({super.key});

  @override
  ConsumerState<TwoStepScreen> createState() => _TwoStepScreenState();
}

class _TwoStepScreenState extends ConsumerState<TwoStepScreen> {
  /// Null until the server or the profile has said.
  bool? _on;
  bool get _twoFactorEnabled => _on ?? false;
  set _twoFactorEnabled(bool value) => _on = value;

  /// A secret has been minted and the QR is on screen, but NO code has been
  /// confirmed yet. The authenticator is not protecting anything at this
  /// point, so this must never read as "enabled".
  bool _twoFactorPending = false;
  bool _showQrSetup = false;
  bool _loading2fa = false;
  bool _answered = false;
  String _qrData = '';
  String _secret = '';
  final _verificationCodeController = TextEditingController();

  /// The code typed into the turn-off dialog.
  final _disableCodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _verificationCodeController.dispose();
    _disableCodeController.dispose();
    super.dispose();
  }

  /// The account's own flag first, then the server's answer. An account with an
  /// authenticator must never be offered to set one up.
  Future<void> _load() async {
    if (!mounted) return;
    if (ref.read(authProvider).user?.isTwoFactorEnabled == true) {
      setState(() => _on = true);
    }
    try {
      final caps = await ref.refresh(unlockCapabilitiesProvider.future);
      if (!mounted) return;
      setState(() {
        _answered = true;
        // Not while a code is being confirmed: the answer is from before it.
        if (!_twoFactorPending) _on = caps.authenticatorConfigured;
      });
    } catch (_) {
      if (mounted) setState(() => _answered = true);
    }
  }

  void _changed() => ref
    ..invalidate(unlockCapabilitiesProvider)
    ..invalidate(backupCodesLeftProvider);

  void _onToggle2fa(bool value) async {
    if (value) {
      // Its codes open money, and the server asks for no proof to turn it on.
      if (!await askIfItIsYou(
        context,
        title: 'Show it is you',
        reason: 'Turn on two-step sign-in',
      )) {
        return;
      }
      if (!mounted) return;
      // Enable: call setup endpoint to get QR code
      setState(() {
        _loading2fa = true;
      });
      try {
        final apiClient = ref.read(securityApiClientProvider);
        final res = await apiClient.post('/security/2fa/setup', {});
        if (!mounted) return;
        if (res.statusCode == 200 || res.statusCode == 201) {
          final body = jsonDecode(res.body);
          final data = body['data'] ?? body;
          setState(() {
            // A secret exists; nothing is enabled until the server confirms a
            // code from it. Showing "on" here was the defect.
            _twoFactorEnabled = false;
            _twoFactorPending = true;
            _showQrSetup = true;
            _qrData = data['qrCodeDataURL'] ?? data['otpauthUrl'] ?? '';
            _secret = data['secret'] ?? '';
          });
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to setup 2FA (${res.statusCode})'),
              backgroundColor: ref.read(themeProvider).colors.danger,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(plainError(e)),
            backgroundColor: ref.read(themeProvider).colors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } finally {
        if (mounted) setState(() => _loading2fa = false);
      }
    } else {
      // Turning protection OFF needs proof, and the switch must not move until
      // the server agrees. Flipping it first meant a member could walk away
      // believing 2FA was off while the backend still required it.
      await _confirmDisable2fa();
      return;
    }
    HapticFeedback.mediumImpact();
  }

  /// Ask for the current code, then disable. The switch only moves after the
  /// server confirms; a refusal leaves protection ON and says why. Every branch
  /// here used to end in silence, which is the worst possible outcome for a
  /// security switch.
  Future<void> _confirmDisable2fa() async {
    // Owned by the State, not by this call: disposing it when showDialog
    // returns tears the controller out from under the dialog's own exit
    // animation, which throws "used after being disposed".
    final controller = _disableCodeController..clear();
    final code = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = ref.read(themeProvider).colors;
        return AlertDialog(
          backgroundColor: colors.surface,
          title: Text(
            'Turn off two-factor authentication?',
            style: TextStyle(color: colors.textPrimary),
          ),
          // A dialog sizes its content by intrinsic width, which the boxes'
          // own layout cannot answer, so the width is given here.
          content: SizedBox(
            width: 280,
            child: AzCodeBoxes(
              controller: controller,
              length: 6,
              autofocus: true,
              obscure: false,
              oneTimeCode: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Turn off'),
            ),
          ],
        );
      },
    );
    if (!mounted || code == null) return;
    await _disable2fa(code);
  }

  Future<void> _disable2fa(String code) async {
    if (code.length != 6) {
      _securityNotice('Enter the 6-digit code from your authenticator', false);
      return;
    }
    setState(() => _loading2fa = true);
    try {
      final apiClient = ref.read(securityApiClientProvider);
      final res = await apiClient.post('/security/2fa/disable', {
        'token': code,
      });
      if (!mounted) return;
      if (res.statusCode == 200) {
        // Confirmed off by the server — only now does the switch move.
        setState(() {
          _twoFactorEnabled = false;
          _twoFactorPending = false;
          _showQrSetup = false;
          _verificationCodeController.clear();
        });
        _changed();
        _securityNotice('Two-factor authentication is off', false);
      } else {
        _securityNotice(_serverMessage(res, 'Could not turn off 2FA'), true);
      }
    } on ApiException catch (e) {
      // The client raises on non-2xx, so a refusal arrives here, not as a
      // status code. Its message is the server's own reason — the member is
      // told why the code was rejected AND that protection is still on.
      _securityNotice(e.message, true);
    } catch (_) {
      _securityNotice('Could not reach Azaman. 2FA is still on.', true);
    } finally {
      if (mounted) setState(() => _loading2fa = false);
    }
  }

  /// The server's own message, or a truthful fallback. Never a guessed one.
  String _serverMessage(dynamic res, String fallback) {
    try {
      final body = jsonDecode(res.body);
      final message = body['message'] ?? body['error'];
      if (message is String && message.trim().isNotEmpty) return message;
    } catch (_) {
      // Non-JSON error body: the fallback is the honest answer.
    }
    return fallback;
  }

  void _securityNotice(String message, bool isError) {
    if (!mounted) return;
    final colors = ref.read(themeProvider).colors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colors.danger : colors.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _verifyCode() async {
    final code = _verificationCodeController.text.trim();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter a valid 6-digit code'),
          backgroundColor: ref.read(themeProvider).colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _loading2fa = true);

    try {
      final apiClient = ref.read(securityApiClientProvider);
      // An older server ignores withBackupCodes and sends none; the row below
      // the switch then offers to make them.
      final res = await apiClient.post('/security/2fa/verify', {
        'token': code,
        'withBackupCodes': true,
      });
      if (!mounted) return;

      if (res.statusCode == 200) {
        HapticFeedback.heavyImpact();
        _securityNotice('Two-factor authentication is on', false);
        setState(() {
          _showQrSetup = false;
          _twoFactorPending = false;
          // Enabled, because the SERVER confirmed a code from the secret.
          _twoFactorEnabled = true;
          _verificationCodeController.clear();
        });
        _changed();
        final codes = backupCodesIn(jsonDecode(res.body));
        if (codes != null) {
          await showBackupCodes(
            context,
            codes: codes,
            colors: ref.read(themeProvider).colors,
          );
        }
      } else {
        final errBody = jsonDecode(res.body);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errBody['message'] ?? 'Verification failed'),
            backgroundColor: ref.read(themeProvider).colors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(plainError(e)),
          backgroundColor: ref.read(themeProvider).colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _loading2fa = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Two-step sign-in',
    scrollKey: const ValueKey('two-step-scroll'),
    lower: (context, tone, look) {
      final colors = tone.lower;
      Widget words(String text) => Text(
        text,
        style: TextStyle(color: look.quietInk, fontSize: 13, height: 1.4),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCard(
            tone: tone,
            dividers: false,
            children: [
              SettingsSwitchRow(
                key: const ValueKey('two-step-switch'),
                look: look,
                tone: tone,
                icon: SettingsDestination.twoStep.icon,
                title: 'Google Authenticator',
                subtitle: _twoFactorEnabled
                    ? 'On — a code is required when you sign in'
                    : _twoFactorPending
                    ? 'Not enabled yet — confirm a code below'
                    : _on == null
                    ? (_answered
                          ? 'We could not check this'
                          : 'Checking your account')
                    : 'Any authenticator app works',
                value: _on ?? (_twoFactorPending ? false : null),
                saving: _loading2fa,
                onChanged: _onToggle2fa,
              ),
              if (_on == null && _answered)
                Padding(
                  padding: const EdgeInsets.fromLTRB(63, 0, 16, 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SettingsButton(
                      look: look,
                      label: 'Try again',
                      onTap: () {
                        setState(() => _answered = false);
                        _load();
                      },
                    ),
                  ),
                ),
              if (_twoFactorEnabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: BackupCodesRow(
                    api: ref.read(securityApiClientProvider),
                    colors: colors.copyWith(
                      textSecondary: look.quietInk,
                      danger: look.danger,
                      accent: look.dark ? look.accent : look.ink,
                    ),
                  ),
                ),
              if (_showQrSetup && !_twoFactorEnabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // No claim of protection until a code lands.
                      words(
                        'Two-step sign-in is not on yet. It turns on when you '
                        'confirm a code from your authenticator app.',
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: Semantics(
                          image: true,
                          label: 'Code to scan with your authenticator app',
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: ShapeDecoration(
                              color: Colors.white,
                              shape: settingsShape(24),
                            ),
                            child: AnimatedQrDust(
                              data: _qrData.isNotEmpty
                                  ? _qrData
                                  : 'otpauth://totp/Azaman?secret=$_secret&issuer=Azaman',
                              size: 180,
                              inkColor: Colors.black,
                              backgroundColor: Colors.white,
                              errorCorrectLevel: 0,
                            ),
                          ),
                        ),
                      ),
                      if (_secret.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        words(
                          'Authenticator on this phone? Copy the key and add '
                          'it there by hand.',
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: SettingsButton(
                            look: look,
                            label: 'Copy the key',
                            onTap: () async {
                              await Clipboard.setData(
                                ClipboardData(text: _secret),
                              );
                              _securityNotice('Key copied', false);
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      AzCodeBoxes(
                        controller: _verificationCodeController,
                        length: 6,
                        obscure: false,
                        oneTimeCode: true,
                      ),
                      const SizedBox(height: 16),
                      SettingsButton(
                        look: look,
                        solid: true,
                        label: 'Verify & Enable',
                        onTap: _verifyCode,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SettingsNote(
            'After your password, Azaman asks for a code from the app. Someone '
            'who learns your password still cannot get in.',
            look: look,
          ),
        ],
      );
    },
  );
}
