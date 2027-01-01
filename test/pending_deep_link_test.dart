import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/router/pending_deep_link.dart';

// Shared links live on azaman.tech (Azaman does not own azaman.app), and a
// link opened while signed out is kept for after sign-in instead of lost.
void main() {
  setUp(PendingDeepLink.clearForTest);

  test('links are built on azaman.tech', () {
    expect(kAzamanLinkBase, 'https://azaman.tech');
  });

  test(
    'a business, storefront or Susu invite link waits for sign-in, once',
    () {
      PendingDeepLink.hold(Uri.parse('https://azaman.me/business/BIZ-123'));
      expect(PendingDeepLink.take(), '/business/BIZ-123');
      expect(PendingDeepLink.take(), isNull);

      PendingDeepLink.hold(Uri.parse('/storefront/bp-1?tab=menu'));
      expect(PendingDeepLink.take(), '/storefront/bp-1?tab=menu');

      PendingDeepLink.hold(Uri.parse('/susu/invite/tok-9'));
      expect(PendingDeepLink.take(), '/susu/invite/tok-9');

      PendingDeepLink.hold(Uri.parse('https://azaman.tech/r/tok-4'));
      expect(PendingDeepLink.take(), '/r/tok-4');
    },
  );

  test('other paths are not held', () {
    PendingDeepLink.hold(Uri.parse('/wallet/withdraw'));
    expect(PendingDeepLink.take(), isNull);
  });

  test('a versioned collection survives sign-in and resolves by tile id', () {
    const path = '/business/BIZ-East?collection=tile_7-a&v=1';
    final link = Uri.parse('$kAzamanLinkBase$path');
    expect(collectionTarget(link), 'tile_7-a');
    expect(collectionTarget(Uri.parse(path)), 'tile_7-a');
    expect(marketplaceLocation(link), path);
    expect(storefrontLink(link.toString()), isNull);
    PendingDeepLink.hold(link);
    expect(PendingDeepLink.take(), path);
    expect(PendingDeepLink.take(), isNull);
  });

  test(
    'invalid collections cannot become a product, another page or a store',
    () {
      const base = '/business/BIZ-East';
      for (final suffix in [
        '?collection=tile',
        '?collection=&v=1',
        '?collection=tile&v=2',
        '?collection=tile&v=1&v=1',
        '?collection=tile&collection=other&v=1',
        '?collection=tile&product=p&v=1',
        '?room=2&collection=tile&v=1',
        '?collection=tile&v=1&coupon=other',
        '?collection=tile&v=1#payment',
        '?collection=tile%2F2&v=1',
        '?collection=${'x' * 129}&v=1',
      ]) {
        final location = Uri.parse('$base$suffix');
        final url = Uri.parse('$kAzamanLinkBase$location');
        expect(collectionTarget(location), isNull, reason: suffix);
        expect(marketplaceLocation(url), isNull, reason: suffix);
        PendingDeepLink.hold(location);
        expect(PendingDeepLink.take(), isNull);
      }
      for (final link in [
        'https://another.test$base',
        'https://azaman.tech:8443$base',
        'https://somebody@azaman.tech$base',
        '//another.test$base',
        'https://azaman.tech/business/internal',
        'https://azaman.tech/ride/one',
      ]) {
        final url = Uri.parse('$link?collection=tile&v=1');
        expect(collectionTarget(url), isNull);
        expect(marketplaceLocation(url), isNull);
      }
    },
  );

  test('a referral link keeps only its code, for sign-up', () {
    PendingDeepLink.hold(Uri.parse('https://azaman.me/invite/KWESI123'));
    expect(PendingDeepLink.referralCode, 'KWESI123');
    expect(PendingDeepLink.take(), isNull);
  });
}
