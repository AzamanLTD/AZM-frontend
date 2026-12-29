// =============================================================================
// AZAMAN — HOME REMINDER TICKET  (ticket booklet pass, owner direction
// 2026-10-10)
//
// Task A: reminders read as TICKETS, not recolored payment cards. The
// silhouette is an actual ticket: rounded outer corners, inward
// semicircular cut-outs at both sides, a restrained perforated tear-off
// detail around the notches, and (only when the width suits it) a
// subtle ticket-stub perforation line. The palette is muted and
// low-saturation — taupe, dusty rose, soft mauve, sage, slate — with
// dark ink text in light themes and warm ivory text in dark themes, so
// contrast stays accessible in both. Tones are assigned
// deterministically from reminder identity (sorted ids), never per
// build randomness, and every ticket in the active set gets a distinct
// background.
//
// The face keeps the deck's honest content contract: same
// HomeReminderCardData, same key convention ('reminder-card-<id>'),
// same tap semantics. Motion lives in the deck, not here.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/theme/balance_card_brand.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/home_reminder_deck.dart';
import 'package:azaman/widgets/home/home_ticket_motif.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_fit_text.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// One ticket tone: a low-saturation surface for light theme and its
/// deepened sibling for dark theme. Muted by design — no neon, no
/// heavy shadows; the deck must never out-shout the balance cards.
class HomeTicketTone {
  const HomeTicketTone({required this.light, required this.dark});

  final Color light;
  final Color dark;

  Color resolve(bool isDark) => isDark ? dark : light;
}

