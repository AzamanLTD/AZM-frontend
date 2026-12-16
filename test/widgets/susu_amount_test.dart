// SUSU AMOUNTS ARE NEVER DOLLARS AND NEVER AN INVENTED ZERO.
//
// A Susu is USDC-native. The dashboard shows an amount cedi first when a fresh
// rate exists, as a dash when none does (USDC only for a USDC customer), and "—" when the amount is unknown.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/currency_model.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/screens/susu/susu_dashboard_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  test('an unknown amount is a dash, not zero', () {
    final c = ProviderContainer(
      overrides: [fxRateProvider.overrideWith((ref) async => null)],
    );
    addTearDown(c.dispose);
    expect(c.read(susuAmountProvider)(null), '—');
  });

  test(
    'a cedi customer with no usable rate sees a dash, never a USDC figure',
    () {
      final c = ProviderContainer(
        overrides: [fxRateProvider.overrideWith((ref) async => null)],
      );
      addTearDown(c.dispose);
      expect(c.read(susuAmountProvider)(12.5), '—');
    },
  );

  test('a customer who chose USDC sees the USDC amount, never a dollar sign', () {
    final shown = nativeAmountLine(
      usdc: 12.5,
      preference: DisplayCurrency.usdc,
      snapshot: null,
    );
    expect(shown, contains('USDC'));
    expect(shown, isNot(contains(r'$')));
  });

  test('the cedi figure is stable: unknown rate is a dash, fresh rate is cedi', () {
    final now = DateTime.now().toUtc();
    final fresh = FxRateSnapshot(
      ghsPerUsdc: 15.38,
      source: 'KOTANI',
      lastSync: now,
      fetchedAt: now,
      serverFresh: true,
      lastExternalSync: now,
      externalRateAgeSeconds: 0,
      rateFreshnessMaxAgeSeconds: 900,
    );
    final stale = FxRateSnapshot(
      ghsPerUsdc: 15.38,
      source: 'KOTANI',
      lastSync: now.subtract(const Duration(hours: 2)),
      fetchedAt: now.subtract(const Duration(hours: 2)),
      serverFresh: true,
      lastExternalSync: now.subtract(const Duration(hours: 2)),
      externalRateAgeSeconds: 0,
      rateFreshnessMaxAgeSeconds: 900,
    );
    final known = nativeAmountLine(
      usdc: 800,
      preference: DisplayCurrency.ghs,
      snapshot: fresh,
    );
    expect(known, contains('GH₵'));
    expect(known, isNot(contains('USDC')));
    for (final snapshot in <FxRateSnapshot?>[null, stale]) {
      final shown = nativeAmountLine(
        usdc: 800,
        preference: DisplayCurrency.ghs,
        snapshot: snapshot,
      );
      expect(shown, '—');
      expect(shown, isNot(contains('USDC')));
    }
  });
}
