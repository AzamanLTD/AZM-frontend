import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only canonical store codes open a storefront', () {
    expect(
      storeQrLocation('https://azaman.me/business/BIZ-42'),
      '/business/BIZ-42',
    );
    for (final value in [
      'https://azaman.me/ride/trip-001',
      'https://azaman.me/business/BIZ-42?product=12',
      'https://azaman.me/business/BIZ-42#pay',
      'https://example.com/business/BIZ-42',
      'https://azaman.me/business/BIZ-42/orders',
      '@friend',
      'azaman://id/123',
    ]) {
      expect(storeQrLocation(value), isNull, reason: value);
    }
  });
}
