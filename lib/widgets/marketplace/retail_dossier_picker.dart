import 'package:flutter/material.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/marketplace/experiences/retail/retail_variant_swatches.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/marketplace/retail_tray_commit.dart';

/// Interactive controls for a product dossier. The source stage remains the
/// presentation owner; cart mutation stays behind retailCommitToTray.
class RetailDossierPicker extends ConsumerStatefulWidget {
  final RetailProduct product;
  final String businessProfileId;
  final String businessName;

  /// The shop is one of Azaman's own testing businesses.
  final bool isTesting;

  const RetailDossierPicker({
    super.key,
    required this.product,
    required this.businessProfileId,
    required this.businessName,
    this.isTesting = false,
  });

  @override
  ConsumerState<RetailDossierPicker> createState() =>
      _RetailDossierPickerState();
}

class _RetailDossierPickerState extends ConsumerState<RetailDossierPicker> {
  final Map<String, String> _selections = {};
  int _quantity = 1;

  bool get _allVariantsSelected =>
      widget.product.variants.keys.every(_selections.containsKey);

  List<String> _variantValues(dynamic raw) {
    if (raw is List) {
      return raw
          .map((value) => value.toString())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
    }
    final value = raw?.toString() ?? '';
    return value.isEmpty ? const <String>[] : <String>[value];
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((theme) => theme.colors));
    final hasVariants = widget.product.variants.isNotEmpty;
    // An unknown price is not zero — never commit it to the tray.
    final left = ref
        .watch(cartProvider)
        .remainingStock(
          widget.businessProfileId,
          widget.product.id,
          widget.product.stock.left,
          widget.product.stock.choices,
          _selections,
        );
    final canAdd =
        (left == null || _quantity <= left) &&
        widget.product.canEnterTray &&
        (!hasVariants || _allVariantsSelected) &&
        _quantity > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in widget.product.variants.entries)
          RetailVariantSwatches(
            keyName: entry.key,
            values: _variantValues(entry.value),
            selected: _selections[entry.key],
            colors: colors,
            onSelected: (value) =>
                setState(() => _selections[entry.key] = value),
          ),
        if (hasVariants) const SizedBox(height: AzSpace.sm),
        Row(
          children: [
            Text(
              'Quantity',
              style: AzText.label.copyWith(color: colors.textSecondary),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Decrease quantity',
              onPressed: _quantity > 1
                  ? () => setState(() => _quantity--)
                  : null,
              icon: Icon(
                HugeIconsStroke.minusSign,
                size: 18,
                color: _quantity > 1 ? colors.textSecondary : colors.divider,
              ),
            ),
            AnimatedSwitcher(
              duration: MotionTokens.microInteraction,
              child: Text(
                '$_quantity',
                key: ValueKey<int>(_quantity),
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
            ),
            IconButton(
              tooltip: 'Increase quantity',
              onPressed: (left == null || _quantity < left)
                  ? () => setState(() => _quantity++)
                  : null,
              icon: Icon(
                HugeIconsStroke.plusSign,
                size: 18,
                color: colors.accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.md),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: canAdd
                ? () async {
                    final added = await retailCommitToTray(
                      context,
                      ref,
                      businessProfileId: widget.businessProfileId,
                      businessName: widget.businessName,
                      isTesting: widget.isTesting,
                      product: widget.product,
                      variants: Map<String, String>.unmodifiable(_selections),
                      quantity: _quantity,
                    );
                    if (added && context.mounted) Navigator.of(context).pop();
                  }
                : null,
            icon: const Icon(HugeIconsStroke.shoppingBag01, size: 18),
            label: Text(
              left == 0
                  ? widget.product.stock.soldOutFor(_selections)
                        ? 'Sold out'
                        : 'All available units in bag'
                  : widget.product.addLabel,
            ),
          ),
        ),
      ],
    );
  }
}
