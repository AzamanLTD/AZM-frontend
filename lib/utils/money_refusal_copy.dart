// lib/utils/money_refusal_copy.dart
// =============================================================================
// One wording for a money action the server did not carry out.
//
// Vault, escrow, transit and vendor trade all ask this file what to tell the
// person. It knows three things, in this order:
//
//   1. A stop in the second-factor step. The wording is the gate's own
//      ([secondFactorStopText] / [secondFactorCodeText]); this file never
//      rewords it, so the two can never disagree.
//   2. A refusal code whose meaning the server proves. Each one below names
//      where the server sends it and why that settles what happened to the
//      money.
//   3. Anything else: [moneyOutFailureText], which shows a definite refusal
//      in the server's own words and never calls an open outcome a failure.
//
// Three rules, each held by a test:
//   * a refusal that happened before money moved says that nothing moved;
//   * an outcome the app cannot see is never told as a failure;
//   * an earlier attempt that did go through is never hidden behind "this
//     one was refused".
// =============================================================================

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';

/// What the person may safely believe about their money after a refusal.
enum RefusalCertainty {
  /// This request was refused before any money moved.
  refusedBeforeMoney,

  /// This request was refused, but an earlier one with the same safety key
  /// already went through. Money HAS moved, for that earlier request.
  earlierAttemptCompleted,

  /// An earlier request with the same safety key is still being worked on.
  /// This one was not run again; the earlier one may still go through.
  stillProcessing,
}

/// A refusal as the person reads it.
class RefusalCopy {
  const RefusalCopy(this.message, this.certainty);

  /// The whole text a screen shows, next step included.
  final String message;
  final RefusalCertainty certainty;

  /// True only when nothing moved for this request, so starting it again
  /// cannot double anything. Every other case asks the person to check their
  /// history first.
  bool get nothingMoved => certainty == RefusalCertainty.refusedBeforeMoney;
}

/// The proven wording for the server's refusal [code], or null when this app
/// cannot prove what the code means for the money. [action] names what was
/// attempted, in a few lower-case words ("vault deposit", "release").
RefusalCopy? refusalCopyForCode(String? code, {required String action}) {
  final secondFactor = secondFactorCodeText(code);
  if (secondFactor != null) {
    // require2FA and the step-up check run before the idempotency claim and
    // before the handler, on every money route.
    return RefusalCopy(secondFactor, RefusalCertainty.refusedBeforeMoney);
  }
  switch (code) {
    // middleware/idempotency.js: sent only when a request with this key has
    // COMMITTED and the new request's details differ from it.
    case 'IDEMPOTENCY_PAYLOAD_CONFLICT':
      return RefusalCopy(
        'An earlier $action with the same safety key already went through, '
        'and these details differ from it, so this one was not started. '
        'Check your history for the earlier $action before trying again.',
        RefusalCertainty.earlierAttemptCompleted,
      );

    // middleware/idempotency.js: a claim with this key is IN_PROGRESS (or its
    // owner stopped after claiming). This request was not run again.
    case 'IDEMPOTENCY_IN_PROGRESS':
      return RefusalCopy(
        'This $action is still being processed, so it was not run a second '
        'time. Check your history for the result before starting a new one.',
        RefusalCertainty.stillProcessing,
      );

    // middleware/idempotency.js: the claim could not be made or read, so the
    // request stopped before the handler ("The request was NOT executed").
    case 'IDEMPOTENCY_UNAVAILABLE':
      return RefusalCopy(
        'We could not start this $action just now, so nothing moved. Please '
        'try again shortly.',
        RefusalCertainty.refusedBeforeMoney,
      );

    // middleware/idempotency.js: refused before any claim is made.
    case 'IDEMPOTENCY_KEY_REQUIRED':
      return RefusalCopy(
        'This $action could not be started because the app did not attach its '
        'safety key, so nothing moved. Please update the app and try again.',
        RefusalCertainty.refusedBeforeMoney,
      );

    // Each is thrown by a conditional debit inside the money transaction,
    // which then rolls back whole (escrowService, sharedVaultController,
    // savingsController, bookingEscrowService, conversationMoneyService,
    // nativeGhsWithdrawalService).
    case 'INSUFFICIENT_BALANCE':
    case 'INSUFFICIENT_FUNDS':
      return RefusalCopy(
        'Your balance does not cover this $action, so nothing moved. Add '
        'money, then try again.',
        RefusalCertainty.refusedBeforeMoney,
      );
    case 'USDC_INSUFFICIENT_BALANCE':
      return RefusalCopy(
        'Your USDC balance does not cover this $action, so nothing was '
        'converted or moved. Add USDC, then try again.',
        RefusalCertainty.refusedBeforeMoney,
      );

    // nativeGhsWithdrawalService: checked before the transaction and before
    // the quote is used.
    case 'NATIVE_GHS_SHORTFALL_BACKING_UNAVAILABLE':
      return RefusalCopy(
        'This $action needs cedis that cannot be funded right now, so nothing '
        'was converted and nothing moved. Use your existing GHS balance or '
        'try a smaller amount.',
        RefusalCertainty.refusedBeforeMoney,
      );
    case 'NATIVE_GHS_QUOTE_INTENT_CHANGED':
      return RefusalCopy(
        'The rate moved before this $action could finish, so the quoted '
        'amount no longer applies and nothing moved. Get a new quote and '
        'check the amount before continuing.',
        RefusalCertainty.refusedBeforeMoney,
      );
    case 'NATIVE_GHS_QUOTE_INTENT_MISMATCH':
    case 'NATIVE_GHS_QUOTE_INVALID':
      return RefusalCopy(
        'That quote is no longer valid for this $action, so nothing moved. '
        'Get a new quote and check the amount before continuing.',
        RefusalCertainty.refusedBeforeMoney,
      );
  }
  return null;
}

/// The proven wording for a thrown [error], or null when it carries no code
/// this app can prove. A second-factor stop is always proven: it happens
/// before the request is sent again.
RefusalCopy? refusalCopyFor(Object error, {required String action}) {
  if (error is SecondFactorStop) {
    return RefusalCopy(error.message, RefusalCertainty.refusedBeforeMoney);
  }
  if (error is ApiException) {
    return refusalCopyForCode(error.code, action: action);
  }
  return null;
}

/// The one sentence a money screen shows when [action] did not go through.
///
/// A proven refusal gets its wording above. Anything else goes to
/// [moneyOutFailureText]: a definite refusal in the server's own words, and
/// an open outcome (no answer, a 5xx, a rate limit) as unconfirmed, never as a
/// failure. [sameKeyRetry] is true when the screen's safety key is still armed
/// for this action, so trying again replays rather than repeats it.
String moneyRefusalText(
  Object error, {
  required String action,
  bool sameKeyRetry = true,
}) {
  final proven = refusalCopyFor(error, action: action);
  if (proven != null) return proven.message;
  return moneyOutFailureText(error, action: action, sameKeyRetry: sameKeyRetry);
}