/// The ticket shades follow the balance card's colour family (owner
/// direction, 6 Dec 2026: the card choice is the one colour choice, and the
/// reminder cards take its colour). Each family has four shades of the same
/// hue, so tickets in one set stay distinct but belong together.
///   * light mode: mid shades, a step deeper than the soft lower tone, so a
///     ticket stands out from the area it sits on;
///   * dark mode: shades lifted above the deep lower tone.
const Map<BalanceCardVariant, List<HomeTicketTone>> kHomeTicketFamilyTones = {
  BalanceCardVariant.sun: [
    HomeTicketTone(light: Color(0xFFEACFC7), dark: Color(0xFF503528)),
    HomeTicketTone(light: Color(0xFFE7C8BF), dark: Color(0xFF553A2C)),
    HomeTicketTone(light: Color(0xFFE4C1B7), dark: Color(0xFF5A4030)),
    HomeTicketTone(light: Color(0xFFE1BAAF), dark: Color(0xFF5E4535)),
  ],
  BalanceCardVariant.cyan: [
    HomeTicketTone(light: Color(0xFFC6D8E5), dark: Color(0xFF2C3F57)),
    HomeTicketTone(light: Color(0xFFBED2E1), dark: Color(0xFF31445B)),
    HomeTicketTone(light: Color(0xFFB6CCDD), dark: Color(0xFF374960)),
    HomeTicketTone(light: Color(0xFFADC7D9), dark: Color(0xFF3C4E65)),
  ],
  BalanceCardVariant.tide: [
    HomeTicketTone(light: Color(0xFFE7D1CC), dark: Color(0xFF353A47)),
    HomeTicketTone(light: Color(0xFFE3CBC5), dark: Color(0xFF3B3E4A)),
    HomeTicketTone(light: Color(0xFFE0C4BE), dark: Color(0xFF40434E)),
    HomeTicketTone(light: Color(0xFFDCBEB6), dark: Color(0xFF454852)),
  ],
  BalanceCardVariant.riso: [
    HomeTicketTone(light: Color(0xFFD1D5F2), dark: Color(0xFF373752)),
    HomeTicketTone(light: Color(0xFFCACFF0), dark: Color(0xFF3C3C56)),
    HomeTicketTone(light: Color(0xFFC4C9EE), dark: Color(0xFF41415A)),
    HomeTicketTone(light: Color(0xFFBDC3EC), dark: Color(0xFF46465E)),
  ],
  BalanceCardVariant.compass: [
    HomeTicketTone(light: Color(0xFFE4D5D1), dark: Color(0xFF473A38)),
    HomeTicketTone(light: Color(0xFFE0CFCA), dark: Color(0xFF4B3F3D)),
    HomeTicketTone(light: Color(0xFFDCC9C4), dark: Color(0xFF504442)),
    HomeTicketTone(light: Color(0xFFD8C2BD), dark: Color(0xFF554947)),
  ],
  BalanceCardVariant.ember: [
    HomeTicketTone(light: Color(0xFFFAF5F3), dark: Color(0xFF412412)),
    HomeTicketTone(light: Color(0xFFF7EEEB), dark: Color(0xFF472713)),
    HomeTicketTone(light: Color(0xFFF4E7E2), dark: Color(0xFF4C2B15)),
    HomeTicketTone(light: Color(0xFFF1E0DA), dark: Color(0xFF512E16)),
  ],
  BalanceCardVariant.night: [
    HomeTicketTone(light: Color(0xFFF4F5FC), dark: Color(0xFF203147)),
    HomeTicketTone(light: Color(0xFFECEEFA), dark: Color(0xFF23354C)),
    HomeTicketTone(light: Color(0xFFE5E8F7), dark: Color(0xFF273A51)),
    HomeTicketTone(light: Color(0xFFDDE1F5), dark: Color(0xFF2A3F57)),
  ],
  BalanceCardVariant.blue: [
    HomeTicketTone(light: Color(0xFFB8CDEC), dark: Color(0xFF1E3352)),
    HomeTicketTone(light: Color(0xFFA9C2E8), dark: Color(0xFF243B5E)),
    HomeTicketTone(light: Color(0xFFC5D6F0), dark: Color(0xFF1A2D49)),
    HomeTicketTone(light: Color(0xFF9FBAE3), dark: Color(0xFF2A4468)),
  ],
  BalanceCardVariant.green: [
    HomeTicketTone(light: Color(0xFFC9CEB4), dark: Color(0xFF363C2A)),
    HomeTicketTone(light: Color(0xFFBEC4A6), dark: Color(0xFF3E4530)),
    HomeTicketTone(light: Color(0xFFD3D7C2), dark: Color(0xFF2F3424)),
    HomeTicketTone(light: Color(0xFFB4BB99), dark: Color(0xFF454D36)),
  ],
  BalanceCardVariant.dark: [
    HomeTicketTone(light: Color(0xFFC9CDD4), dark: Color(0xFF2C3038)),
    HomeTicketTone(light: Color(0xFFBEC3CB), dark: Color(0xFF33373F)),
    HomeTicketTone(light: Color(0xFFCED2D9), dark: Color(0xFF262A31)),
    HomeTicketTone(light: Color(0xFFB4BAC3), dark: Color(0xFF3A3F48)),
  ],
  BalanceCardVariant.red: [
    HomeTicketTone(light: Color(0xFFE2C2C7), dark: Color(0xFF4A2228)),
    HomeTicketTone(light: Color(0xFFDAB4BA), dark: Color(0xFF54272E)),
    HomeTicketTone(light: Color(0xFFDDBDC2), dark: Color(0xFF401D22)),
    HomeTicketTone(light: Color(0xFFD2A9B0), dark: Color(0xFF5E2C34)),
  ],
  BalanceCardVariant.plum: [
    HomeTicketTone(light: Color(0xFFD4C6E3), dark: Color(0xFF33213F)),
    HomeTicketTone(light: Color(0xFFCBB9DE), dark: Color(0xFF3A2648)),
    HomeTicketTone(light: Color(0xFFDCD0E8), dark: Color(0xFF2C1C37)),
    HomeTicketTone(light: Color(0xFFC2AEDA), dark: Color(0xFF422C52)),
  ],
};

/// Number of shades per family (every family has the same count).
const int kHomeTicketToneCount = 4;

