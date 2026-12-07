// One wording for a money action the server did not carry out: what each
// proven code says, that the gate's second-factor wording is reused rather
// than reworded, and that nothing unproven is ever told as a failure.

import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/escrow_models.dart';
import 'package:azaman/providers/escrow_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/escrow_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/money_refusal_copy.dart';

ApiException _api(int status, String? code, [String message = 'Refused.']) =>
    ApiException(message: message, statusCode: status, code: code);

const _secondFactorCodes = [
  SecondFactorCodes.passwordRequired,
  SecondFactorCodes.authenticatorRequired,
  SecondFactorCodes.totpReplayed,
  SecondFactorCodes.totpUnavailable,
  SecondFactorCodes.stepUpRejected,
  SecondFactorCodes.stepUpUnavailable,
  SecondFactorCodes.stepUpActionInvalid,
];

const _beforeMoneyCodes = [
  'IDEMPOTENCY_UNAVAILABLE',
  'IDEMPOTENCY_KEY_REQUIRED',
  'INSUFFICIENT_BALANCE',
  'INSUFFICIENT_FUNDS',
  'USDC_INSUFFICIENT_BALANCE',
  'NATIVE_GHS_SHORTFALL_BACKING_UNAVAILABLE',
  'NATIVE_GHS_QUOTE_INTENT_CHANGED',
  'NATIVE_GHS_QUOTE_INTENT_MISMATCH',
  'NATIVE_GHS_QUOTE_INVALID',
];

class _ThrowingEscrowService extends EscrowService {
  _ThrowingEscrowService(this.error);
  final Object error;

  @override
  Future<SmartEscrow?> getEscrowForTicket(String ticketId) async =>
      SmartEscrow.fromJson(_escrowJson);

  @override
  Future<SmartEscrow> fundEscrow(String escrowId) async => throw error;
}

void main() {
  group('second-factor codes', () {
    for (final code in _secondFactorCodes) {
      test('$code reuses the gate wording and is before money', () {
        final copy = refusalCopyForCode(code, action: 'vault deposit');
        expect(copy, isNotNull);
        expect(copy!.message, secondFactorCodeText(code));
        expect(copy.certainty, RefusalCertainty.refusedBeforeMoney);
        expect(copy.nothingMoved, isTrue);
      });
    }

    test('a closed prompt is told in the gate\'s words', () {
      const stop = SecondFactorCancelled();
      expect(moneyRefusalText(stop, action: 'release'), stop.message);
      expect(refusalCopyFor(stop, action: 'release')!.nothingMoved, isTrue);
    });

    test('a resumed operation keeps the earlier-attempt warning', () {
      final stop = const SecondFactorCancelled().onResumedOperation();
      final text = moneyRefusalText(stop, action: 'release');
      expect(text, contains('earlier attempt'));
      expect(text, contains('still unconfirmed'));
    });
  });

  group('refused before money moved', () {
    for (final code in _beforeMoneyCodes) {
      test('$code says nothing moved and names the action', () {
        final copy = refusalCopyForCode(code, action: 'vault deposit')!;
        expect(copy.certainty, RefusalCertainty.refusedBeforeMoney);
        expect(copy.message, contains('nothing'));
        expect(copy.message, contains('vault deposit'));
      });
    }

    test('a short balance on a booking', () {
      expect(
        moneyRefusalText(
          _api(400, 'INSUFFICIENT_BALANCE', 'Insufficient balance.'),
          action: 'booking',
        ),
        'Your balance does not cover this booking, so nothing moved. Add '
        'money, then try again.',
      );
    });
  });

  group('an earlier attempt with the same key', () {
    test('that went through is never hidden behind "nothing moved"', () {
      final copy = refusalCopyForCode(
        'IDEMPOTENCY_PAYLOAD_CONFLICT',
        action: 'release',
      )!;
      expect(copy.certainty, RefusalCertainty.earlierAttemptCompleted);
      expect(copy.nothingMoved, isFalse);
      expect(copy.message, contains('already went through'));
      expect(copy.message, contains('Check your history'));
      expect(copy.message, isNot(contains('nothing moved')));
    });

    test('still in progress is not a failure and not a conflict', () {
      final copy = refusalCopyForCode(
        'IDEMPOTENCY_IN_PROGRESS',
        action: 'escrow funding',
      )!;
      expect(copy.certainty, RefusalCertainty.stillProcessing);
      expect(copy.nothingMoved, isFalse);
      expect(copy.message, contains('still being processed'));
      expect(copy.message, isNot(contains('nothing moved')));
    });
  });

  group('no proven code', () {
    test('an unknown code has no copy', () {
      expect(refusalCopyForCode('SOMETHING_NEW', action: 'release'), isNull);
      expect(refusalCopyForCode(null, action: 'release'), isNull);
      expect(refusalCopyFor(StateError('x'), action: 'release'), isNull);
    });

    test('a definite 4xx keeps the server\'s own words', () {
      expect(
        moneyRefusalText(
          _api(400, 'TRADE_NOT_ACTIVE', 'This trade is no longer active.'),
          action: 'release',
        ),
        'This trade is no longer active.',
      );
    });

    test('a 5xx without a proven code is unconfirmed, never failed', () {
      final text = moneyRefusalText(
        _api(500, null, 'Internal error'),
        action: 'vault deposit',
      );
      expect(text, contains('could not confirm whether the vault deposit'));
      expect(text.toLowerCase(), isNot(contains('failed')));
      expect(text, isNot(contains('Internal error')));
    });

    test('a timeout or lost connection is unconfirmed', () {
      for (final e in <Object>[
        TimeoutException('slow'),
        const SocketException('down'),
      ]) {
        final text = moneyRefusalText(e, action: 'release');
        expect(text, contains('could not confirm whether the release'));
        expect(text, isNot(contains('slow')));
        expect(text, isNot(contains('down')));
      }
    });

    test('without an armed key it does not promise a safe retry', () {
      final text = moneyRefusalText(
        TimeoutException('slow'),
        action: 'compounding',
        sameKeyRetry: false,
      );
      expect(text, contains('Check your history before trying again'));
      expect(text, isNot(contains('same safety key')));
    });
  });

  test('no proven wording claims a failure or a success', () {
    for (final code in [
      ..._secondFactorCodes,
      ..._beforeMoneyCodes,
      'IDEMPOTENCY_PAYLOAD_CONFLICT',
      'IDEMPOTENCY_IN_PROGRESS',
    ]) {
      final text = refusalCopyForCode(
        code,
        action: 'release',
      )!.message.toLowerCase();
      expect(text, isNot(contains('failed')), reason: code);
      expect(text, isNot(contains('success')), reason: code);
    }
  });

  group('escrow uses the shared wording', () {
    test('funding still in progress', () async {
      final notifier = EscrowNotifier(
        't1',
        _ThrowingEscrowService(_api(409, 'IDEMPOTENCY_IN_PROGRESS')),
      );
      late EscrowState seen;
      notifier.addListener((s) => seen = s);
      await notifier.load();
      expect(seen.escrow, isNotNull);
      await expectLater(notifier.fund(), throwsA(isA<ApiException>()));
      expect(
        seen.error,
        refusalCopyForCode(
          'IDEMPOTENCY_IN_PROGRESS',
          action: 'escrow funding',
        )!.message,
      );
      expect(seen.isFunding, isFalse);
    });
  });
}

const _escrowJson = <String, dynamic>{
  'id': 'e1',
  'ticketId': 't1',
  'payerId': 1,
  'payeeId': 2,
  'amountUsdc': '10.00',
  'status': 'PENDING',
};
