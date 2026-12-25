// AZAMAN — THE UNLOCK CHALLENGE SHEET
//
// What the member sees after tapping the lock. It offers ONLY challenges the
// backend says this account has, and it never claims success the server did not
// give: a refusal is shown with the server's own reason, including how many
// attempts remain. Nothing is stored here except the method choice, which is
// device-specific and account-scoped.
//
// An account with no unlock method at all (the server said so, not a failed
// call) does not hit a dead end: the sheet becomes "Create your PIN". The member
// types a new four-digit PIN, types it again, and the server stores it; only
// after the server then accepts that PIN does the sheet report "unlocked". A
// PIN that is too easy to guess is refused here, with the reason.
//
// Design credit and pin entry follow the same restrained sheet language as the
// rest of Home: one surface, one primary action, no decorative colour.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/pin_strength.dart';
import 'package:azaman/widgets/az_code_boxes.dart';

/// Opens the challenge sheet. Returns [MoneyUnlockOutcome.unlocked] ONLY when
/// the backend accepted the proof.
Future<MoneyUnlockResult> showMoneyUnlockSheet(
  BuildContext context, {
  required AppUnlockGateway gateway,
  required AppUnlockCapabilities capabilities,
  AppUnlockMethod? initialMethod,
  Object? userId,
}) async {
  final result = await showModalBottomSheet<MoneyUnlockResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MoneyUnlockSheet(
      gateway: gateway,
      capabilities: capabilities,
      initialMethod: initialMethod,
      userId: userId,
    ),
  );
  return result ?? const MoneyUnlockResult(MoneyUnlockOutcome.cancelled);
}

class _MoneyUnlockSheet extends ConsumerStatefulWidget {
  const _MoneyUnlockSheet({
    required this.gateway,
    required this.capabilities,
    required this.userId,
    this.initialMethod,
  });

  final AppUnlockGateway gateway;
  final AppUnlockCapabilities capabilities;
  final Object? userId;
  final AppUnlockMethod? initialMethod;

  @override
  ConsumerState<_MoneyUnlockSheet> createState() => _MoneyUnlockSheetState();
}

class _MoneyUnlockSheetState extends ConsumerState<_MoneyUnlockSheet> {
  late AppUnlockMethod? _method =
      widget.initialMethod ??
      (widget.capabilities.configured.isEmpty
          ? null
          : widget.capabilities.configured.first);
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  bool _busy = false;
  String? _error;
  AppUnlockSmsChallenge? _challenge;

  /// Create-PIN state. [_firstPin] is the first entry, held only until the
  /// confirmation is typed; it is never logged, shown or kept past that.
  String? _firstPin;
  bool get _confirming => _firstPin != null;

  /// The account's capabilities as last confirmed. Seeded from the caller and
  /// re-read whenever the server says our view is stale, so a method the
  /// backend no longer has cannot stay on screen.
  late AppUnlockCapabilities _caps = widget.capabilities;

  /// The account has no unlock method at all, the server said so, and this
  /// gateway can store a first PIN: the sheet creates one instead of asking
  /// for one that cannot exist.
  bool get _createMode =>
      widget.gateway is PinCreationGateway &&
      _caps.known &&
      _caps.configured.isEmpty;

  @override
  void initState() {
    super.initState();
    _input.addListener(_clearErrorOnTyping);
  }

  /// Create mode only: typing after a refusal clears the red state, so the
  /// next refusal shakes the boxes again.
  void _clearErrorOnTyping() {
    if (_createMode && _error != null && _input.text.isNotEmpty && mounted) {
      setState(() => _error = null);
    }
  }

