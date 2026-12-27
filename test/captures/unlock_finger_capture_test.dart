import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/unlock_test_support.dart';
import 'capture_kit.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('the finger question, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await capturePage(
        tester,
        file: 'unlock_finger_question_${dark ? 'dark' : 'light'}.png',
        dark: dark,
        page: MoneyUnlockPage(onProved: () {}, onClose: () {}),
        overrides: [
          phoneLockProvider.overrideWithValue(FakePhone(on: false, asks: true)),
          appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
        ],
        before: () => typeUnlockPin(tester, '2468'),
      );
    }, skip: !capturing);
  }
}
