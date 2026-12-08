import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/utils/merchant_cedi.dart';

FxRateSnapshot _snap({
  double rate = 12.5,
  DateTime? lastSync,
  String pair = 'USDC/GHS',
}) {
  final now = DateTime.utc(2026, 12, 7, 12);
  return FxRateSnapshot(
    ghsPerUsdc: rate,
    source: 'KOTANI',
    lastSync: lastSync ?? now,
    fetchedAt: now,
    pair: pair,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 7, 12);

  group('real cedis', () {
    test('are shown exactly, with the cedi sign', () {
      expect(MerchantCedi.of(ghs: 1234).text, 'GH₵ 1,234.00');
      expect(MerchantCedi.of(ghs: 250, rate: null).text, 'GH₵ 250.00');
      expect(
        MerchantCedi.inCurrency(
          currency: 'GHS',
          amountGhs: 40,
          amountUsdc: 0,
        ).text,
        'GH₵ 40.00',
      );
    });

    test('a zero USDC part needs no rate and is not approximate', () {
      expect(MerchantCedi.of(ghs: 100, usdc: 0).text, 'GH₵ 100.00');
    });
  });

  group('≈ converted', () {
    test('a USDC-only figure is its cedi value at the rate, marked ≈', () {
      expect(MerchantCedi.of(usdc: 10, rate: 12.5).text, '≈ GH₵ 125.00');
      expect(
        MerchantCedi.inCurrency(
          currency: null,
          amountUsdc: 10,
          rate: 12.5,
        ).text,
        '≈ GH₵ 125.00',
      );
    });

    test('a mixed total adds both parts and is ≈', () {
      final f = MerchantCedi.of(ghs: 100, usdc: 10, rate: 12.5);
      expect(f.amount, 225);
      expect(f.approx, isTrue);
      expect(f.text, '≈ GH₵ 225.00');
    });

    test('an average keeps the ≈ mark', () {
      final total = MerchantCedi.of(ghs: 100, usdc: 10, rate: 12.5);
      expect(MerchantCedi.average(total, 3).text, '≈ GH₵ 75.00');
      expect(MerchantCedi.average(total, 0).text, '—');
    });
  });

  group('dash when there is no usable rate', () {
    test('never 0, never USDC', () {
      for (final rate in [null, 0.0, -1.0, double.nan]) {
        final f = MerchantCedi.of(ghs: 100, usdc: 10, rate: rate);
        expect(f.unavailable, isTrue);
        expect(f.text, '—');
        expect(f.text, isNot(contains('USDC')));
      }
      expect(
        MerchantCedi.average(MerchantCedi.of(usdc: 1), 2).unavailable,
        isTrue,
      );
    });

    test('the server rate is used only while it is a day old or less', () {
      expect(MerchantCedi.usableRate(_snap(), now: now), 12.5);
      expect(MerchantCedi.usableRate(null, now: now), isNull);
      expect(MerchantCedi.usableRate(_snap(rate: 0), now: now), isNull);
      expect(MerchantCedi.usableRate(_snap(pair: 'USD/GHS'), now: now), isNull);
      expect(
        MerchantCedi.usableRate(
          _snap(lastSync: now.subtract(const Duration(hours: 25))),
          now: now,
        ),
        isNull,
      );
      expect(
        MerchantCedi.usableRate(
          _snap(lastSync: now.subtract(const Duration(hours: 23))),
          now: now,
        ),
        12.5,
      );
    });
  });
}
