// The reminder tickets take the balance card's colour family (owner, 6 Dec
// 2026). Every shade, in both modes, must keep the ticket text readable and
// stand apart from the lower Home tone it sits on.
import 'dart:math' as math;

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/home_reminder_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  // Light mode: the lower area is a medium card colour with dark ink
  // (homeLowerColors). Every fill must keep that ink readable.
  for (final variant in BalanceCardVariant.values) {
    test('${variant.name} / light — dark ink on the lower tone', () {
      final fill = homeLowerFill(false, variant);
      for (final ink in const [
        kHomeLowerInk,
        Color(0xFF1B1F24),
        Color(0xFF20242A),
      ]) {
        expect(
          _contrast(ink, fill),
          greaterThanOrEqualTo(4.5),
          reason: '$ink on $fill',
        );
      }
    });
  }

  for (final variant in BalanceCardVariant.values) {
    for (final isDark in const [false, true]) {
      final mode = isDark ? 'dark' : 'light';
      test('${variant.name} / $mode — ticket ink and separation', () {
        final shades = kHomeTicketFamilyTones[variant]!;
        expect(shades.length, kHomeTicketToneCount);
        expect(
          shades.map((t) => t.resolve(isDark)).toSet().length,
          shades.length,
          reason: 'tickets in one set stay distinct',
        );
        final ink = HomeTicketInk.of(isDark);
        final lower = homeLowerFill(isDark, variant);
        for (final t in shades) {
          final fill = t.resolve(isDark);
          expect(
            _contrast(ink.primary, fill),
            greaterThanOrEqualTo(7.0),
            reason: 'title on $fill',
          );
          expect(
            _contrast(ink.secondary, fill),
            greaterThanOrEqualTo(4.5),
            reason: 'body on $fill',
          );
          expect(
            _contrast(ink.tertiary, fill),
            greaterThanOrEqualTo(4.5),
            reason: 'small text on $fill',
          );
          expect(
            _contrast(fill, lower),
            greaterThanOrEqualTo(1.1),
            reason: 'the ticket must read apart from the lower tone',
          );
        }
      });
    }
  }
}