/// Ink roles resolved per theme: the text colours painted on a ticket.
/// Neutral, so they read on every family. Contrast is verified against
/// every shade above by `home_ticket_tone_contrast_test.dart`
/// (>= 7:1 titles, >= 4.5:1 body, in both modes).
class HomeTicketInk {
  const HomeTicketInk._(this.primary, this.secondary, this.tertiary);

  factory HomeTicketInk.of(bool isDark) => isDark
      ? const HomeTicketInk._(
          Color(0xFFF5F6F8),
          Color(0xFFD5D8DE),
          Color(0xFFBDC1C9),
        )
      : const HomeTicketInk._(
          Color(0xFF15181C),
          Color(0xFF2E333A),
          Color(0xFF3E444C),
        );

  final Color primary;
  final Color secondary;
  final Color tertiary;
}

/// Deterministic, set-distinct tone assignment (owner direction):
/// within the active reminder set every ticket gets a distinct
/// background, derived from reminder identity (sorted id order) — never
/// per-build randomness. Sets larger than the palette wrap by identity
/// order, which is still deterministic.
int homeTicketToneIndex({
  required String id,
  required Iterable<String> allIds,
}) {
  final sorted = allIds.toList()..sort();
  final index = sorted.indexOf(id);
  return index < 0 ? id.hashCode.abs() % kHomeTicketToneCount : index;
}

/// The ticket silhouette: a rounded rect minus two inward semicircular
/// cut-outs centered on the vertical mid-line of both sides.
class HomeTicketClipper extends CustomClipper<Path> {
  const HomeTicketClipper({this.radius = 15, this.notchRadius = 9});

  /// Outer corner rounding.
  final double radius;

  /// Inward side cut-out radius.
  final double notchRadius;

  @override
  Path getClip(Size size) {
    final base = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final notches = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(0, size.height / 2),
          radius: notchRadius,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width, size.height / 2),
          radius: notchRadius,
        ),
      );
    return Path.combine(PathOperation.difference, base, notches);
  }

  @override
  bool shouldReclip(HomeTicketClipper oldClipper) =>
      oldClipper.radius != radius || oldClipper.notchRadius != notchRadius;
}

/// The restrained tear-off detail: a hairline silhouette stroke, a
/// whisper ring around each cut-out, and three micro-perforation dots
/// trailing vertically from each notch. Only when the width suits it
/// is a quiet ticket-stub perforation drawn near the right edge.
class _TicketDetailPainter extends CustomPainter {
  const _TicketDetailPainter({
    required this.ink,
    this.notchRadius = 9,
    this.radius = 15,
  });

  final Color ink;
  final double notchRadius;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..color = ink.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(
      HomeTicketClipper(
        radius: radius,
        notchRadius: notchRadius,
      ).getClip(size).shift(Offset.zero),
      outline,
    );

    final ring = Paint()
      ..color = ink.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final dots = Paint()..color = ink.withValues(alpha: 0.28);

    for (final cx in <double>[0.0, size.width]) {
      final center = Offset(cx, size.height / 2);
      canvas.drawCircle(center, notchRadius, ring);
      // Micro-perforation dots trailing away from the cut-out.
      for (final dir in <double>[-1, 1]) {
        for (var i = 1; i <= 3; i++) {
          final dy = center.dy + dir * (notchRadius + 6 + (i - 1) * 5.5);
          if (dy < 8 || dy > size.height - 8) continue;
          canvas.drawCircle(Offset(cx, dy), 1.15, dots);
        }
      }
    }

    // Ticket-stub perforation — only when the width genuinely suits a
    // stub division (content keeps its room; never at narrow widths).
    if (size.width >= 320 && size.height >= 130) {
      final x = size.width * 0.78;
      final dash = Paint()
        ..color = ink.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      var y = 14.0;
      while (y < size.height - 14) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 3.5), dash);
        y += 8;
      }
    }
  }

  @override
  bool shouldRepaint(_TicketDetailPainter old) => old.ink != ink;
}

/// One reminder ticket face. Tapping navigates to the real destination
/// behind the signal; `onTap == null` is the honest placeholder.
class HomeReminderTicketFace extends StatelessWidget {
  const HomeReminderTicketFace({
    super.key,
    required this.card,
    required this.colors,
    required this.height,
    required this.toneIndex,
    required this.cardVariant,
    this.backingOnly = false,
  });

