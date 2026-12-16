// SUSU AMOUNTS ARE NEVER DOLLARS AND NEVER AN INVENTED ZERO.
//
// A Susu is USDC-native. The dashboard shows an amount cedi first when a fresh
// rate exists, as USDC when none does, and "—" when the amount is unknown.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/currency_provider.dart';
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
    'with no usable rate the amount stands as USDC, never a dollar sign',
    () {
      final c = ProviderContainer(
        overrides: [fxRateProvider.overrideWith((ref) async => null)],
      );
      addTearDown(c.dispose);
      final shown = c.read(susuAmountProvider)(12.5);
      expect(shown, contains('USDC'));
      expect(shown, isNot(contains(r'$')));
    },
  );
}
