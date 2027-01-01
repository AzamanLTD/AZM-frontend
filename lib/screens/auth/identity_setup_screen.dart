import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/contact_service.dart' show normalizeToE164;
import 'package:azaman/services/phone_verification_service.dart';
import 'package:azaman/utils/new_handle_rules.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/momo_check.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Accept a single mobile number only. A pasted international prefix wins
/// over the Ghana default. Never silently drop an extension or second number.
String? setupNumber(String raw) {
  final value = raw.trim();
  if (!RegExp(r'^\+?[0-9 ()-]+$').hasMatch(value)) return null;
  final digits = value.replaceAll(RegExp('[^0-9]'), '');
  if (!value.startsWith('+') &&
      !digits.startsWith('00') &&
      !RegExp(r'^(?:0|233)?[25]\d{8}$').hasMatch(digits)) {
    return null;
  }
  final number = normalizeToE164(value);
  if (number != null &&
      number.startsWith('+233') &&
      !RegExp(r'^\+233[25]\d{8}$').hasMatch(number)) {
    return null;
  }
  return number;
}

class IdentitySetupScreen extends ConsumerStatefulWidget {
  const IdentitySetupScreen({
    super.key,
    required this.handleChosen,
    required this.phoneVerified,
    this.service,
  });

  final bool handleChosen;
  final bool phoneVerified;
  final PhoneVerificationService? service;

  @override
  ConsumerState<IdentitySetupScreen> createState() => _IdentitySetupState();
}

