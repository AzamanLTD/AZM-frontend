// =============================================================================
// AZ RECEIPT CARD
//
// A clean two-tone receipt that is also the picture people share. The upper
// tone carries the store's colour (Azaman blue when the store has none) with
// the Seal, the store name, the status word and the total; the lower tone is
// paper with the items, date and reference. The mark is the real three-tier
// Azaman logo. No glow, no shadow, no doodles on the lower tone.
//
// It is drawn in fixed colours, not the app theme, so the shared picture looks
// the same in light and dark mode. The Seal is the still drawing: a shared
// picture cannot play. Only a server-confirmed paid receipt shows the Seal in
// its confirmed state.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/receipt/az_receipt_data.dart';
import 'package:azaman/widgets/seal/az_seal.dart';

/// Width of the shared picture in logical pixels.
const double kReceiptWidth = 360;

class AzReceiptCard extends StatelessWidget {
  const AzReceiptCard({super.key, required this.data});

  final AzReceiptData data;

  static const Color _paper = Color(0xFFFAF8F5);
  static const Color _ink = Color(0xFF16181D);
  static const Color _soft = Color(0xFF6A6F78);
  static const Color _rule = Color(0xFFE4E0DA);

  /// Azaman blue, for stores that have no colour of their own.
  static Color get azamanBlue => azSealAppAccent(BalanceCardVariant.blue);

  static AzSealState sealStateFor(AzReceiptStatus s) => switch (s) {
    AzReceiptStatus.paid => AzSealState.confirmed,
    AzReceiptStatus.failed => AzSealState.failed,
    _ => AzSealState.waiting,
  };

  /// The store's colour, darkened when it is too light for the Seal's white
  /// mark to read.
  static Color _sealAccent(Color c) {
    final hsl = HSLColor.fromColor(c);
    return hsl.lightness > 0.45 ? hsl.withLightness(0.36).toColor() : c;
  }

  @override
  Widget build(BuildContext context) {
    final base = data.storeColor == null
        ? azamanBlue
        : Color(data.storeColor!).withValues(alpha: 1);
    final onBase = ThemeData.estimateBrightnessForColor(base) == Brightness.dark
        ? const Color(0xFFF7FAFF)
        : _ink;
    final merchant = azMaskSensitive(data.merchantName) ?? kReceiptUnknown;
    final total = data.totalLabel ?? kReceiptUnknown;
    final date = azReceiptDate(data.date) ?? kReceiptUnknown;
    final reference = azMaskSensitive(data.reference) ?? kReceiptUnknown;

    return SizedBox(
      width: kReceiptWidth,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _ink, fontSize: 14, height: 1.25),
        child: ClipPath(
          clipper: const ShapeBorderClipper(
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(56)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const ValueKey('receipt-upper'),
                color: base,
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AzLogoMark(
                          outlineColor: onBase,
                          fillColor: onBase,
                          fill1: 1,
                          fill2: 1,
                          fill3: 1,
                          size: const Size(22, 21),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Azaman',
                          style: TextStyle(
                            color: onBase,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Center(
                      // The Seal's disc is the accent, so it sits on a paper
                      // ring to stay visible on the store's own colour.
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: _paper,
                          shape: BoxShape.circle,
                        ),
                        child: AzSeal(
                          key: const ValueKey('receipt-seal'),
                          state: sealStateFor(data.status),
                          accent: _sealAccent(base),
                          size: 84,
                          animate: false,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      merchant,
                      key: const ValueKey('receipt-merchant'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onBase,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.status.label,
                      key: const ValueKey('receipt-status'),
                      style: TextStyle(
                        color: onBase.withValues(alpha: 0.8),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      total,
                      key: const ValueKey('receipt-total'),
                      style: TextStyle(
                        color: onBase,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                key: const ValueKey('receipt-lower'),
                color: _paper,
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.lines.isEmpty)
                      const _Row(left: kReceiptUnknown, right: kReceiptUnknown)
                    else
                      for (final l in data.lines)
                        _Row(
                          left:
                              '${l.quantity} × ${azMaskSensitive(l.name) ?? kReceiptUnknown}',
                          right: l.amountLabel ?? kReceiptUnknown,
                        ),
                    const SizedBox(height: 10),
                    const Divider(height: 1, thickness: 1, color: _rule),
                    const SizedBox(height: 10),
                    _Row(label: 'Date', left: 'Date', right: date, soft: true),
                    _Row(
                      label: 'Reference',
                      left: 'Reference',
                      right: reference,
                      soft: true,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Receipt from Azaman',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _soft, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.left,
    required this.right,
    this.label,
    this.soft = false,
  });

  final String left;
  final String right;
  final String? label;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final color = soft ? AzReceiptCard._soft : AzReceiptCard._ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(left, style: TextStyle(color: color, fontSize: 13.5)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              right,
              key: label == null
                  ? null
                  : ValueKey('receipt-${label!.toLowerCase()}'),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color,
                fontSize: 13.5,
                fontWeight: soft ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
