import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'porthole_vertical.dart';

Color categoryTone(PortholeVertical v) => switch (v) {
  PortholeVertical.eat => const Color(0xffffa96e),
  PortholeVertical.shop => const Color(0xffb7a4fc),
  PortholeVertical.stay => const Color(0xff81d6ce),
  PortholeVertical.ride => const Color(0xff94d8a9),
  PortholeVertical.fuel => const Color(0xffffd36a),
};

class CategoryArt extends StatelessWidget {
  const CategoryArt({super.key, required this.vertical});
  final PortholeVertical vertical;
  static const _art = {
    PortholeVertical.eat:
        '<path fill="#fff5d7" d="M34 70h117q-8 41-58 41T34 70Z"/><ellipse fill="#ffd965" cx="92" cy="69" rx="59" ry="14"/><path fill="#93c66c" d="M50 69q-13-24 10-19 3-25 20-8 30-30 33 6 30-5 28 19Z"/><ellipse fill="#fff9e5" cx="95" cy="58" rx="27" ry="17"/><circle fill="#ffaf3c" cx="97" cy="57" r="10"/><path d="m116 54 37-42m-27 47 38-42"/>',
    PortholeVertical.shop:
        '<path fill="#ffbd70" d="M44 32h89l14 75H32Z"/><path d="M65 46Q66-9 98 14q12 6 12 32"/><path fill="#fff1c1" d="m88 51 9 13 18 5-18 7-9 16-7-16-19-7 19-5Z"/>',
    PortholeVertical.stay:
        '<path fill="#ffcc7d" d="M51 45h83q13 0 13 13v45H39V58q0-13 12-13Z"/><path d="M73 45V30h39v15M62 46v56m61-56v56M59 103v6m65-6v6"/><rect x="80" y="58" width="27" height="25" rx="7" fill="#ed8e87"/>',
    PortholeVertical.ride:
        '<rect fill="#ffc870" x="22" y="32" width="137" height="65" rx="16"/><path fill="#a0a5ee" d="M33 44h112v28H33Z"/><path d="M59 44v28m28-28v28m27-28v28"/><circle fill="#444153" cx="53" cy="96" r="13"/><circle fill="#444153" cx="128" cy="96" r="13"/>',
    PortholeVertical.fuel:
        '<rect x="47" y="17" width="74" height="90" rx="12" fill="#fa8461"/><rect x="57" y="28" width="53" height="26" rx="5" fill="#fff6cd"/><path d="M121 56q16 0 16 23t14 1V42l-13-11M40 107h90"/><path fill="#fff6cd" d="M85 63q-23 29 0 30 22-1 0-30Z"/>',
  };
  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg viewBox="0 0 185 124" fill="none" stroke="#3a3030" stroke-width="2.3" stroke-linejoin="round" stroke-linecap="round"><path stroke-dasharray="7 10" opacity=".35" d="M5 120Q-11 30 40 24T178 110"/><path fill="#fff5a3" d="M16 32l4 10 9 3-9 4-4 9-3-9-9-4 9-3Zm145 38 4 9 9 4-9 3-4 10-3-10-10-3 10-4Z"/><g transform="rotate(-9 92 62)">${_art[vertical]}</g></svg>',
    excludeFromSemantics: true,
  );
}
