// =============================================================================
// AZAMAN — DEMO: THE WALLET
//
// Sends, withdrawals and deposits against the session wallet, answering the way
// the real server does: an identity refusal (403 KYC_*), insufficient funds
// (400), or success. A balance read always reflects what was confirmed so far,
// never more.
// =============================================================================

import 'dart:convert';

import 'package:azaman/data/demo_interceptor.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_wallet.dart';

double _amount(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

DemoReply _refusal(DemoWallet w, String action) => DemoReply.error(
  403,
  switch (w.kyc) {
    DemoKyc.pending =>
      'Your identity check is under review. We will let you know as soon as it is done.',
    DemoKyc.rejected =>
      'We could not verify your identity. Please check your details and try again.',
    _ => 'Verify your identity to $action.',
  },
  code: w.kyc.refusalCode,
  extra: {'kycStatus': w.kyc.wire, 'requiredFor': action},
);

DemoReply _insufficient() => DemoReply.error(
  400,
  'Your balance is too low for this.',
  code: 'INSUFFICIENT_FUNDS',
);

/// The seeded answer to [call] with [patch] applied to its decoded body.
Map<String, dynamic>? _patched(
  DemoCall call,
  void Function(Map<String, dynamic> body) patch,
) {
  final res = DemoInterceptor.tryGet(call.endpoint);
  if (res == null) return null;
  final body = jsonDecode(res.body);
  if (body is! Map<String, dynamic>) return null;
  patch(body);
  return body;
}

DemoReply? moneyHandler(DemoCall call) {
  final w = DemoWallet.current;
  w.settleDue();
  final path = call.path;

  if (call.method == 'GET') {
    if (path.startsWith('/auth/me/')) {
      final b = _patched(call, (b) {
        final u = b['user'];
        if (u is Map<String, dynamic>) {
          u['availableBalance'] = w.balance;
          u['azmBalance'] = w.balance;
          u['escrowLockedBalance'] = w.escrow;
          u['kycStatus'] = w.kyc.wire;
        }
      });
      return b == null ? null : DemoReply.ok(b);
    }
    if (path == '/oracle/rates') {
      // The demo's one made-up cedi rate, fresh and canonical, so a cedi
      // transfer can be composed, reviewed and sent end to end.
      return DemoReply.ok({
        'liveRetailRate': DemoWallet.rate,
        'liveUsdToGhs': DemoWallet.rate,
        'pair': 'USDC/GHS',
        'settlementCurrency': 'USDC',
        'displayCurrency': 'GHS',
        'rateSource': 'DEMO',
        'isFresh': true,
        'lastSync': DateTime.now().toUtc().toIso8601String(),
        'lastExternalSync': DateTime.now().toUtc().toIso8601String(),
        'externalRateAgeSeconds': 5,
        'rateFreshnessMaxAgeSeconds': 600,
      });
    }
    if (path == '/users/dashboard') {
      return DemoReply.ok({
        'data': {
          'totalBalance': w.balance + w.escrow,
          'availableBalance': w.balance,
          'escrowLocked': w.escrow,
          'azmBalance': w.balance,
          'yellowCardRate': DemoWallet.rate,
          'ghsEquivalent': double.parse(
            (w.balance * DemoWallet.rate).toStringAsFixed(2),
          ),
        },
      });
    }
    if (path == '/kyc/status') {
      final d = w.kycDetails;
      final started = d != null && w.kyc != DemoKyc.unverified;
      return DemoReply.ok({
        'data': {'status': w.kyc.wire},
        'kyc': {
          'status': w.kyc.wire,
          'canReinitialize':
              w.kyc == DemoKyc.rejected || w.kyc == DemoKyc.unverified,
          if (started) 'legalName': d['legalName'],
          if (started) 'idType': d['idType'],
          if (started) 'idNumber': d['idNumber'],
          if (w.kyc == DemoKyc.rejected)
            'reason': 'The ID number did not match the name you gave.',
        },
      });
    }
    if (path == '/wallet/history') {
      final b = _patched(call, (b) {
        b['history'] = [...w.entries, ...(b['history'] as List)];
      });
      return b == null ? null : DemoReply.ok(b);
    }
    if (path == '/finance/transactions') {
      final b = _patched(call, (b) {
        b['data'] = [...w.entries, ...(b['data'] as List)];
      });
      return b == null ? null : DemoReply.ok(b);
    }
    return null;
  }

  if (call.method != 'POST') return null;

  if (path == '/kyc/initialize') {
    final first = '${call.body['firstName'] ?? ''}'.trim();
    final last = '${call.body['lastName'] ?? ''}'.trim();
    final number = '${call.body['idNumber'] ?? ''}'.trim();
    if (first.isEmpty || last.isEmpty || number.length < 5) {
      return DemoReply.error(
        400,
        'Check the name and ID number and try again.',
        code: 'INVALID_KYC_DETAILS',
      );
    }
    if (w.kyc == DemoKyc.verified || w.kyc == DemoKyc.pending) {
      return DemoReply.error(
        409,
        w.kyc == DemoKyc.verified
            ? 'You are already verified.'
            : 'Your check is already under way.',
        code: 'KYC_ALREADY_STARTED',
      );
    }
    w.kyc = DemoKyc.pending;
    w.kycVerifyAt = DateTime.now().add(const Duration(seconds: 12));
    w.kycDetails = {
      'legalName': '$first $last',
      'idType': '${call.body['idType']}',
      'idNumber':
          '${'*' * (number.length - 3).clamp(0, 20)}${number.substring(number.length - 3)}',
    };
    return DemoReply.ok({
      'success': true,
      'message': 'We received your details and are checking them now.',
    });
  }

  if (path == '/friends/transfer/send') {
    final amount = _amount(call.body['amount']);
    if (amount <= 0) {
      return DemoReply.error(400, 'Enter an amount.', code: 'INVALID_AMOUNT');
    }
    if (w.kyc != DemoKyc.verified && amount > kDemoUnverifiedSendLimit) {
      return _refusal(w, 'send more');
    }
    if (amount > w.balance) return _insufficient();
    final friendshipId = '${call.body['friendshipId']}';
    final friend = DemoSeedData.friends().firstWhere(
      (f) => '${f['friendshipId']}' == friendshipId,
      orElse: () => const {
        'friend': {'username': 'your friend'},
      },
    );
    final name = (friend['friend'] as Map)['username'];
    w.balance = double.parse((w.balance - amount).toStringAsFixed(2));
    final id = w.nextId('tx');
    w.add({
      'id': id,
      'type': 'PEER_TRANSFER',
      'amount': amount,
      'currency': 'USDC',
      'status': 'COMPLETED',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'description': 'Sent to $name',
    });
    return DemoReply.ok({
      'success': true,
      'transfer': {
        'id': id,
        'amount': amount,
        'feeUsdc': 0,
        'status': 'COMPLETED',
      },
    });
  }

  if (path == '/withdraw/fiat' || path == '/wallet/withdraw') {
    if (w.kyc != DemoKyc.verified) return _refusal(w, 'withdraw');
    final amount = _amount(call.body['amount'] ?? call.body['amountUsdc']);
    if (amount <= 0) {
      return DemoReply.error(400, 'Enter an amount.', code: 'INVALID_AMOUNT');
    }
    if (amount > w.balance) return _insufficient();
    w.balance = double.parse((w.balance - amount).toStringAsFixed(2));
    final id = w.nextId('wd');
    w.add({
      'id': id,
      'type': 'WITHDRAWAL',
      'amount': amount,
      'currency': 'USDC',
      'status': 'PENDING',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'description': 'Withdrawal',
    });
    return DemoReply(202, {
      'success': true,
      'data': {'id': id, 'status': 'PENDING', 'amount': amount},
    });
  }

  if (path == '/deposit/fiat/initiate/moolre') {
    final ghs = _amount(call.body['amountGhs']);
    if (ghs <= 0) {
      return DemoReply.error(400, 'Enter an amount.', code: 'INVALID_AMOUNT');
    }
    final ref = w.nextId('DEP').toUpperCase();
    w.deposits.add(
      DemoDeposit(ref, ghs, DateTime.now().add(const Duration(seconds: 2))),
    );
    return DemoReply.ok({
      'success': true,
      'data': {
        'reference': ref,
        'amountGhs': ghs,
        'instructions':
            'Approve the mobile money prompt on your phone to complete the deposit.',
        'requiresOtp': false,
      },
    });
  }

  return null;
}
