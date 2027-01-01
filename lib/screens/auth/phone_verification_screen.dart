// =============================================================================
// AZAMAN — PHONE VERIFICATION (P8)
//
// The primary phone step after account creation. Two stages, one screen:
//
//   1. enter a number  → POST /security/phone/send-otp
//   2. enter the code  → POST /security/phone/verify-otp
//
// Three rules this screen keeps:
//
//   * It never says "we sent you a code" unless the backend actually sent one.
//     When the response carries `testOtp`, that IS the code — no SMS left the
//     building — so the screen shows a test-delivery banner with the code
//     instead of pointing at a phone that stayed silent.
//   * "Verified" appears only after the server's 200. There is no local flag,
//     no optimistic state, and going back does not un-verify.
//   * Verification is about the NUMBER the user controls. It is not proof that
//     a MoMo wallet belongs to them, and the copy never implies it is.
//
// Leaving without verifying is allowed and costs nothing: the phone is gated
// at the financial action that needs it, not used as a toll booth here.
// =============================================================================
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/widgets/momo_check.dart';
import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/contact_service.dart'
    show kDefaultDialCode, normalizeToE164;
import 'package:azaman/services/phone_verification_service.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';

class PhoneVerificationScreen extends ConsumerStatefulWidget {
  const PhoneVerificationScreen({
    super.key,
    this.service,
    this.opensBusiness = false,
    this.opensFriends = false,
  });

  /// The person said they came to sell, so opening a business comes next.
  final bool opensBusiness;

  /// They came to talk to friends, so the people they know come next.
  final bool opensFriends;

  /// Injectable for tests; defaults to the app singleton.
  final PhoneVerificationService? service;

  @override
  ConsumerState<PhoneVerificationScreen> createState() =>
      _PhoneVerificationScreenState();
}

enum _Stage { number, code, done }

