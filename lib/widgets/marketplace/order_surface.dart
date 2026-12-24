// lib/widgets/marketplace/order_surface.dart
// =============================================================================
// The one surface an order is placed on.
//
// The basket page itself carries the person from review, to sending, to the
// answer: nothing opens on top of it. These are the parts it shows once the
// order leaves the basket: what is happening now (upper tone), and the order
// as it was sent (lower tone).
//
// The words follow the server. While there is no answer the page says so, and
// an answer that never came is said to be unknown, never done and never
// refused.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// What is happening to the order: a mark, one line, and what it means.
/// Read out by a screen reader each time it changes.
class OrderSurfaceHeadline extends StatelessWidget {
  const OrderSurfaceHeadline({
    super.key,
    required this.tone,
    required this.mark,
    required this.title,
    required this.body,
    this.detail,
  });

  final AzTwoTone tone;
  final Widget mark;
  final String title;
  final String body;

  /// A short fact between the two ("2 items from Kofi Bakery").
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final soft = tone.upper.textSecondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      child: Column(
        children: [
          SizedBox(height: 96, child: Center(child: mark)),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AzText.display.copyWith(
                    color: tone.upper.textPrimary,
                    fontSize: 24,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    detail!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: soft,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.4, color: soft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The mark while there is no server answer yet: it turns, or stands still
/// when the person asked for less motion.
class OrderWaitingMark extends StatelessWidget {
  const OrderWaitingMark({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Icon(HugeIconsStroke.hourglass, size: 40, color: color);
    }
    return AzTurning(size: 40, color: color);
  }
}

/// A mark on a soft disc, for every answer that is not a confirmed payment
/// (that one is the Seal).
class OrderStateMark extends StatelessWidget {
  const OrderStateMark({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 72,
    height: 72,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: color, size: 38),
  );
}

/// The order as it was sent: its lines, its total and its reference. Unknown
/// figures are a dash.
class OrderSurfaceLines extends StatelessWidget {
  const OrderSurfaceLines({
    super.key,
    required this.tone,
    required this.basket,
    required this.total,
    required this.hideUsdc,
    this.fee,
    this.totalWord = 'Total',
    this.orderRef,
    this.style,
  });

  final AzTwoTone tone;
  final CartState basket;
  final String? total;

  /// The Azaman fee, when [total] includes one.
  final String? fee;

  /// 'Paid' once the server confirmed the payment.
  final String totalWord;

  /// An order paid outside Azaman is in cedis only.
  final bool hideUsdc;
  final String? orderRef;

  /// The store's own receipt style ('ticket', 'note' or 'classic'), once the
  /// order exists; null before that.
  final String? style;

  String _lineTotal(CartItem item) {
    if (item.lineTotalGhs != null) {
      return AzMoney.ghsExact(item.lineTotalGhs) ?? '—';
    }
    if (!hideUsdc && item.lineTotal != null) {
      return '${AzMoney.amount(item.lineTotal!)} USDC';
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final store = basket.businessName ?? 'the store';
    Widget row(
      String label,
      String value, {
      bool strong = false,
      int? quantity,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quantity != null) ...[
            Text(
              '$quantity ×',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 16 : 14,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
                color: strong ? ink : soft,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: strong ? 16 : 14,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tone.lowerCard,
        borderRadius: BorderRadius.circular(switch (style) {
          'ticket' => 4,
          'note' => 32,
          _ => 20,
        }),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (style == 'note')
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                'Thank you from $store',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'DMSerifDisplay',
                  fontSize: 22,
                  color: ink,
                ),
              ),
            ),
          if (style == 'ticket') ...[
            Text(
              store,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w800, color: ink),
            ),
            Divider(height: 24, color: tone.lowerTrack),
          ],
          for (final item in basket.items)
            row(item.name, _lineTotal(item), quantity: item.quantity),
          Divider(height: 22, color: tone.lowerTrack),
          if (fee != null) row('Azaman fee', fee!),
          row(totalWord, total ?? '—', strong: true),
          if (orderRef != null) row('Order', orderRef!),
        ],
      ),
    );
  }
}