  @override
  void dispose() {
    _firstPin = null;
    _input.removeListener(_clearErrorOnTyping);
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  bool get _isDemo => widget.gateway is DemoAppUnlockGateway;

  String _labelFor(AppUnlockMethod method) => switch (method) {
    AppUnlockMethod.deviceAuth => 'Device unlock',
    AppUnlockMethod.pin => 'Azaman PIN',
    AppUnlockMethod.totp => 'Authenticator code',
    AppUnlockMethod.sms => 'Text message code',
  };

  /// The backend refuses anything that is not four digits, so the field stops
  /// at four rather than letting the member type a PIN that cannot be sent.
  int _maxLengthFor(AppUnlockMethod? method) => switch (method) {
    AppUnlockMethod.pin || null => 4,
    AppUnlockMethod.totp || AppUnlockMethod.sms => 6,
    AppUnlockMethod.deviceAuth => 4,
  };

  String _hintFor(AppUnlockMethod method) => switch (method) {
    AppUnlockMethod.deviceAuth => 'Your phone’s own screen lock',
    AppUnlockMethod.pin => '4 digits',
    AppUnlockMethod.totp => '6 digits from your authenticator',
    AppUnlockMethod.sms => '6 digits sent to your phone',
  };

  /// The server's own refusal codes, in words the member can act on.
  String _messageFor(AppUnlockRefusal refusal) {
    final left = refusal.attemptsLeft;
    final tail = left == null
        ? ''
        : ' $left ${left == 1 ? 'try' : 'tries'} left.';
    return switch (refusal.code) {
      // PIN_REQUIRED means the request carried no PIN at all. The input is
      // guarded before sending, so this is the server speaking on an edge we
      // did not anticipate: name the missing input instead of guessing.
      'PIN_REQUIRED' => 'Enter your 4-digit PIN.',
      'PIN_FORMAT_INVALID' => 'Your PIN is four digits.',
      // Stale client view: the account has no PIN, whatever we last heard.
      // The caller re-reads capabilities so the sheet stops offering it.
      'PIN_NOT_CONFIGURED' => 'No Azaman PIN is set for this account yet.',
      'PIN_INVALID' => 'That PIN is not right.$tail',
      'PIN_LOCKED' => 'Too many wrong PINs. PIN unlock is locked for now.',
      'TOTP_REQUIRED' => 'Enter the 6 digit code.',
      'TOTP_NOT_CONFIGURED' =>
        'Two-factor is not set up yet, so there is no code to enter.',
      'TOTP_INVALID' => 'That code is not right.$tail',
      'TOTP_REPLAYED' => 'That code was already used. Wait for the next one.',
      'TOTP_LOCKED' =>
        'Too many wrong codes. Authenticator unlock is locked for now.',
      'PHONE_UNVERIFIED' => 'Verify your phone number first.',
      'SMS_SERVICE_UNAVAILABLE' ||
      'SMS_PROVIDER_UNSUPPORTED' ||
      'SMS_PROVIDER_MISCONFIGURED' =>
        'Text message unlock is not available right now.',
      'CHALLENGE_THROTTLED' => 'Please wait a moment before asking for a code.',
      'CHALLENGE_EXPIRED' => 'That code expired. Ask for a new one.',
      'CHALLENGE_LOCKED' => 'Too many wrong codes. Ask for a new one later.',
      'CODE_INVALID' => 'That code is not right.$tail',
      'CHALLENGE_REQUIRED' || 'CODE_REQUIRED' => 'Ask for a code first.',
      'CHALLENGE_INVALID' => 'That challenge is no longer valid.',
      // The server could not check the proof at all. Nothing was wrong with
      // what the member typed, and saying "that did not work" would send them
      // hunting for a PIN they already know.
      'APP_UNLOCK_STATE_UNAVAILABLE' =>
        'We could not check that just now. Your code may be right: try again '
            'in a minute.',
      'CAPABILITIES_UNAVAILABLE' ||
      'UNLOCK_UNAVAILABLE' ||
      'UNLOCK_CHALLENGE_FAILED' =>
        'Unlock is unavailable right now. Try again shortly.',
      _ => 'That did not work. Try again.',
    };
  }

  // ── Create your PIN ───────────────────────────────────────────────────────

  /// One step of creation: the first entry is checked and held, the second
  /// must match it. Never sends anything until both agree.
  Future<void> _advanceCreate() async {
    if (_busy) return;
    final value = _input.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(value)) {
      setState(() => _error = 'Your PIN is four digits.');
      return;
    }
    if (!_confirming) {
      final weak = weakPinReason(value);
      if (weak != null) {
        setState(() {
          _error = weak;
          _input.clear();
        });
        _inputFocus.requestFocus();
        AzamanHaptics.selection();
        return;
      }
      setState(() {
        _firstPin = value;
        _error = null;
        _input.clear();
      });
      _inputFocus.requestFocus();
      return;
    }
    if (value != _firstPin) {
      setState(() {
        _error = 'Those two did not match. Type your new PIN again.';
        _input.clear();
      });
      _inputFocus.requestFocus();
      AzamanHaptics.selection();
      return;
    }
    await _storePin(value);
  }