  // The ghost behind an empty deck keeps its shape and motif, but must
  // neither show a second label through the front nor announce it twice.
  final bool backingOnly;
  final HomeReminderCardData card;
  final AzamanColors colors;

  /// The face's height: drives the tall-mode typography.
  final double height;

  /// Palette index (see [homeTicketToneIndex]); wraps within the family.
  final int toneIndex;

  /// The balance card's colour family, which picks the ticket shades.
  final BalanceCardVariant cardVariant;

  static const double _radius = 15;
  static const double _notchRadius = 9;

  @override
  Widget build(BuildContext context) {
    final tall = height >= 150;
    final shades = kHomeTicketFamilyTones[cardVariant]!;
    final tone = shades[toneIndex.abs() % shades.length].resolve(colors.isDark);
    final ink = HomeTicketInk.of(colors.isDark);
    final chipSize = tall ? 56.0 : 40.0;
    final iconSize = tall ? 26.0 : 20.0;

    final body = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          card.eyebrow,
          style: AzText.caption.copyWith(
            color: ink.tertiary,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: tall ? 4 : 2),
        AzFitText(
          card.title,
          style: (tall ? AzText.titleL : AzText.title).copyWith(
            color: ink.primary,
            fontSize: !tall && card.id == 'placeholder'
                ? AzText.sizeBodyL
                : null,
          ),
          maxLines: tall ? 2 : 1,
          largeLines: tall ? 2 : 1,
        ),
        SizedBox(height: tall ? 4 : 2),
        Text(
          card.subtitle,
          style: (tall ? AzText.bodyL : AzText.bodyS).copyWith(
            color: ink.secondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    final content = Row(
      children: [
        Container(
          width: chipSize,
          height: chipSize,
          decoration: BoxDecoration(
            color: ink.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AzRadius.md),
          ),
          child: Icon(card.icon, color: ink.primary, size: iconSize),
        ),
        SizedBox(width: tall ? AzSpace.lg : AzSpace.md),
        Expanded(child: body),
        if (card.onTap != null)
          Icon(HugeIconsStroke.arrowRight01, color: ink.tertiary),
      ],
    );

    // Horizontal padding clears the side cut-outs (notch at mid-height
    // + breathing room), so content never collides with the silhouette.
    const hPad = _notchRadius + AzSpace.md + 6;

    final ticket = ClipPath(
      clipper: const HomeTicketClipper(
        radius: _radius,
        notchRadius: _notchRadius,
      ),
      child: CustomPaint(
        painter: _TicketDetailPainter(
          ink: ink.primary,
          notchRadius: _notchRadius,
          radius: _radius,
        ),
        child: ColoredBox(
          color: tone,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The quiet line-work motif, upper tone only (see
              // home_ticket_motif.dart): behind the text, never over it.
              HomeTicketMotifLayer(
                motif: ticketMotifFor(card.eyebrow),
                ink: ticketMotifLine(colors.isDark),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  tall ? AzSpace.lg : AzSpace.sm,
                  hPad,
                  tall ? AzSpace.lg : AzSpace.sm,
                ),
                child: backingOnly
                    ? Opacity(opacity: 0, child: content)
                    : content,
              ),
            ],
          ),
        ),
      ),
    );

    // TEXT-SCALE CLAMP (2.0x-overflow fix): the deck hands this face a
    // FIXED height (the placeholder and short cards sit at 100px), so
    // large accessibility text scales can outgrow the ticket body. Text
    // scales freely up to 1.8x — the largest scale the short-face budget
    // provably accommodates — and is held beyond it, matching the deck's
    // other fixed-geometry furniture (both balance-card faces).
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.8,
      child: SizedBox(
        key: ValueKey('reminder-card-${card.id}'),
        height: height,
        child: card.onTap != null
            ? ScaleTap(onTap: card.onTap, child: ticket)
            : ticket,
      ),
    );
  }
}
