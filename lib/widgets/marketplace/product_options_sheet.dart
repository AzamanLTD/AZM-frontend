// lib/widgets/marketplace/product_options_sheet.dart
// =============================================================================
// Choosing a product's options before it goes in the cart: one choice per
// variant group (Size…), up to the maximum per add-on group, with the price
// updating as you choose. Required groups must be chosen before "Add" is
// enabled — the same rule the server applies at checkout, so a configured
// product is never refused there for a missing option.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/marketplace/store_price.dart'
    show cediDeltaLabel, cediTimes;
import 'package:azaman/models/product_options.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart'
    show storeUsdcLabel;

/// What the customer chose.
class ProductChoice {
  /// The choice's USDC unit price, or null when the product has none.
  final double? unitPrice;

  /// The choice's exact cedi unit price, or null when it is not known.
  final String? unitPriceGhs;
  final Map<String, String> variants;
  final int quantity;

  const ProductChoice({
    required this.variants,
    this.unitPrice,
    required this.quantity,
    this.unitPriceGhs,
  });
}

class ProductOptionsSheet extends ConsumerStatefulWidget {
  final BusinessProduct product;

  /// The word on the button, before the total.
  final String actionLabel;

  const ProductOptionsSheet({
    super.key,
    required this.product,
    this.actionLabel = 'Add',
  });

  static Future<ProductChoice?> show(
    BuildContext context, {
    required BusinessProduct product,
    String actionLabel = 'Add',
  }) {
    return showModalBottomSheet<ProductChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          ProductOptionsSheet(product: product, actionLabel: actionLabel),
    );
  }

  @override
  ConsumerState<ProductOptionsSheet> createState() =>
      _ProductOptionsSheetState();
}

class _ProductOptionsSheetState extends ConsumerState<ProductOptionsSheet> {
  final OptionSelection _selection = {};
  int _quantity = 1;

  List<ProductOptionGroup> get _groups => widget.product.optionGroups;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final unit = configuredUnitPrice(
      widget.product.priceUsdc,
      _groups,
      _selection,
    );
    // Cedi leads when it is known exactly: the server's cedi price plus the
    // chosen options' stored cedi deltas. Otherwise USDC, as before.
    final unitGhs = configuredUnitPriceGhs(
      widget.product.priceGhs,
      _groups,
      _selection,
    );
    // A choice with no price in either currency is not added: the sheet says
    // so rather than pricing it at its options alone or 0.
    final left = ref
        .watch(cartProvider)
        .remainingStock(
          widget.product.businessProfileId,
          widget.product.id,
          widget.product.stock.left,
          widget.product.stock.choices,
          selectionAsVariants(_selection),
        );
    final problem =
        (left != null && _quantity > left
            ? (left == 0
                  ? widget.product.stock.soldOutFor(
                          selectionAsVariants(_selection),
                        )
                        ? 'Sold out'
                        : 'All available units in bag'
                  : 'Only $left more available')
            : null) ??
        optionSelectionProblem(_groups, _selection) ??
        (unit == null && unitGhs == null ? 'Price unavailable' : null);
    final baseGhs = AzMoney.ghsExact(widget.product.priceGhs);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AzRadius.sheetTop,
      ),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.product.name,
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  baseGhs != null
                      ? _groups.isEmpty
                            ? baseGhs
                            : 'From $baseGhs'
                      : widget.product.priceUsdc != null
                      ? 'From ${storeUsdcLabel(widget.product.priceUsdc!)}'
                      : 'Price unavailable',
                  style: AzText.bodyS.copyWith(color: colors.textSecondary),
                ),
                ProductOptionPicker(
                  groups: _groups,
                  selection: _selection,
                  showCedis: baseGhs != null,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'One fewer',
                      key: const ValueKey('option-qty-minus'),
                      onPressed: _quantity > 1
                          ? () => setState(() => _quantity--)
                          : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    Text(
                      '$_quantity',
                      style: AzText.title.copyWith(color: colors.textPrimary),
                    ),
                    IconButton(
                      tooltip: 'One more',
                      key: const ValueKey('option-qty-plus'),
                      onPressed:
                          _quantity < 99 && (left == null || _quantity < left)
                          ? () => setState(() => _quantity++)
                          : null,
                      icon: const Icon(Icons.add_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('option-add'),
                        onPressed: problem == null
                            ? () => Navigator.of(context).pop(
                                ProductChoice(
                                  unitPrice: unit,
                                  unitPriceGhs: unitGhs,
                                  variants: selectionAsVariants(_selection),
                                  quantity: _quantity,
                                ),
                              )
                            : null,
                        child: Text(
                          problem ??
                              '${widget.actionLabel} · ${AzMoney.ghsExact(cediTimes(unitGhs, _quantity)) ?? storeUsdcLabel(double.parse((unit! * _quantity).toStringAsFixed(6)))}',
                          style: AzText.button,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sizes, colours and extras of a product. It changes [selection] and says
/// so; the page around it decides what the choice costs and whether it is
/// complete.
class ProductOptionPicker extends ConsumerWidget {
  const ProductOptionPicker({
    super.key,
    required this.groups,
    required this.selection,
    required this.showCedis,
    required this.onChanged,
    this.fill,
  });

  /// The colour of a chosen option, such as the shop's own; the theme's
  /// without one.
  final Color? fill;

  final List<ProductOptionGroup> groups;
  final OptionSelection selection;

  /// Whether the product has a cedi price, so extras are shown in cedis.
  final bool showCedis;
  final VoidCallback onChanged;

  void _toggle(ProductOptionGroup g, ProductOption o) {
    final chosen = [...(selection[g.name] ?? const <String>[])];
    if (g.single) {
      // A required single choice can be changed, not cleared.
      if (chosen.contains(o.name)) {
        if (!g.required) chosen.clear();
      } else {
        chosen
          ..clear()
          ..add(o.name);
      }
    } else if (chosen.contains(o.name)) {
      chosen.remove(o.name);
    } else if (chosen.length < g.maxSelection) {
      chosen.add(o.name);
    }
    selection[g.name] = chosen;
    onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final g in groups) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  g.name.toUpperCase(),
                  style: AzText.eyebrow.copyWith(color: colors.textTertiary),
                ),
              ),
              Text(
                g.required
                    ? 'Required'
                    : (g.single ? 'Optional' : 'Up to ${g.maxSelection}'),
                style: AzText.caption.copyWith(color: colors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in g.options)
                ChoiceChip(
                  key: ValueKey('option-${g.name}-${o.name}'),
                  selected: (selection[g.name] ?? const []).contains(o.name),
                  onSelected: (_) => _toggle(g, o),
                  backgroundColor: fill == null ? null : colors.softSurface,
                  selectedColor: fill,
                  showCheckmark: fill == null,
                  side: fill == null ? null : BorderSide.none,
                  labelStyle: fill == null
                      ? null
                      : AzText.bodyL.copyWith(
                          color:
                              (selection[g.name] ?? const []).contains(o.name)
                              ? merchantInk(fill!)
                              : colors.textPrimary,
                        ),
                  label: Text(
                    showCedis && o.priceDeltaGhsPesewas != null
                        ? (o.priceDeltaGhsPesewas == 0
                              ? o.name
                              : '${o.name} · ${cediDeltaLabel(o.priceDeltaGhsPesewas!)}')
                        : o.priceDelta == 0
                        ? o.name
                        : '${o.name} · ${o.priceDelta > 0 ? '+' : '−'}${storeUsdcLabel(o.priceDelta.abs())}',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