  void _startOver() {
    setState(() {
      _firstPin = null;
      _error = null;
      _input.clear();
    });
    _inputFocus.requestFocus();
  }

  Future<void> _storePin(String pin) async {
    final Object gateway = widget.gateway;
    if (gateway is! PinCreationGateway) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var saved = false;
    try {
      await gateway.createPin(pin);
      saved = true;
      // The PIN is only good if the server now accepts it: unlocking is the
      // server's verdict on the very PIN just created, never ours.
      await widget.gateway.verifyPin(pin);
      if (!mounted) return;
      await ref
          .read(moneyUnlockPreferenceProvider.notifier)
          .remember(widget.userId, AppUnlockMethod.pin);
      if (!mounted) return;
      AzamanHaptics.confirm();
      Navigator.of(
        context,
      ).pop(const MoneyUnlockResult(MoneyUnlockOutcome.unlocked));
    } on AppUnlockRefusal catch (refusal) {
      if (!mounted) return;
      _firstPin = null;
      if (saved) {
        // Stored, but the server did not accept it for unlocking yet. The
        // account does have a PIN now (the server said 200), so the sheet
        // switches to plain PIN entry and says exactly that.
        setState(() {
          _busy = false;
          _caps = const AppUnlockCapabilities(
            pinConfigured: true,
            authenticatorConfigured: false,
            phoneVerified: false,
            smsUnlockAvailable: false,
          );
          _method = AppUnlockMethod.pin;
          _input.clear();
          _error =
              'Your PIN is saved, but we could not unlock just now. '
              'Enter it to unlock.';
        });
        _inputFocus.requestFocus();
        return;
      }
      setState(() {
        _busy = false;
        _input.clear();
        _error = _createRefusalText(refusal);
      });
      _inputFocus.requestFocus();
      AzamanHaptics.selection();
      if (refusal.code == 'PIN_CURRENT_REQUIRED' ||
          refusal.code == 'PIN_ROTATION_CONFLICT') {
        // The account has a PIN after all: ask the server and show PIN entry.
        await _refreshCapabilities();
      }
    } catch (_) {
      if (!mounted) return;
      _firstPin = null;
      setState(() {
        _busy = false;
        _input.clear();
        _error = saved
            ? 'Your PIN is saved, but we could not unlock just now. '
                  'Check your connection and enter it to unlock.'
            : 'We could not save your PIN, so nothing changed. '
                  'Check your connection and try again.';
        if (saved) {
          _caps = const AppUnlockCapabilities(
            pinConfigured: true,
            authenticatorConfigured: false,
            phoneVerified: false,
            smsUnlockAvailable: false,
          );
          _method = AppUnlockMethod.pin;
        }
      });
      _inputFocus.requestFocus();
    }
  }

  String _createRefusalText(AppUnlockRefusal refusal) => switch (refusal.code) {
    'PIN_FORMAT_INVALID' => 'Your PIN is four digits.',
    'PIN_LOCKED' => 'Too many attempts. Try again later. Nothing was changed.',
    'PIN_CURRENT_REQUIRED' || 'PIN_ROTATION_CONFLICT' =>
      'This account already has a PIN. Enter it to unlock.',
    _ => 'We could not save your PIN, so nothing changed. Try again.',
  };

