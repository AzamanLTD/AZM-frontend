import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// What the screen knows about this account's unlock methods.
enum _UnlockCapsPhase { loading, known, unknown }

/// The Azaman PIN, and which proof shows hidden balances.
class AzamanPinScreen extends ConsumerStatefulWidget {
  const AzamanPinScreen({super.key});

  @override
  ConsumerState<AzamanPinScreen> createState() => _AzamanPinScreenState();
}

class _AzamanPinScreenState extends ConsumerState<AzamanPinScreen> {
  final _pinController = TextEditingController();
  final _pinCurrentController = TextEditingController();
  final _pinConfirmController = TextEditingController();
  bool _pinSet = false;
  bool _obscurePin = true;
  bool _obscurePinConfirm = true;
  bool _loadingPin = false;
  bool _authenticatorOn = false;
  bool _biometricAvailable = false;

  /// The app-unlock capability read. Three states, because "we asked and could
  /// not find out" is not the same answer as "this account has nothing set up":
  /// showing an existing member as unconfigured is the bug this exists to stop.
  _UnlockCapsPhase _unlockCapsPhase = _UnlockCapsPhase.loading;
  AppUnlockCapabilities? _unlockCaps;

  /// Every read is stamped, so a slow answer for a previous account cannot
  /// paint itself over the current member's screen.
  int _unlockCapsGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadUnlockCapabilities();
    unawaited(_lookAtPhone());
  }

  @override
  void dispose() {
    _pinController.dispose();
    _pinCurrentController.dispose();
    _pinConfirmController.dispose();
    super.dispose();
  }

  Future<void> _lookAtPhone() async {
    final available = await BiometricService().isAvailable;
    if (mounted) setState(() => _biometricAvailable = available);
  }

  /// Ask the server what this account can actually use to unlock money.
  ///
  /// The screen used to default every factor to "not configured" and never ask,
  /// so a member who HAD a PIN saw an unconfigured account. Availability is a
  /// server fact; this screen only reports what the server said.
  Future<void> _loadUnlockCapabilities() async {
    final generation = ++_unlockCapsGeneration;
    final userId = ref.read(currentUserProvider).value?.id;
    if (mounted) {
      setState(() => _unlockCapsPhase = _UnlockCapsPhase.loading);
    }
    try {
      final caps = await ref.read(appUnlockGatewayProvider).capabilities();
      if (!mounted || generation != _unlockCapsGeneration) return;
      // An answer for someone else is not shown; it is asked again for whoever
      // is signed in now.
      if (ref.read(currentUserProvider).value?.id != userId) {
        return await _loadUnlockCapabilities();
      }
      setState(() {
        _unlockCaps = caps;
        _unlockCapsPhase = _UnlockCapsPhase.known;
        // The server's answer is the only reason these may read as configured,
        // and it is also the only reason they may read as unconfigured: the
        // old `|| _pinSet` latch meant a PIN deleted elsewhere kept demanding a
        // current PIN here. A failed read never reaches this branch, it becomes
        // "unknown", so nothing is cleared on a guess.
        _pinSet = caps.pinConfigured;
        _authenticatorOn = caps.authenticatorConfigured;
      });
    } catch (_) {
      if (!mounted || generation != _unlockCapsGeneration) return;
      setState(() {
        _unlockCaps = null;
        _unlockCapsPhase = _UnlockCapsPhase.unknown;
      });
    }
  }

  Future<void> _savePin() async {
    final pin = _pinController.text.trim();
    final confirm = _pinConfirmController.text.trim();

    if (pin.length != 4 || confirm.length != 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('PIN must be 4 digits'),
          backgroundColor: ref.read(themeProvider).colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (pin != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('PINs do not match'),
          backgroundColor: ref.read(themeProvider).colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // FAIL CLOSED ON AN UNCONFIRMED PIN STATUS.
    //
    // "/security/pin/set" on backend main reads only `pin` and overwrites
    // pinHash: no proof of the current PIN, no compare-and-swap, no refusal
    // codes. The verifying handler ships with the app-unlock routes, and the
    // capabilities read is the only signal this client has that they are
    // deployed. When that read fails, "no PIN yet" and "rotate an existing
    // PIN" are indistinguishable, so writing could silently replace a PIN the
    // member never proved. Nothing is written and nothing is claimed.
    if (_unlockCapsPhase != _UnlockCapsPhase.known) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Your PIN status could not be confirmed, so nothing was changed. '
            'Try again in a moment.',
          ),
          backgroundColor: ref.read(themeProvider).colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      unawaited(_loadUnlockCapabilities());
      return;
    }

    final currentPin = _pinCurrentController.text.trim();
    if (_pinSet) {
      if (currentPin.length != 4) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Enter your current PIN to change it'),
            backgroundColor: ref.read(themeProvider).colors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    setState(() => _loadingPin = true);

    try {
      final apiClient = ref.read(securityApiClientProvider);

      // One server-authoritative proof-and-update. The backend verifies the
      // current PIN inside this same request and refuses without touching the
      // hash, so a second /pin/verify call would be a rival verification path
      // that can disagree with the one that actually guards the write.
      await apiClient.post('/security/pin/set', {
        'pin': pin,
        if (_pinSet) 'currentPin': currentPin,
      });
      if (!mounted) return;

      HapticFeedback.heavyImpact();
      setState(() => _pinSet = true);
      ref.invalidate(unlockCapabilitiesProvider);
      unawaited(_loadUnlockCapabilities());
      _pinController.clear();
      _pinConfirmController.clear();
      _pinCurrentController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Azaman PIN set successfully'),
          backgroundColor: ref.read(themeProvider).colors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (err) {
      // A refusal is NOT a network fault. ApiClient throws for every non-2xx
      // response, so this is where the server's own code arrives: treating it
      // as a transport error used to hide a refusal behind "Network error".
      _showPinRefusal(code: err.code ?? '', message: err.message);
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
      if (mounted) setState(() => _loadingPin = false);
    }
  }

  /// Refusals are reported as refusals. The codes are the contract:
  /// PIN_FORMAT_INVALID, PIN_CURRENT_REQUIRED, PIN_REQUIRED, PIN_INVALID,
  /// PIN_LOCKED, PIN_ROTATION_CONFLICT and PIN_NOT_CONFIGURED.
  ///
  /// Two of them mean the client's view of the account is older than the
  /// server's, so the screen asks again instead of leaving the member to retry
  /// against a state that no longer exists. Nothing here ever reports a change,
  /// touches [_pinSet] upward, or discards the new PIN the member typed, and
  /// none of them claims what the active PIN currently is: after a conflict the
  /// stored hash may have been replaced by another operation, so the only
  /// truthful statement about it is that this attempt was not applied.
  void _showPinRefusal({required String code, required String message}) {
    if (!mounted) return;
    final refusal = switch (code) {
      'PIN_CURRENT_REQUIRED' => 'Enter your current PIN to change it.',
      'PIN_REQUIRED' =>
        'Your current PIN was missing from that request, so nothing was '
            'changed. Enter it and try again.',
      'PIN_INVALID' => 'That is not the current PIN. Nothing was changed.',
      'PIN_LOCKED' =>
        'Too many wrong attempts. Try again later. Nothing was changed.',
      'PIN_FORMAT_INVALID' => 'A PIN is four digits.',
      // A conflict means the compare-and-swap snapshot no longer matches the
      // stored hash. Something changed the PIN while this screen was open, but
      // which operation won and what the active PIN now is are facts only the
      // server holds, so this must never say the PIN is unchanged: that would
      // be a claim this client cannot make. It reports what it knows (the
      // details changed, this attempt was not applied) and asks for the
      // current PIN.
      'PIN_ROTATION_CONFLICT' =>
        'Your PIN details changed while this screen was open. This change '
            "wasn't applied. Refresh and enter the current PIN to continue.",
      'PIN_NOT_CONFIGURED' =>
        'No Azaman PIN is set on this account yet, so there was no current PIN '
            'to prove. Nothing was created. Save again to set one.',
      _ => message,
    };
    if (code == 'PIN_NOT_CONFIGURED') {
      // The server just said none exists: drop the current-PIN prompt rather
      // than keep asking for proof of something that is not there.
      setState(() => _pinSet = false);
      unawaited(_loadUnlockCapabilities());
    } else if (code == 'PIN_ROTATION_CONFLICT') {
      // The proof we hold is stale. Clearing it asks for the right one without
      // discarding the new PIN already typed.
      _pinCurrentController.clear();
      unawaited(_loadUnlockCapabilities());
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(refusal),
        backgroundColor: ref.read(themeProvider).colors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Azaman PIN',
    scrollKey: const ValueKey('azaman-pin-scroll'),
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: tone,
          dividers: false,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              // The status of this account's PIN is a server fact. Until it
              // arrives, the card may imply neither "no PIN" (which would
              // offer a first-time form over an existing secret) nor "PIN
              // active" (which would offer rotation the server may not have).
              child: _unlockCapsPhase == _UnlockCapsPhase.known
                  ? _form(look)
                  : _statusUnavailable(look),
            ),
          ],
        ),
        SettingsNote(
          'Four digits for showing your balances and opening Azaman when '
          'your finger or face will not do.',
          look: look,
        ),
        SettingsGroupTitle('What can show your balances', look: look),
        _methods(tone, look),
        SettingsGroupTitle('Ask me for this first', look: look),
        SettingsCard(tone: tone, children: _preferences(look)),
      ],
    ),
  );

  Widget _form(SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_pinSet) ...[
        // A status line, not a control: there is no removal here, and the form
        // below is the only thing that can change it.
        Row(
          children: [
            Icon(HugeIconsStroke.tick02, size: 18, color: look.good),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Azaman PIN active',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: look.ink,
                ),
              ),
            ),
            Text(
              'Change it below',
              style: TextStyle(
                color: look.quietInk,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // The server is the authority for rotation: it must be told the PIN
        // being replaced, so the person proves they know it before a new one
        // is written.
        _pinField(
          look,
          label: 'Current 4-digit PIN',
          controller: _pinCurrentController,
          obscure: _obscurePin,
          onToggleObscure: () => setState(() => _obscurePin = !_obscurePin),
        ),
        const SizedBox(height: 12),
      ],
      _pinField(
        look,
        label: 'New 4-digit PIN',
        controller: _pinController,
        obscure: _obscurePin,
        onToggleObscure: () => setState(() => _obscurePin = !_obscurePin),
      ),
      const SizedBox(height: 12),
      _pinField(
        look,
        label: 'Confirm PIN',
        controller: _pinConfirmController,
        obscure: _obscurePinConfirm,
        onToggleObscure: () =>
            setState(() => _obscurePinConfirm = !_obscurePinConfirm),
      ),
      const SizedBox(height: 16),
      SettingsButton(
        look: look,
        solid: true,
        label: _loadingPin ? 'Saving…' : 'Set PIN',
        // A second tap while the first is still in flight would be a second
        // write of the same secret.
        busy: _loadingPin,
        onTap: _loadingPin ? null : _savePin,
      ),
    ],
  );

  /// The server has not said whether this account has a PIN. An empty first
  /// time form here would sit over a PIN that might already exist. This says
  /// what is known (nothing yet), offers the one thing that can change that,
  /// and shows no field the app would write.
  Widget _statusUnavailable(SettingsLook look) {
    final loading = _unlockCapsPhase == _UnlockCapsPhase.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          loading ? 'Checking your PIN status…' : 'PIN status unavailable',
          key: const ValueKey('pin-status-unavailable'),
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: look.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          loading
              ? 'Azaman is asking the server what this account can use.'
              : 'Azaman could not confirm whether this account has a PIN, so '
                    'setting or changing one is unavailable right now. Nothing '
                    'has been changed.',
          style: TextStyle(fontSize: 13, height: 1.45, color: look.quietInk),
        ),
        if (!loading) ...[
          const SizedBox(height: 14),
          SettingsButton(
            key: const ValueKey('pin-status-retry'),
            look: look,
            label: 'Check again',
            onTap: _loadUnlockCapabilities,
          ),
        ],
      ],
    );
  }

  Widget _pinField(
    SettingsLook look, {
    required String label,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: look.quietInk,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: obscure ? 'Show PIN' : 'Hide PIN',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Icon(
              obscure ? HugeIconsStroke.viewOffSlash : HugeIconsStroke.view,
              color: look.quietInk,
              size: 20,
            ),
            onPressed: onToggleObscure,
          ),
        ],
      ),
      AzCodeBoxes(controller: controller, length: 4, obscure: obscure),
    ],
  );

  /// One truthful row for each way of unlocking. No row comes from a guess on
  /// the phone: it is the server's answer, or the card says there is none.
  Widget _methods(AzTwoTone tone, SettingsLook look) {
    if (_unlockCapsPhase == _UnlockCapsPhase.loading) {
      return SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            look: look,
            icon: SettingsDestination.moneyLock.icon,
            title: 'Checking what this account can use…',
            trailing: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: look.quietInk,
              ),
            ),
          ),
        ],
      );
    }
    final caps = _unlockCaps;
    if (_unlockCapsPhase == _UnlockCapsPhase.unknown || caps == null) {
      return SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.alert02,
            title: "We could not confirm this account's unlock methods.",
            subtitle: 'That is not the same as having none set up.',
            trailing: SettingsButton(
              look: look,
              label: 'Retry',
              onTap: _loadUnlockCapabilities,
            ),
          ),
        ],
      );
    }
    String word(bool there) => there ? 'Configured' : 'Not configured';
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          look: look,
          icon: SettingsDestination.pin.icon,
          title: 'Azaman PIN',
          subtitle: word(caps.pinConfigured),
        ),
        SettingsRow(
          look: look,
          icon: SettingsDestination.twoStep.icon,
          title: 'Authenticator app',
          subtitle: word(caps.authenticatorConfigured),
        ),
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.message01,
          title: 'SMS code',
          // Offered only when the server says it can really send one, and when
          // it cannot, the server's own reason is what the person reads.
          subtitle: caps.smsUnlockAvailable
              ? 'Available'
              : _smsUnavailableCopy(caps.smsUnavailableReason),
        ),
      ],
    );
  }

  /// The ways this account can really use, in the order the unlock tries them.
  List<Widget> _preferences(SettingsLook look) {
    final chosen = ref.watch(moneyUnlockPreferenceProvider);
    final userId = ref.read(currentUserProvider).value?.id;
    Widget choice(AppUnlockMethod method, String title, String subtitle) {
      final selected = chosen == method;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: SettingsRow(
          look: look,
          icon: switch (method) {
            AppUnlockMethod.deviceAuth => SettingsDestination.biometrics.icon,
            AppUnlockMethod.totp => SettingsDestination.twoStep.icon,
            _ => SettingsDestination.pin.icon,
          },
          title: title,
          subtitle: subtitle,
          trailing: SizedBox.square(
            dimension: 24,
            child: selected
                ? Icon(HugeIconsStroke.tick02, size: 22, color: look.ink)
                : null,
          ),
          onTap: () async {
            await ref
                .read(moneyUnlockPreferenceProvider.notifier)
                .remember(userId, method);
            if (mounted) AzamanHaptics.commit();
          },
        ),
      );
    }

    final rows = [
      if (_biometricAvailable)
        choice(
          AppUnlockMethod.deviceAuth,
          'Your phone’s lock',
          'Face, fingerprint or the phone’s passcode',
        ),
      if (_pinSet)
        choice(AppUnlockMethod.pin, 'Azaman PIN', 'The four digits above'),
      if (_authenticatorOn)
        choice(
          AppUnlockMethod.totp,
          'Authenticator app',
          'A code from your authenticator',
        ),
    ];
    if (rows.isNotEmpty) return rows;
    return [
      SettingsRow(
        look: look,
        icon: SettingsDestination.moneyLock.icon,
        title: 'Nothing to choose from yet',
        subtitle:
            'Set a PIN above, or add a fingerprint or face in your phone’s '
            'settings.',
      ),
    ];
  }

  /// The server's reason, in words a member can act on. An unknown reason is
  /// reported as unknown rather than guessed.
  String _smsUnavailableCopy(String? reason) {
    switch (reason) {
      case 'PHONE_UNVERIFIED':
        return 'Not available — verify your phone number first';
      case 'SMS_SERVICE_UNAVAILABLE':
        return 'Not available — SMS sending is not configured';
      default:
        return 'Not available';
    }
  }
}
