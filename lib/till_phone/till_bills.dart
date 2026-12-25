// lib/till_phone/till_bills.dart
// =============================================================================
// WHAT A TILL LEAVES IN "BILLS": the basket being rung up now, every receipt
// this person keeps, and the button that shows their code.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "Show my code", only while there is a till that would take it.
class ShowMyCode extends ConsumerWidget {
  const ShowMyCode({
    super.key,
    required this.ink,
    this.padding = EdgeInsets.zero,
  });
  final Color ink;

  /// Around the button, and gone with it.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      !ref.watch(tillNowProvider.select((now) => now.codes))
      ? const SizedBox.shrink()
      : Padding(
          padding: padding,
          child: AzPaperButton(
            key: const ValueKey('show-my-code'),
            label: 'Show my code at a till',
            icon: HugeIconsStroke.qrCode,
            colour: ink,
            onTap: () => context.push(AzRoutes.shoppingCode),
          ),
        );
}

/// "December", or "December 2025" for another year.
String monthTitle(DateTime at, DateTime now) =>
    DateFormat(at.year == now.year ? 'MMMM' : 'MMMM yyyy').format(at);

class BillsTitle extends StatelessWidget {
  const BillsTitle(this.text, {super.key, required this.tone});
  final String text;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AzText.bodyS.copyWith(
          color: tone.page.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Looks among the receipts and bills by the shop's name or the number.
class BillsSearch extends StatelessWidget {
  const BillsSearch({
    super.key,
    required this.controller,
    required this.tone,
    required this.onChanged,
  });

  final TextEditingController controller;
  final AzTwoTone tone;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = tone.page;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: ShapeDecoration(color: c.card, shape: activitySquircle(48)),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(HugeIconsStroke.search01, size: 19, color: c.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('bills-search'),
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(color: c.textPrimary, fontSize: 15),
              cursorColor: c.textPrimary,
              decoration: InputDecoration(
                hintText: 'Shop or receipt number',
                hintStyle: TextStyle(color: c.textSecondary, fontSize: 15),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (controller.text.isEmpty)
            const SizedBox(width: 16)
          else
            IconButton(
              tooltip: 'Clear',
              icon: Icon(
                HugeIconsStroke.cancel01,
                size: 17,
                color: c.textSecondary,
              ),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
        ],
      ),
    );
  }
}

/// The basket a cashier is ringing up for them at this moment.
class HappeningNowTile extends StatelessWidget {
  const HappeningNowTile({super.key, required this.basket, required this.tone});
  final TillBasket basket;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final asked = basket.stage == BasketStage.asking;
    return _Tile(
      key: ValueKey('till-now-${basket.id}'),
      tone: tone,
      shop: basket.shop,
      under: asked
          ? 'Are you at their till now?'
          : basket.count == 0
          ? 'The first item is on its way'
          : '${basket.count} ${basket.count == 1 ? 'item' : 'items'} so far',
      amount: asked || basket.count == 0 ? null : cedis(basket.total),
      onTap: () => context.push(AzRoutes.tillBasket(basket.id)),
    );
  }
}

class ReceiptTile extends StatelessWidget {
  const ReceiptTile({super.key, required this.receipt, required this.tone});
  final ReceiptRow receipt;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => _Tile(
    key: ValueKey('till-receipt-${receipt.orderId}'),
    tone: tone,
    shop: receipt.shop,
    under: receipt.at == null
        ? 'Receipt'
        : DateFormat('d MMM, HH:mm').format(receipt.at!),
    amount: cedis(receipt.total),
    word: receipt.shop.testing
        ? 'Test'
        : receipt.takenBack
        ? 'Taken back'
        : 'Paid',
    gone: receipt.takenBack,
    onTap: () => context.push(AzRoutes.tillReceipt(receipt.orderId)),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.tone,
    required this.shop,
    required this.under,
    required this.onTap,
    this.amount,
    this.word,
    this.gone = false,
  });

  final AzTwoTone tone;
  final TillShop shop;
  final String under;
  final String? amount;
  final String? word;
  final bool gone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = tone.page;
    return MergeSemantics(
      child: Material(
        color: c.card,
        shape: activitySquircle(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                NameFace(name: shop.name ?? 'Shop', size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shop.name ?? '—',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      if (shop.testing) ...[
                        const SizedBox(height: 4),
                        TestingTag(ink: c.textPrimary),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        under,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (amount != null) ...[
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        amount!,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AzText.tabular,
                          decoration: gone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (word != null)
                        Text(
                          word!,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
