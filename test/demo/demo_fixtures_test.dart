import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_fixtures.dart';

void main() {
  test('every fixture builds from the demo seed', () {
    expect(DemoFixtures.invoice(), isNotNull);
    expect(DemoFixtures.dineInTab().id, 'tab-demo-001');
    expect(DemoFixtures.voucher().id, 'vch-1');
    expect(DemoFixtures.vouch().groupId, 'susu-1');
    expect(DemoFixtures.products('retail-001'), isNotEmpty);
    expect(DemoFixtures.business('BIZ-RETAIL-001').businessName, 'Mr. Price');
    expect(DemoFixtures.trade()['id'], 'trade-1');
  });
}
