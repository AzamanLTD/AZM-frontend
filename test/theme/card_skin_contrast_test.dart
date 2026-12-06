// Contrast over EVERY card skin (the brief: a contrast test across skins,
// semantic colours fixed). A new skin cannot land unreadable: this walks
// BalanceCardVariant.values, so it covers skins added later too.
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
  for (final v in BalanceCardVariant.values) {
    group(v.label, () {
      final palette = kCardPalettes[v]!;

      // The card's text sits over the mid and deep body: 4.5:1 there. The
      // bright top-right corner carries only large type (the mark and the
      // balance figure), so it must clear the large-text 3:1.
      test('card ink reads on the card face', () {
        for (final face in [palette.mid, palette.deep]) {
          expect(
            _contrast(palette.inkPrimary, face),
            greaterThanOrEqualTo(4.5),
            reason: '${v.label}: card text on $face',
          );
        }
        expect(
          _contrast(palette.inkPrimary, palette.bright),
          greaterThanOrEqualTo(3.0),
          reason: '${v.label}: large type on the bright corner',
        );
      });

      test('the accent and its label read in both modes', () {
        for (final dark in [false, true]) {
          final a = brandAccentFor(v, dark);
          expect(_contrast(a.accent, a.onAccent), greaterThanOrEqualTo(4.5));
          final page = dark ? const Color(0xFF121212) : Colors.white;
          expect(
            _contrast(a.accent, page),
            greaterThanOrEqualTo(dark ? 4.5 : 7.0),
            reason:
                '${v.label} accent as text on the ${dark ? 'dark' : 'light'} page',
          );
        }
      });

      test('the lower area ink reads on its fill (light mode)', () {
        expect(
          _contrast(kHomeLowerInk, homeLowerFill(false, v)),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('reminder ticket ink reads on every shade', () {
        final tones = kHomeTicketFamilyTones[v];
        expect(tones, hasLength(kHomeTicketToneCount));
        for (final dark in [false, true]) {
          final ink = HomeTicketInk.of(dark);
          for (final t in tones!) {
            expect(
              _contrast(ink.primary, t.resolve(dark)),
              greaterThanOrEqualTo(7.0),
            );
            expect(
              _contrast(ink.secondary, t.resolve(dark)),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
      });
    });
  }
}
