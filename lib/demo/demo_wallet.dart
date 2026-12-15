// =============================================================================
// AZAMAN — DEMO WALLET
//
// The demo account's money, kept for the session. The balance changes ONLY
// when the demo server answers a confirmed action (a send, a withdrawal, a
// deposit that has settled); a screen never edits it. Entries are added to the
// history the same moment, so the history and the balance always agree.
//
// Amounts are in the unit the real wire uses (the same unit the seeded
// `availableBalance` is in). The identity check state decides what the server
// refuses, the way the real one does.
// =============================================================================

import 'package:azaman/demo/demo_state.dart';

/// The identity-check state the demo server pretends the account is in.
enum DemoKyc {
  verified('VERIFIED', 'Verified', null),
  unverified('UNVERIFIED', 'Not started', 'KYC_REQUIRED'),
  pending('PENDING', 'Under review', 'KYC_PENDING'),
  rejected('REJECTED', 'Rejected', 'KYC_REJECTED');

  const DemoKyc(this.wire, this.label, this.refusalCode);

  /// The `kycStatus` the server reports.
  final String wire;
  final String label;

  /// The refusal code for money that leaves the app; null when allowed.
  final String? refusalCode;
}

/// An account that is not verified may still move small amounts between
/// friends; anything above this needs the identity check.
const double kDemoUnverifiedSendLimit = 50;

class DemoDeposit {
  DemoDeposit(this.reference, this.amountGhs, this.settleAt);

  final String reference;
  final double amountGhs;
  final DateTime settleAt;
  bool settled = false;
}

class DemoWallet {
  DemoWallet();

  /// The session's wallet.
  static DemoWallet get current {
    final bucket = DemoState.instance.bucket('wallet');
    return (bucket['wallet'] ??= DemoWallet()) as DemoWallet;
  }

  double balance = 12450.00;
  double escrow = 350.00;
  DemoKyc kyc = DemoKyc.verified;

  /// Newest first. Same shape the seeded history rows use.
  /// Set when the member submits the identity form: the check finishes then.
  DateTime? kycVerifyAt;
  Map<String, String>? kycDetails;

  final List<Map<String, dynamic>> entries = <Map<String, dynamic>>[];
  final List<DemoDeposit> deposits = <DemoDeposit>[];
  int _seq = 0;

  /// The USDC to cedi rate the seeded dashboard uses.
  static const double rate = 15.42;

  String nextId(String prefix) => '$prefix-demo-${++_seq}';

  /// Settles every deposit whose time has come. Called on every read, so a
  /// deposit lands on its own clock, not when a screen says so.
  void settleDue() {
    final now = DateTime.now();
    final due = kycVerifyAt;
    if (due != null && !now.isBefore(due)) {
      kycVerifyAt = null;
      kyc = DemoKyc.verified;
    }
    for (final d in deposits) {
      if (!d.settled && !now.isBefore(d.settleAt)) {
        d.settled = true;
        final usd = double.parse((d.amountGhs / rate).toStringAsFixed(2));
        balance += usd;
        entries.insert(0, {
          'id': nextId('dep'),
          'type': 'DEPOSIT',
          'amount': d.amountGhs,
          'currency': 'GHS',
          'status': 'COMPLETED',
          'createdAt': now.toUtc().toIso8601String(),
          'description': 'Mobile money deposit',
        });
      }
    }
  }

  void add(Map<String, dynamic> entry) => entries.insert(0, entry);
}
