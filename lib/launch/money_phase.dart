// =============================================================================
// AZAMAN — THE MONEY PHASE
//
// How Azaman takes part in money, one answer from the server for the app and
// the portals (GET /api/config/launch-edition, `moneyPhase`):
//
//   1 records   customers pay a business directly and Azaman keeps the record
//   2 provider  a payment provider takes the payment inside Azaman
//   3 holds     Azaman holds money: wallet, held payments, savings, Susu
//
// The launch edition (launch_edition.dart) says which features are SHOWN. This
// says how a payment is made. Turning the edition off does not open a payment:
// it would only show buttons the server refuses.
//
// No answer, an old answer without the field, or anything odd is phase 1. The
// last good answer is kept on the phone with the launch edition. The phase
// never allows anything by itself: the server decides again on every request.
// =============================================================================

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/launch/launch_edition.dart';

enum MoneyPhase {
  records,
  provider,
  holds;

  static MoneyPhase fromWire(Object? value) => switch (value) {
    2 => provider,
    3 => holds,
    _ => records,
  };

  int get wire => index + 1;

  /// Whether a payment can come out of a balance kept in Azaman.
  bool get holdsMoney => this == holds;

  /// Mirror of [moneyPhaseProvider] for the router, which lives outside
  /// Riverpod. The app root keeps it in step.
  static MoneyPhase current = records;
}

/// The phase the server gave. Written by the sync in launch_edition_sync.dart.
final moneyPhaseProvider = StateProvider<MoneyPhase>(
  (ref) => MoneyPhase.records,
);

/// Nothing is paid from an Azaman balance: bills are paid to the business
/// itself, rooms and seats are asked for without a payment. Until money is
/// held this is so in every released app, whatever the launch edition says. A
/// test build with the edition off still shows the pages that wait.
final payDirectOnlyProvider = Provider<bool>(
  (ref) =>
      !ref.watch(moneyPhaseProvider).holdsMoney &&
      (kReleaseMode || ref.watch(launchEditionProvider)),
);

/// Cedi is the only currency spoken: in every released app, in every phase.
final cediOnlyProvider = Provider<bool>(
  (ref) => kReleaseMode || ref.watch(launchEditionProvider),
);
