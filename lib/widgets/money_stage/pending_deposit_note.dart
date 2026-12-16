// =============================================================================
// AZAMAN — PENDING DEPOSIT NOTE
//
// A deposit that has been submitted to the payment provider but not yet
// settled by the ledger is not in the balance, and it must never look like it
// is gone. This one quiet line is shown beside every balance the wallet
// screens display (Add money, Withdraw, Convert) for as long as the member
// has a stored submitted deposit. It reads the same continuation record the
// notification centre uses, so it survives leaving the bank or MoMo view,
// closing the screen and restarting the app.
//
// It states only what is known: how many deposits are pending and that they
// are not in the balance yet. It never invents an amount (the continuation
// holds a reference, not a figure).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/deposit_continuations.dart';
import 'package:azaman/theme/az_text.dart';

class PendingDepositNote extends ConsumerWidget {
  const PendingDepositNote({super.key, required this.color, this.center = true});

  final Color color;
  final bool center;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      depositContinuationsProvider.select((s) => s.continuations.length),
    );
    if (count == 0) return const SizedBox.shrink();
    final text = count == 1
        ? '1 deposit pending · not in your balance yet'
        : '$count deposits pending · not in your balance yet';
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          text,
          key: const ValueKey('pending-deposit-note'),
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: AzText.bodyS.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