class _IdentitySetupState extends ConsumerState<IdentitySetupScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _focus = FocusNode();
  late final _payments = ExternalPaymentsApi(
    client: ref.read(apiClientProvider),
  );
  late final String? _owner;
  late bool _claimed = widget.handleChosen;
  late bool _verified = widget.phoneVerified;
  String? _target;
  String? _error;
  String? _delivery;
  bool _busy = false;
  Timer? _timer;
  int _remaining = 0;

  PhoneVerificationService get _service =>
      widget.service ?? PhoneVerificationService.instance;

  @override
  void initState() {
    super.initState();
    _owner = ref.read(authProvider).user?.id;
  }

  bool get _current =>
      mounted && _owner != null && ref.read(authProvider).user?.id == _owner;

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _change() {
    if (_busy) return;
    _timer?.cancel();
    _code.clear();
    setState(() {
      _target = _delivery = _error = null;
      _remaining = 0;
    });
  }

  Future<void> _submit({bool resend = false}) async {
    if (!_current || _busy || (resend && _remaining > 0)) return;
    final handle = NewHandleRules.normalise(_name.text);
    final number = _target ?? setupNumber(_phone.text);
    final problem = _claimed ? null : NewHandleRules.problem(handle);
    if (problem != null || (!_verified && number == null)) {
      setState(
        () => _error =
            problem ??
            'Check your mobile number. Include + for another country.',
      );
      return;
    }
    if (_target != null &&
        !resend &&
        !RegExp(r'^\d{6}$').hasMatch(_code.text)) {
      setState(() => _error = 'Enter all 6 digits of the code.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      if (!_claimed) {
        final response = await api.put('/users/handle', {'handle': handle});
        if (!_current) return;
        final result = jsonDecode(response.body);
        if (response.statusCode != 200 ||
            result is! Map ||
            result['success'] != true ||
            result['username'] != handle) {
          _error = 'We could not confirm the username. Try again.';
          return;
        }
        _name.text = handle;
        _claimed = true;
        await PendingIdentity.remember(_owner!, {
          'handleChosen': true,
          'phoneVerified': _verified,
        });
        if (!_current) return;
      }
      if (!_verified && (_target == null || resend)) {
        final sent = await _service.sendOtp(number!);
        if (!_current) return;
        if (sent.status != OtpSendStatus.sent &&
            sent.status != OtpSendStatus.testMode) {
          _error = sent.message ?? 'Could not send a code. Try again.';
          return;
        }
        _code.clear();
        _target = number;
        _delivery = sent.status == OtpSendStatus.testMode
            ? 'Test delivery only. No SMS was sent. Code: ${sent.testCode ?? "unavailable"}'
            : sent.supportRef == null
            ? null
            : 'Support reference: ${sent.supportRef}';
        _remaining = 30;
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (tick) {
          if (!mounted) {
            tick.cancel();
            return;
          }
          setState(() => _remaining--);
          if (_remaining == 0) tick.cancel();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_current && _target != null) _focus.requestFocus();
        });
        return;
      }
      if (!_verified) {
        final verified = await _service.verifyOtp(_target!, _code.text);
        if (!_current) return;
        if (verified.status != OtpVerifyStatus.verified ||
            verified.phoneNumber != _target) {
          _error = verified.message ?? 'We could not verify that number.';
          return;
        }
        _timer?.cancel();
        _code.clear();
        _target = _delivery = null;
        _verified = true;
        await PendingIdentity.remember(_owner!, {
          'handleChosen': true,
          'phoneVerified': true,
        });
        if (!_current) return;
        ref.invalidate(contactDetailsProvider);
      }
      // A confirmed phone must survive a failed completion request. Retry
      // completion only, without claiming the name or sending another SMS.
      final done = await api.post('/users/onboarding/complete', {
        'primaryUseCase': null,
      });
      if (!_current) return;
      final body = jsonDecode(done.body);
      if (done.statusCode != 200 ||
          body is! Map ||
          body['success'] != true ||
          body['data'] is! Map ||
          body['data']['completed'] != true) {
        _error = 'Setup was not confirmed. Tap Continue to try again.';
        return;
      }
      await PendingIdentity.clear(_owner!);
      if (!_current) return;
      await ref.read(authProvider).fetchUserDetails();
      if (!_current) return;
      await keepEntryCard(ref);
      if (mounted && _current) context.go(AzRoutes.shell);
    } catch (error) {
      if (_current) _error = plainError(error);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _switchAccount() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(authProvider).logout();
      if (mounted && ref.read(authProvider).user == null) {
        context.go(AzRoutes.login);
      }
    } catch (_) {
      if (_current) _error = 'Could not sign out. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final member = ref.watch(authProvider).user;
    if (member == null || member.id != _owner) return const SizedBox.shrink();
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final ink = tone.lowerInk;
    final upper = tone.upper.textPrimary;
    final code = _target != null;
    final muted = tone.lower.textSecondary;
    final ready = _claimed && _verified;
    final number = setupNumber(_phone.text);
    final prefix = _phone.text.trimLeft();
    final explicitPrefix =
        prefix.startsWith('+') ||
        prefix.startsWith('0') ||
        prefix.startsWith('233');
    InputDecoration field(String hint, String text) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: muted),
      prefixIcon: text.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 14, right: 4),
              child: Center(
                widthFactor: 1,
                child: Text(text, style: TextStyle(color: ink, fontSize: 16)),
              ),
            ),
      prefixIconConstraints: const BoxConstraints(minHeight: 48),
      filled: true,
      fillColor: tone.lowerCard,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
    );
    final action = TextButton.styleFrom(
      foregroundColor: ink,
      disabledForegroundColor: ink.withValues(alpha: .72),
      minimumSize: const Size(48, 48),
    );
    final label = TextStyle(
      color: ink,
      fontWeight: FontWeight.w600,
      fontSize: 16,
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && code) _change();
      },
      child: Scaffold(
        backgroundColor: tone.lowerFill,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            ColoredBox(
              color: tone.upperFill,
              child: SafeArea(
                bottom: false,
                minimum: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        AzLogoMark(
                          outlineColor: upper,
                          fillColor: upper,
                          size: const Size.square(40),
                          fill1: 1,
                          fill2: 1,
                          fill3: 1,
                        ),
                        Flexible(
                          child: Text(
                            code || ready ? 'Step 2 of 2' : 'Step 1 of 2',
                            style: TextStyle(
                              color: upper,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text(
                      code
                          ? 'Check your texts'
                          : ready
                          ? 'Phone verified'
                          : _claimed
                          ? 'Verify your phone'
                          : 'Join Azaman',
                      style: TextStyle(
                        fontFamily: 'DMSerifDisplay',
                        fontSize: 38,
                        height: 1.1,
                        color: upper,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      code
                          ? 'Enter the code sent to $_target'
                          : ready
                          ? 'Continue to finish setting up your account.'
                          : _claimed
                          ? 'Enter your mobile number to finish setting up your account.'
                          : 'Choose a username so friends can find you without your email.',
                      style: TextStyle(color: upper, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
            toneBlend(tone, anchor: true),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (code) ...[
                    Text('6-digit code', style: label),
                    const SizedBox(height: 16),
                    CodeBoxTones(
                      ink: ink,
                      fill: tone.lowerCard,
                      child: AzCodeBoxes(
                        fieldKey: const ValueKey('phone-code-field'),
                        controller: _code,
                        focusNode: _focus,
                        length: 6,
                        obscure: false,
                        oneTimeCode: true,
                        enabled: !_busy,
                        hasError: _error != null,
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    if (_delivery != null) Text(_delivery!),
                    TextButton(
                      style: action,
                      onPressed: _busy || _remaining > 0
                          ? null
                          : () => _submit(resend: true),
                      child: Text(
                        _remaining > 0
                            ? 'Resend code in ${_remaining}s'
                            : 'Resend code',
                      ),
                    ),
                    TextButton(
                      style: action,
                      onPressed: _busy ? null : _change,
                      child: const Text('Change phone number'),
                    ),
                  ] else if (!ready) ...[
                    Text('Username', style: label),
                    const SizedBox(height: 8),
                    if (!_claimed) ...[
                      TextField(
                        key: const ValueKey('username-field'),
                        controller: _name,
                        enabled: !_busy,
                        autocorrect: false,
                        textCapitalization: TextCapitalization.none,
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        enableSuggestions: false,
                        textInputAction: _verified
                            ? TextInputAction.done
                            : TextInputAction.next,
                        onSubmitted: _verified ? (_) => _submit() : null,
                        style: TextStyle(color: ink),
                        decoration: field('username', '@ '),
                      ),
                      const SizedBox(height: 8),
                      Text(NewHandleRules.help, style: TextStyle(color: muted)),
                    ] else
                      Text(
                        _name.text.isEmpty
                            ? '@${member.username}'
                            : '@${_name.text}',
                        style: label,
                      ),
                    const SizedBox(height: 20),
                    if (!_verified) ...[
                      Text('Phone number', style: label),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('identity-phone'),
                        controller: _phone,
                        enabled: !_busy,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        onChanged: (_) => setState(() => _error = null),
                        onSubmitted: (_) => _submit(),
                        decoration: field(
                          '24 000 0000',
                          explicitPrefix ? '' : '+233  ',
                        ),
                        style: TextStyle(color: ink),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        number == null
                            ? 'Use + for another country.'
                            : 'We’ll text a code to $number.',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Choose whether contacts can find you by phone in Azaman ID.',
                        style: TextStyle(color: muted),
                      ),
                      MomoCheck(
                        controller: _phone,
                        api: _payments,
                        enabled: !_busy,
                      ),
                    ],
                  ],
                  if (_error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: TextStyle(color: tone.lower.danger),
                      ),
                    ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : () => _submit(),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      backgroundColor: ink,
                      foregroundColor: tone.lowerFill,
                    ),
                    child: Text(
                      _busy
                          ? 'Please wait'
                          : code
                          ? 'Verify and continue'
                          : _verified
                          ? 'Continue'
                          : 'Send code',
                    ),
                  ),
                  TextButton(
                    style: action,
                    onPressed: _busy
                        ? null
                        : () => context.push(AzRoutes.support),
                    child: const Text('Get help'),
                  ),
                  TextButton(
                    style: action,
                    onPressed: _busy ? null : _switchAccount,
                    child: const Text('Use a different account'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
