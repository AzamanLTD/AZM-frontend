// =============================================================================
// FUEL: the receipt card.
//
// Built only from what the server confirmed (see FuelReceipt). A paper ticket
// with a notch at the tear line: the station's squircle mark, the cedi amount,
// then pump, grade, litres, price per litre, reference and time. Anything the
// server did not give reads "—".
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/az_money.dart';

const Color _paper = Color(0xFFFBF9F3);
const Color _ink = Color(0xFF14171F);

class FuelReceiptCard extends StatelessWidget {
  const FuelReceiptCard({
    super.key,
    required this.receipt,
    required this.accent,
    required this.gradeLabel,
  });

  final FuelReceipt receipt;
  final Color accent;
  final String gradeLabel;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String get _when {
    final d = receipt.paidAt;
    if (d == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.day} ${_months[d.month - 1]} ${d.year}, ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final initial = receipt.station.isEmpty || receipt.station == '—'
        ? '—'
        : receipt.station.characters.first.toUpperCase();
    final pop = AzMotion.duration(context, const Duration(milliseconds: 420));
    return Semantics(
      container: true,
      label:
          'Receipt. Paid ${receipt.amountGhs == null ? 'unknown amount' : AzMoney.ghs(receipt.amountGhs!)} '
          'at ${receipt.station}.',
      child: Column(
        key: const ValueKey('fuel-receipt'),
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipPath(
            clipper: const _TicketClipper(top: true),
            child: Container(
              color: _paper,
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: accent,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          initial,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              receipt.station,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _when,
                              style: TextStyle(
                                color: _ink.withValues(alpha: .6),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: pop,
                    curve: Curves.easeOutBack,
                    builder: (context, v, child) => Transform.scale(
                      scale: .6 + .4 * v,
                      child: Opacity(opacity: v.clamp(0, 1), child: child),
                    ),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: const ShapeDecoration(
                        color: Color(0xFF1FA85A),
                        shape: CircleBorder(),
                      ),
                      child: const Icon(
                        HugeIconsStroke.tick02,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Paid',
                    style: TextStyle(
                      color: _ink.withValues(alpha: .6),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .6,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    receipt.amountGhs == null
                        ? '—'
                        : AzMoney.ghs(receipt.amountGhs!),
                    key: const ValueKey('fuel-receipt-amount'),
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 38,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.2,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ClipPath(
            clipper: const _TicketClipper(top: false),
            child: Container(
              color: _paper,
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
              child: Column(
                children: [
                  _row(
                    'Pump',
                    receipt.pump == null
                        ? '—'
                        : '${receipt.pump} · $gradeLabel',
                  ),
                  _row('Est. litres', fuelLitresText(receipt.litres)),
                  _row(
                    'Price per litre',
                    receipt.pricePerLitre == null
                        ? '—'
                        : AzMoney.ghs(receipt.pricePerLitre!),
                  ),
                  _row('Reference', receipt.reference),
                  _row(
                    'Left in wallet',
                    receipt.walletGhs == null
                        ? '—'
                        : AzMoney.ghs(receipt.walletGhs!),
                    last: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v, {bool last = false}) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 12),
    child: Row(
      children: [
        Text(
          k,
          style: TextStyle(
            color: _ink.withValues(alpha: .6),
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            v,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A ticket half: rounded on its outer corners, with a half circle cut out of
/// each side at the tear line.
class _TicketClipper extends CustomClipper<Path> {
  const _TicketClipper({required this.top});
  final bool top;

  @override
  Path getClip(Size size) {
    const r = 28.0;
    const n = 12.0;
    final path = Path();
    if (top) {
      path
        ..moveTo(0, r)
        ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
        ..lineTo(size.width - r, 0)
        ..arcToPoint(Offset(size.width, r), radius: const Radius.circular(r))
        ..lineTo(size.width, size.height - n)
        ..arcToPoint(
          Offset(size.width, size.height + n),
          radius: const Radius.circular(n),
          clockwise: false,
        )
        ..lineTo(0, size.height + n)
        ..arcToPoint(
          Offset(0, size.height - n),
          radius: const Radius.circular(n),
          clockwise: false,
        )
        ..close();
    } else {
      path
        ..moveTo(0, -n)
        ..lineTo(size.width, -n)
        ..arcToPoint(
          Offset(size.width, n),
          radius: const Radius.circular(n),
          clockwise: false,
        )
        ..lineTo(size.width, size.height - r)
        ..arcToPoint(
          Offset(size.width - r, size.height),
          radius: const Radius.circular(r),
        )
        ..lineTo(r, size.height)
        ..arcToPoint(
          Offset(0, size.height - r),
          radius: const Radius.circular(r),
        )
        ..lineTo(0, n)
        ..arcToPoint(
          const Offset(0, -n),
          radius: const Radius.circular(n),
          clockwise: false,
        )
        ..close();
    }
    return path;
  }

  @override
  bool shouldReclip(_TicketClipper old) => old.top != top;
}
