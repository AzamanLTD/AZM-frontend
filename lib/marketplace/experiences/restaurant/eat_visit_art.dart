import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'eat_section_icons.dart';

/// Local artwork from the dining guide. Only the fixed paths enter the SVG.
/// Restaurants can rename their courses without changing the drawings.
class EatVisitArt extends StatelessWidget {
  const EatVisitArt({
    super.key,
    required this.label,
    required this.active,
    required this.gold,
  });

  final String label;
  final bool active;
  final Color gold;

  @override
  Widget build(BuildContext context) {
    final name = label.trim().toLowerCase();
    final icon = eatSectionIcon(name);
    final glyph = switch (name) {
      'table' || 'your table' || 'seating' => _table,
      'guests' || 'party' || 'your party' => active ? _guests : null,
      'starters' || 'starter' || 'appetizers' => _starter,
      'review' || 'your order' || 'order' => _review,
      _ when icon == HugeIconsStroke.drink => _drink,
      _ when icon == HugeIconsStroke.iceCream01 => _dessert,
      _ when icon == HugeIconsStroke.dish01 => _main,
      _ when icon == HugeIconsStroke.servingFood => _starter,
      _ => null,
    };
    final size = active ? 52.0 : 30.0;
    if (glyph == null) {
      final fallback = switch (name) {
        'guests' || 'party' || 'your party' => HugeIconsStroke.userGroup,
        'delivery' || 'address' => HugeIconsStroke.location01,
        _ => icon,
      };
      return DecoratedBox(
        decoration: BoxDecoration(color: gold, shape: BoxShape.circle),
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            fallback,
            color: const Color(0xff161d44),
            size: size * .68,
          ),
        ),
      );
    }
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" '
      'fill="none" stroke-linecap="round" stroke-linejoin="round">$glyph</svg>',
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
  }
}

const _table =
    '<path d="M14 30L9 54M49 30L55 54" stroke="#c1813a" stroke-width="5"/>'
    '<path d="M7 20H57V44Q50 49 44 43Q38 39 32 45Q26 40 20 43Q13 49 7 44Z" fill="#e8aa4f"/>'
    '<ellipse cx="32" cy="21" rx="26" ry="10" fill="#fff1d1"/>'
    '<ellipse cx="33" cy="22" rx="12" ry="4" fill="#d59248"/>'
    '<path fill="#6da997" d="M29 21L27 11H37L35 21Z"/>'
    '<path d="M32 12Q23 13 22 5Q31 4 32 12M32 12Q35 3 43 5Q40 13 32 12" fill="#97cf9b"/>'
    '<path stroke="#fff1cd" stroke-width="2" d="M17 32v7m31-7v7"/>';

const _guests =
    '<g transform="translate(1 6) scale(.65)">'
    '<circle cx="32" cy="32" r="32" fill="#a8d4da"/>'
    '<path d="M9 55Q32 32 55 55Q32 74 9 55" fill="#257269"/>'
    '<rect x="26" y="37" width="12" height="17" rx="5" fill="#75432a"/>'
    '<path fill="#75432a" d="M17 29Q13 24 14 32Q15 37 19 36Q20 45 32 48Q44 45 45 36Q49 37 50 32Q51 24 47 29V21Q44 10 32 10Q17 10 17 29"/>'
    '<path d="M16 29Q10 12 20 11Q22 5 32 8Q42 6 45 12Q53 15 47 29L43 19Q31 22 21 18Z" fill="#28181c"/>'
    '<path stroke="#251b21" stroke-width="2.6" d="M25 29v1m14-1v1"/>'
    '<path stroke="#fff3d5" stroke-width="2" d="M27 38q5 4 10 0"/></g>'
    '<g transform="translate(21 14) scale(.65)">'
    '<circle cx="32" cy="32" r="32" fill="#ffc963"/>'
    '<path d="M9 55Q32 32 55 55Q32 74 9 55" fill="#3c5978"/>'
    '<rect x="26" y="37" width="12" height="17" rx="5" fill="#945337"/>'
    '<path fill="#945337" d="M17 29Q13 24 14 32Q15 37 19 36Q20 45 32 48Q44 45 45 36Q49 37 50 32Q51 24 47 29V21Q44 10 32 10Q17 10 17 29"/>'
    '<path d="M16 29Q10 12 20 11Q22 5 32 8Q42 6 45 12Q53 15 47 29L43 19Q31 22 21 18Z" fill="#28181c"/>'
    '<path stroke="#251b21" stroke-width="2.6" d="M25 29v1m14-1v1"/>'
    '<path stroke="#fff3d5" stroke-width="2" d="M27 38q5 4 10 0"/></g>';

const _starter =
    '<path d="M4 31Q32 18 60 31Q55 54 32 54Q9 54 4 31" fill="#eea845"/>'
    '<ellipse cx="32" cy="31" rx="28" ry="9" fill="#fff3d5"/>'
    '<ellipse cx="32" cy="32" rx="23" ry="6" fill="#ca532e"/>'
    '<path stroke="#ffe4b3" stroke-width="3" d="M22 20Q15 16 22 8M34 17Q29 12 35 5M45 20Q40 16 46 10"/>'
    '<path stroke="#8cba65" stroke-width="4" d="M26 30l4 2m8-2l2-2"/>';

const _main =
    '<path stroke="#efa239" stroke-width="6" d="M32 15v6"/>'
    '<circle fill="#fddd8f" cx="32" cy="11" r="5"/>'
    '<path d="M7 43A25 25 0 0 1 57 43" fill="#f4af45"/>'
    '<path d="M14 39Q17 28 28 25" stroke="#fff5cd" stroke-width="5"/>'
    '<rect x="3" y="44" width="58" height="6" rx="3" fill="#fff3d5"/>'
    '<path d="M10 52h44l-6 5H16Z" fill="#be7833"/>';

const _drink =
    '<path d="M13 16H52L46 57H19Z" fill="#fff2ce"/>'
    '<path d="M19 27H46L42 53H23Z" fill="#d55444"/>'
    '<path d="M34 36L42 8H56" stroke="#ffd16a" stroke-width="4"/>'
    '<circle cx="16" cy="17" r="11" fill="#94c573"/>'
    '<circle cx="16" cy="17" r="7" fill="#f8f7bf"/>';

const _dessert =
    '<path d="M6 32L43 15Q56 18 58 31V53H6Z" fill="#f0ad4f"/>'
    '<path d="M6 32L43 15Q56 18 58 31Z" fill="#fff4ca"/>'
    '<path stroke="#fff4ca" stroke-width="5" d="M8 42H56"/>'
    '<circle cx="40" cy="17" r="7" fill="#ed6750"/>'
    '<path d="M40 11l5-7" stroke="#89c991" stroke-width="3"/>';

const _review =
    '<path d="M13 6H51V58L42 53L33 58L23 53L13 58Z" fill="#fff2ce"/>'
    '<path d="M22 17H42M22 24H34" stroke="#b0803b" stroke-width="3"/>'
    '<path d="M23 37l6 6 12-12" stroke="#28755d" stroke-width="5"/>';
