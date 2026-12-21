import 'package:azaman/storefront/core/storefront_theme_resolver.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/theme/merchant_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'text on every grey and representative brand colours clears 4.5 to 1',
    () {
      for (final color in [
        for (int i = 0; i < 256; i++) Color.fromARGB(255, i, i, i),
        const Color(0xffffcc00),
        const Color(0xff008866),
      ]) {
        final lum = color.computeLuminance() + .05;
        expect(
          merchantInk(color) == Colors.white ? 1.05 / lum : lum / .05,
          greaterThanOrEqualTo(4.5),
        );
      }
      final theme = StorefrontThemeInfo.fromJson({
        'tokenSet': {'accent': '#999999', 'accentHover': '#003948'},
      });
      final scheme = StorefrontThemeResolver.resolve(theme).colorScheme;
      expect(scheme.onPrimary, Colors.black);
      expect(scheme.onSecondary, Colors.white);
    },
  );
}
