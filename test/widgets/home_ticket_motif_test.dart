// The reminder ticket motifs are quiet: one per reminder kind, upper tone only,
// at most a whisper of ink, and the ticket text keeps its contrast with the
// strongest motif line under it.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/home_reminder_ticket.dart';
import 'package:azaman/widgets/home/home_ticket_motif.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('every reminder kind has its own motif', () {
    final kinds = [
      'SUSU',
      'BILLS',
      'REQUEST',
      'ORDER',
      'RIDE',
      'STAY',
      'MARKETPLACE',
      'REMINDERS',
    ].map(ticketMotifFor).toSet();
    expect(kinds.length, TicketMotif.values.length);
    expect(ticketMotifFor('susu'), TicketMotif.rings);
  });

  test(
    'the strongest motif line only helps text contrast on every ticket shade',
    () {
      for (final variant in BalanceCardVariant.values) {
        for (final isDark in const [false, true]) {
          final ink = HomeTicketInk.of(isDark);
          for (final tone in kHomeTicketFamilyTones[variant]!) {
            final fill = tone.resolve(isDark);
            final under = Color.alphaBlend(
              ticketMotifLine(
                isDark,
              ).withValues(alpha: kTicketMotifMaxAlpha * 1.5),
              fill,
            );
            // Lines are the opposite of the text ink: contrast never drops.
            expect(
              _contrast(ink.tertiary, under),
              greaterThanOrEqualTo(_contrast(ink.tertiary, fill)),
            );
            expect(
              _contrast(ink.primary, under),
              greaterThanOrEqualTo(7.0),
              reason: 'title over motif, ${variant.name} dark=$isDark',
            );
            expect(
              _contrast(ink.secondary, under),
              greaterThanOrEqualTo(4.5),
              reason: 'subtitle over motif, ${variant.name} dark=$isDark',
            );
            expect(
              _contrast(ink.tertiary, under),
              greaterThanOrEqualTo(4.5),
              reason: 'eyebrow over motif, ${variant.name} dark=$isDark',
            );
          }
        }
      }
    },
  );

  for (final motif in TicketMotif.values) {
    testWidgets('${motif.name} paints on the upper tone only', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 340,
              height: 116,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  HomeTicketMotifLayer(motif: motif, ink: Colors.black),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // Pixels: render to an image and check the lower 40% is untouched.
      final boundary = find.byType(RepaintBoundary).last;
      final render = tester.renderObject<RenderRepaintBoundary>(boundary);
      final image = await tester.runAsync(() => render.toImage());
      final bytes = (await tester.runAsync(() => image!.toByteData()))!;
      final w = image!.width;
      final h = image.height;
      var upper = 0;
      var lower = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final a = bytes.getUint8((y * w + x) * 4 + 3);
          if (a == 0) continue;
          if (y < h * 0.6) {
            upper++;
          } else {
            lower++;
          }
          // Two strokes can meet at a point, so allow one overdraw.
          expect(a, lessThanOrEqualTo((kTicketMotifMaxAlpha * 255 * 2).ceil()));
        }
      }
      expect(upper, greaterThan(0), reason: 'something is drawn');
      expect(lower, 0, reason: 'nothing on the lower tone');
    });
  }
}
