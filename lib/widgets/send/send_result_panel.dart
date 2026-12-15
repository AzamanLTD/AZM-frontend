// =============================================================================
// AZAMAN — SEND RESULT PANEL (unified Send, 2026-10-20)
//
// Rendered ONLY after the canonical service confirmed the transfer with a
// 2xx. An ambiguous outcome never reaches this panel — it stays on the
// review stage with the honest unknown-state banner instead. No failure
// state is ever painted as a success.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/at_handle.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/seal/az_seal.dart';

class SendResultPanel extends StatelessWidget {
  const SendResultPanel({
    super.key,
    required this.colors,
    required this.amountText,
    required this.recipientName,
    required this.recipientUsername,
    required this.onDone,
    this.secondaryAmountText,
    this.sealAccent,
    this.secondaryAmountLabel = 'Transferred as',
    this.title = 'Sent',
    this.detailText,
    this.footnoteText,
    this.isRequest = false,
  });

  /// "Sent" for a transfer; "Requested" for Request, Split and Pay for me.
  final String title;

  /// Replaces the "to Name (@handle)" line (e.g. "from 3 friends").
  final String? detailText;

  /// Replaces the chat note. A request shows only the text it is given.
  final String? footnoteText;

  /// A request moved no money: the wire line and the chat note are hidden.
  final bool isRequest;

  final AzamanColors colors;

  /// The Seal's colour (the app's brand variant); the stage ink when null.
  final Color? sealAccent;

  /// The PRIMARY amount in the denomination the user entered — GHS-first
  /// when the composition was in cedis (the Ghana-first default).
  final String amountText;

  /// The USDC actually transferred on the wire, when the entry unit was
  /// GHS — rendered SECOND and explicitly labelled, never presented as
  /// proof of GHS settlement (a USDC rail moved USDC).
  final String? secondaryAmountText;
  final String secondaryAmountLabel;

  final String recipientName;

  /// RAW canonical username (unprefixed) — the panel formats the glyph
  /// itself via [AtHandle] so it can never double it.
  final String recipientUsername;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    // One formatter, at most one '@': '@@ama' can never render again.
    final handle = AtHandle.format(recipientUsername);
    final travel = AzMotion.of(context).travel;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    // Rise: the amount lifts 18px into place and fades in a beat after the
    // check lands. Still under reduced motion.
    Widget rise(Widget child, {int delayMs = 0}) {
      if (!travel) return child;
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 520 + delayMs),
        curve: Interval(delayMs / (520 + delayMs), 1, curve: Curves.easeOutCubic),
        builder: (context, t, c) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: c),
        ),
        child: child,
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 12 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // The Seal: drawn only here, and this panel is rendered
                    // only after the server confirmed the transfer.
                    SizedBox(
                      key: const ValueKey('send-success-icon'),
                      child: AzSeal(
                        state: AzSealState.confirmed,
                        accent: sealAccent ?? colors.accent,
                        size: 120,
                        animate: travel,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      key: const ValueKey('send-success-title'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // The money leads: the amount, large and centred.
                    rise(
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          amountText,
                          key: const ValueKey('send-success-amount'),
                          style: AzText.money(colors.textPrimary, size: 52, weight: FontWeight.w600, tracking: -1.6),
                        ),
                      ),
                      delayMs: 140,
                    ),
                    const SizedBox(height: 10),
                    rise(
                      Text(
                        detailText ??
                            (handle.isEmpty
                                ? 'to $recipientName'
                                : 'to $recipientName ($handle)'),
                        key: const ValueKey('send-success-detail'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      delayMs: 220,
                    ),
                    if (secondaryAmountText != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '$secondaryAmountLabel $secondaryAmountText'.trim(),
                        key: const ValueKey('send-success-wire-amount'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                      ),
                    ],
                    if (footnoteText != null || !isRequest) ...[
                      const SizedBox(height: 6),
                      Text(
                        footnoteText ??
                            'The transfer appears in your conversation with '
                                '${handle.isEmpty ? recipientName : handle}.',
                        key: const ValueKey('send-success-chat-note'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.textTertiary, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          ScaleTap(
            onTap: () {
              AzamanHaptics.nav();
              onDone();
            },
            child: Container(
              key: const ValueKey('send-success-done'),
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Done',
                style: TextStyle(
                  color: colors.onAccent,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