class _PhoneVerificationScreenState
    extends ConsumerState<PhoneVerificationScreen> {
  late final _payments = ExternalPaymentsApi();
  final _numberController = TextEditingController();
  final _codeController = TextEditingController();
  final _codeFocus = FocusNode();
  final _deckKey = GlobalKey<EntryCardDeckState>();

  _Stage _stage = _Stage.number;
  bool _busy = false;
  String? _error;
  String? _info;
  String? _testCode;
  int _resendIn = 0;
  Timer? _ticker;

  PhoneVerificationService get _service =>
      widget.service ?? PhoneVerificationService.instance;

  @override
  void dispose() {
    _ticker?.cancel();
    _numberController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _ticker?.cancel();
    setState(() => _resendIn = 30);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _send() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
      _testCode = null;
    });

    final result = await _service.sendOtp(_numberController.text);
    if (!mounted) return;

    switch (result.status) {
      case OtpSendStatus.sent:
      case OtpSendStatus.testMode:
        // An older code no longer works once a new one is sent.
        _codeController.clear();
        setState(() {
          _busy = false;
          _stage = _Stage.code;
          _testCode = result.status == OtpSendStatus.testMode
              ? result.testCode
              : null;
          // The honest line depends on whether anything was actually sent.
          _info = result.status == OtpSendStatus.testMode
              ? 'Test delivery: no SMS was sent.'
              : [
                  'No text yet? Check your number, then try Resend code.',
                  if (result.supportRef case final code?)
                    'Support reference: $code',
                ].join('\n');
        });
        _startResendCooldown();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _codeFocus.requestFocus();
        });
        break;
      case OtpSendStatus.invalidNumber:
      case OtpSendStatus.throttled:
      case OtpSendStatus.failed:
        setState(() {
          _busy = false;
          _error = result.message;
        });
        break;
    }
  }

  Future<void> _verify() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    final result = await _service.verifyOtp(
      _numberController.text,
      _codeController.text,
    );
    if (!mounted) return;

    switch (result.status) {
      case OtpVerifyStatus.verified:
        ref.invalidate(contactDetailsProvider);
        setState(() {
          _busy = false;
          _stage = _Stage.done;
          _info = null;
          _error = null;
        });
        break;
      case OtpVerifyStatus.rejected:
        setState(() {
          _busy = false;
          _error = result.message ?? 'That code did not work.';
        });
        break;
      case OtpVerifyStatus.invalidNumber:
      case OtpVerifyStatus.failed:
        setState(() {
          _busy = false;
          // A network failure is not a wrong code; keep what they typed.
          _error = result.message;
        });
        break;
    }
  }

  void _back() {
    if (_stage == _Stage.code) {
      setState(() {
        _stage = _Stage.number;
        _error = null;
      });
    } else {
      _finish();
    }
  }

  void _finish() {
    if (context.canPop()) {
      context.pop(_stage == _Stage.done);
    } else {
      // Setup ends here: the card goes to its place on Home.
      if (!widget.opensBusiness && !widget.opensFriends) {
        _deckKey.currentState?.sendHome();
      }
      final router = GoRouter.of(context)..go(AzRoutes.shell);
      if (widget.opensBusiness) router.push(AzRoutes.businessRegister);
      if (widget.opensFriends) router.push(AzRoutes.contacts);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The back button and the deck share one band, so that the deck
              // stays above a small keyboard page without taking room from
              // the field.
              Stack(
                children: [
                  EntryCardDeck(key: _deckKey, choosing: false),
                  IconButton(
                    tooltip: 'Back',
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    icon: Icon(
                      HugeIconsStroke.arrowLeft01,
                      color: colors.textPrimary,
                    ),
                    onPressed: _back,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_stage == _Stage.done)
                Expanded(child: _verifiedBody(colors))
              else ...[
                // Only this part scrolls, so the button stays above the
                // keyboard on a small phone.
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _stage == _Stage.number
                              ? 'Add your phone number'
                              : 'Enter your code',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _stage == _Stage.number
                              ? 'We use it to secure your account and to reach you about '
                                    'money that is moving. People who have your number '
                                    'can find you by it, unless you turn that off in '
                                    'your Azaman ID.'
                              : _testCode != null
                              ? 'For ${_formatForDisplay(_numberController.text)}.'
                              : 'Enter the 6-digit code for '
                                    '${_formatForDisplay(_numberController.text)}.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 14,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 24),
                        if (_stage == _Stage.number)
                          _numberField(colors)
                        else
                          _codeField(colors),
                        if (_stage == _Stage.number)
                          MomoCheck(
                            controller: _numberController,
                            api: _payments,
                            enabled: !_busy,
                          ),
                        if (_testCode != null) ...[
                          const SizedBox(height: 16),
                          _testBanner(colors, _testCode!),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          _errorLine(colors, _error!),
                        ],
                        if (_info != null && _testCode == null) ...[
                          const SizedBox(height: 14),
                          Text(
                            _info!,
                            style: TextStyle(
                              color: colors.textTertiary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy
                        ? null
                        : (_stage == _Stage.number ? _send : _verify),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: _busy
                        ? const AzTurning()
                        : Text(
                            _stage == _Stage.number
                                ? 'Send code'
                                : 'Verify number',
                          ),
                  ),
                ),
                if (_stage == _Stage.code) ...[
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      onPressed: _busy || _resendIn > 0 ? null : _send,
                      child: Text(
                        _resendIn > 0
                            ? 'Resend code in ${_resendIn}s'
                            : 'Resend code',
                        style: TextStyle(
                          color: _resendIn > 0
                              ? colors.textTertiary
                              : colors.accent,
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : _finish,
                      child: Text(
                        'Do this later',
                        style: TextStyle(color: colors.textTertiary),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _numberField(AzamanColors colors) {
    final raw = _numberController.text.trim();
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    final explicit =
        raw.startsWith('+') ||
        digits.startsWith('00') ||
        (digits.length > 9 && digits.startsWith('233'));
    final normalized = normalizeToE164(raw);
    return TextField(
      onChanged: (_) => setState(() {}),
      autofillHints: const [AutofillHints.telephoneNumber],
      controller: _numberController,
      keyboardType: TextInputType.phone,
      autofocus: true,
      enabled: !_busy,
      style: TextStyle(color: colors.textPrimary, fontSize: 18),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9 +()\-]')),
        LengthLimitingTextInputFormatter(20),
      ],
      decoration: InputDecoration(
        prefixText: explicit ? null : '$kDefaultDialCode ',
        helperText: normalized == null
            ? null
            : 'Code goes to ${_formatForDisplay(raw)}',
        helperMaxLines: 2,
        prefixStyle: TextStyle(color: colors.textTertiary, fontSize: 18),
        hintText: '24 412 3456',
        hintStyle: TextStyle(color: colors.textTertiary),
        filled: true,
        fillColor: colors.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
      ),
      onSubmitted: (_) => _send(),
    );
  }

  Widget _codeField(AzamanColors colors) {
    return AzCodeBoxes(
      fieldKey: const ValueKey('phone-code-field'),
      controller: _codeController,
      focusNode: _codeFocus,
      length: 6,
      // The code just arrived by text and is checked against the number on
      // screen, so it is shown as digits rather than dots.
      obscure: false,
      oneTimeCode: true,
      enabled: !_busy,
      hasError: _error != null,
      onSubmitted: (_) => _verify(),
    );
  }

  Widget _testBanner(AzamanColors colors, String code) {
    return Container(
      key: const Key('phone-test-delivery-banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.testTube01, size: 16, color: colors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Test delivery: no SMS was sent',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Your code is $code',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorLine(AzamanColors colors, String message) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(HugeIconsStroke.alertCircle, size: 16, color: colors.danger),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(color: colors.danger, fontSize: 13, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _verifiedBody(AzamanColors colors) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(HugeIconsSolid.checkmarkBadge01, size: 56, color: colors.success),
        const SizedBox(height: 18),
        Text(
          'Number verified',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _formatForDisplay(_numberController.text),
          style: TextStyle(color: colors.textSecondary, fontSize: 15),
        ),
        const SizedBox(height: 8),
        Text(
          'This confirms the number, not who owns any wallet linked to it.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textTertiary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        const Spacer(),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _finish,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            child: const Text('Continue'),
          ),
        ),
      ],
    );
  }

  /// Show the number the way it will be stored, without leaking assumptions.
  String _formatForDisplay(String raw) {
    final normalized = normalizeToE164(raw);
    if (normalized == null) return raw.trim();
    if (!normalized.startsWith(kDefaultDialCode)) return normalized;
    final local = normalized.substring(kDefaultDialCode.length);
    return '$kDefaultDialCode $local';
  }
}