  Future<void> _submit() async {
    if (_createMode) return _advanceCreate();
    final method = _method;
    if (method == null || _busy) return;
    final value = _input.text.trim();
    if (method != AppUnlockMethod.sms && value.isEmpty) {
      setState(() => _error = 'Enter your ${_hintFor(method).toLowerCase()}.');
      return;
    }
    if (method == AppUnlockMethod.pin && value.length != 4) {
      // One round trip saved, and the member is told the rule instead of a
      // server error: the PIN is four digits, not four to eight.
      setState(() => _error = 'Your PIN is four digits.');
      return;
    }
    if (method == AppUnlockMethod.sms && _challenge == null) {
      await _sendCode();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      switch (method) {
        case AppUnlockMethod.pin:
          await widget.gateway.verifyPin(value);
        case AppUnlockMethod.totp:
          await widget.gateway.verifyTotp(value);
        case AppUnlockMethod.sms:
          await widget.gateway.verifySmsChallenge(
            challengeId: _challenge!.challengeId,
            code: value,
          );
        case AppUnlockMethod.deviceAuth:
          break;
      }
      if (!mounted) return;
      // Remembering the choice is a convenience, and it can never stand
      // between the member and an unlock the server already granted (the
      // notifier swallows storage failures itself).
      await ref
          .read(moneyUnlockPreferenceProvider.notifier)
          .remember(widget.userId, method);
      if (!mounted) return;
      AzamanHaptics.confirm();
      // Unlocked is only ever reported from here — after the server said yes.
      Navigator.of(
        context,
      ).pop(const MoneyUnlockResult(MoneyUnlockOutcome.unlocked));
    } on AppUnlockRefusal catch (refusal) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(refusal);
        // A refused code is not worth keeping: the boxes empty so the member
        // types the whole code again instead of backspacing every digit.
        _input.clear();
      });
      // Back in the first box, so the member can type the code again at once.
      _inputFocus.requestFocus();
      AzamanHaptics.selection();
      if (refusal.code == 'PIN_NOT_CONFIGURED') {
        // The server says this account has no PIN. Ask again rather than keep
        // showing a challenge that cannot succeed, and point at setup.
        await _refreshCapabilities();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'That did not work. Try again.';
      });
    }
  }

  /// Re-reads the account's capabilities after the server contradicted our
  /// view of it. A failed read changes nothing: the refusal already on screen
  /// is still the truth, and no method is invented or removed on a guess.
  Future<void> _refreshCapabilities() async {
    AppUnlockCapabilities? fresh;
    try {
      fresh = await widget.gateway.capabilities();
    } catch (_) {
      fresh = null;
    }
    if (!mounted || fresh == null) return;
    setState(() {
      _caps = fresh!;
      if (_method != null && !_caps.canUse(_method!)) {
        _method = _caps.configured.isEmpty ? null : _caps.configured.first;
        _input.clear();
        _challenge = null;
      }
      if (!_caps.pinConfigured) {
        _error =
            'No Azaman PIN is set for this account yet. Add one in Security '
            'settings, then unlock with it.';
      }
    });
  }

  Future<void> _sendCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final challenge = await widget.gateway.sendSmsChallenge();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _challenge = challenge;
        // Whatever was typed before the text went out is not the code.
        _input.clear();
      });
      // The next thing the member does is type the code.
      _inputFocus.requestFocus();
    } on AppUnlockRefusal catch (refusal) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(refusal);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'We could not send a code. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final methods = _caps.configured;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        key: const ValueKey('money-unlock-sheet'),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                _createMode ? 'Create your PIN' : 'Unlock your money',
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _createMode
                  ? (_isDemo
                        ? 'Demo build: pick any four digits that are not '
                              'easy to guess.'
                        : 'Four digits that open your money on this phone. '
                              'Keep them to yourself.')
                  : (_isDemo
                        ? 'Demo build: the demo PIN is 1234.'
                        : 'Your cards stay where they are. Only the figures '
                              'open.'),
              style: AzText.caption.copyWith(color: colors.textTertiary),
            ),
            const SizedBox(height: 16),
            if (_createMode)
              ..._createBody(colors)
            else if (methods.isEmpty)
              Text(
                _emptyStateMessage(),
                key: const ValueKey('money-unlock-empty-state'),
                style: AzText.body.copyWith(color: colors.textSecondary),
              )
            else ...[
              if (methods.length > 1) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final method in methods)
                      _MethodChip(
                        label: _labelFor(method),
                        selected: method == _method,
                        onTap: () => setState(() {
                          _method = method;
                          _input.clear();
                          _challenge = null;
                          _error = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              if (_method == AppUnlockMethod.sms && _challenge != null)
                Text(
                  'Code sent to ${_challenge!.maskedPhone}',
                  key: const ValueKey('money-unlock-sms-sent'),
                  style: AzText.caption.copyWith(color: colors.textSecondary),
                ),
              const SizedBox(height: 6),
              // One box per digit, driven by the same controller as before.
              // The code is dots, except an authenticator code, which the
              // member reads off another app and may want to check.
              AzCodeBoxes(
                key: ValueKey('money-unlock-boxes-${_method?.name}'),
                fieldKey: const ValueKey('money-unlock-input'),
                controller: _input,
                focusNode: _inputFocus,
                length: _maxLengthFor(_method),
                autofocus: true,
                obscure: _method != AppUnlockMethod.totp,
                oneTimeCode:
                    _method == AppUnlockMethod.totp ||
                    _method == AppUnlockMethod.sms,
                hasError: _error != null,
                onSubmitted: (_) => _submit(),
                // The last digit sends the code: nobody should have to hunt
                // for an Unlock button after typing four digits. A text
                // message code is the exception until the code has been
                // asked for, because completing the boxes then would send a
                // text the member did not ask for.
                onCompleted: (_) {
                  if (_method == AppUnlockMethod.sms && _challenge == null) {
                    return;
                  }
                  _submit();
                },
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  _hintFor(_method ?? AppUnlockMethod.pin),
                  style: AzText.bodyS.copyWith(color: colors.textTertiary),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  key: const ValueKey('money-unlock-error'),
                  style: AzText.caption.copyWith(color: colors.danger),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('money-unlock-submit'),
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    _busy
                        ? 'Checking…'
                        : (_method == AppUnlockMethod.sms && _challenge == null
                              ? 'Send code'
                              : 'Unlock'),
                    style: AzText.label.copyWith(color: colors.onAccent),
                  ),
                ),
              ),
              if (_method == AppUnlockMethod.sms && _challenge != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('money-unlock-resend'),
                  onPressed: _busy ? null : _sendCode,
                  child: Text(
                    'Send a new code',
                    style: AzText.caption.copyWith(color: colors.textSecondary),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('money-unlock-cancel'),
              onPressed: () => Navigator.of(
                context,
              ).pop(const MoneyUnlockResult(MoneyUnlockOutcome.cancelled)),
              child: Text(
                'Not now',
                style: AzText.caption.copyWith(color: colors.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The two steps of creating a first PIN: choose it, then type it again.
  List<Widget> _createBody(AzamanColors colors) {
    final confirming = _confirming;
    return [
      Text(
        confirming ? 'Type your PIN again' : 'Choose 4 digits',
        key: const ValueKey('money-unlock-create-step'),
        style: AzText.label.copyWith(color: colors.textPrimary),
      ),
      const SizedBox(height: 8),
      // Dots, always: a new PIN is never painted on screen or spoken.
      AzCodeBoxes(
        key: ValueKey('money-unlock-create-boxes-$confirming'),
        fieldKey: const ValueKey('money-unlock-input'),
        controller: _input,
        focusNode: _inputFocus,
        length: 4,
        autofocus: true,
        obscure: true,
        enabled: !_busy,
        label: confirming ? 'new PIN, again to confirm' : 'new PIN',
        hasError: _error != null,
        onSubmitted: (_) => _advanceCreate(),
        onCompleted: (_) => _advanceCreate(),
      ),
      const SizedBox(height: 8),
      Center(
        child: Text(
          confirming
              ? 'The same four digits once more.'
              : 'Avoid patterns like 1234 or 0000.',
          style: AzText.bodyS.copyWith(color: colors.textTertiary),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            key: const ValueKey('money-unlock-error'),
            style: AzText.caption.copyWith(color: colors.danger),
          ),
        ),
      ],
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const ValueKey('money-unlock-submit'),
          onPressed: _busy ? null : _advanceCreate,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(
            _busy
                ? 'Saving…'
                : (confirming ? 'Save PIN and unlock' : 'Continue'),
            style: AzText.label.copyWith(color: colors.onAccent),
          ),
        ),
      ),
      if (confirming) ...[
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('money-unlock-start-over'),
          onPressed: _busy ? null : _startOver,
          child: Text(
            'Start over',
            style: AzText.caption.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    ];
  }

  String _emptyStateMessage() {
    if (_caps.smsUnavailableReason == 'PHONE_UNVERIFIED') {
      return 'This device has no screen lock, and your account has no unlock '
          'method yet. Add a PIN in Security settings, then unlock.';
    }
    return 'No unlock method is set up for this account yet. Add an Azaman PIN '
        'in Security settings, then try again.';
  }
}

class _MethodChip extends StatelessWidget {
  const _MethodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ProviderScope.containerOf(
      context,
    ).read(themeProvider).colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.accent : colors.softSurface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? colors.accent : colors.border),
        ),
        child: Text(
          label,
          style: AzText.caption.copyWith(
            color: selected ? colors.onAccent : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}
