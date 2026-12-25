// =============================================================================
// Choosing what a story sells, from the business's own shelf: up to five.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/stories/story_selling_today.dart';

/// The items chosen from [business]'s shelf, or null when the member closed
/// the sheet without deciding.
Future<List<StorySaleItem>?> pickStorySale(
  BuildContext context, {
  required BusinessProfile business,
  List<StorySaleItem> chosen = const [],
}) => AzamanSheet.showPanel<List<StorySaleItem>>(
  context,
  // The shelf is what somebody came for: show as much of it as there is room.
  initialFraction: AzSheetGeometry.panelExtendedFraction,
  builder: (_, scroll) =>
      _Picker(business: business, chosen: chosen, scroll: scroll),
);

class _Picker extends ConsumerStatefulWidget {
  const _Picker({
    required this.business,
    required this.chosen,
    required this.scroll,
  });

  final BusinessProfile business;
  final List<StorySaleItem> chosen;
  final ScrollController scroll;

  @override
  ConsumerState<_Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_Picker> {
  late final List<StorySaleItem> _chosen = [...widget.chosen];
  String _find = '';

  bool _has(StorySaleItem item) =>
      _chosen.any((c) => c.kind == item.kind && c.id == item.id);

  void _toggle(StorySaleItem item) {
    AzamanHaptics.selection();
    setState(() {
      _has(item)
          ? _chosen.removeWhere((c) => c.kind == item.kind && c.id == item.id)
          : _chosen.add(item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final shop = widget.business;
    final key = (id: shop.id, bizId: shop.bizId, category: shop.category);
    final shelf = ref.watch(storeShelfProvider(key));
    final words = AzText.body.copyWith(color: colors.textSecondary);
    final full = _chosen.length >= kStorySaleMax;
    final looked = _find.trim().toLowerCase();
    final shown = [
      for (final item in shelf.valueOrNull ?? const <StorySaleItem>[])
        if (item.name.toLowerCase().contains(looked)) item,
    ];

    Widget message(String text, {VoidCallback? again}) => Padding(
      padding: const EdgeInsets.all(AzSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: words),
          if (again != null)
            TextButton(onPressed: again, child: const Text('Try again')),
        ],
      ),
    );

    // The sheet may paint its own surface; tiles need a Material to ink on.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              controller: widget.scroll,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AzSpace.xl,
                    AzSpace.sm,
                    AzSpace.xl,
                    AzSpace.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Which product?',
                          style: AzText.titleL.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AzSpace.xs),
                      Text(
                        'Choose up to $kStorySaleMax. People see today\'s '
                        'price and can buy from the story.',
                        style: words,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AzSpace.sm,
                        ),
                        child: StorySellingTodayNote(businessId: shop.id),
                      ),
                      TextField(
                        key: const ValueKey('sale-find'),
                        onChanged: (text) => setState(() => _find = text),
                        style: AzText.bodyL.copyWith(color: colors.textPrimary),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(HugeIconsStroke.search01),
                          hintText: 'Find by name',
                          filled: true,
                          fillColor: colors.softSurface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (shelf.hasError && !shelf.isLoading)
                  message(
                    'We could not load your shelf.',
                    again: () => ref.invalidate(storeShelfProvider(key)),
                  )
                else if (!shelf.hasValue)
                  const AzLoadingRows()
                else if (shelf.requireValue.isEmpty)
                  message('There is nothing on your public shelf yet.')
                else if (shown.isEmpty)
                  message('Nothing by that name.')
                else
                  for (final item in shown)
                    CheckboxListTile(
                      key: ValueKey('sale-item-${item.id}'),
                      value: _has(item),
                      onChanged: full && !_has(item)
                          ? null
                          : (_) => _toggle(item),
                      activeColor: colors.accent,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AzSpace.xl,
                        vertical: AzSpace.xs,
                      ),
                      secondary: ChatAvatar(
                        imageUrl: item.pictures.firstOrNull,
                        name: item.name,
                        size: 48,
                      ),
                      title: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyL.copyWith(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        [ghsOrDash(item.priceGhs), ?item.detail].join(' · '),
                        style: AzText.bodyS.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                // The second choice: most shops have it on the shelf already.
                if (shelf.hasValue)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AzSpace.xl,
                      vertical: AzSpace.sm,
                    ),
                    child: TextButton.icon(
                      key: const ValueKey('sale-new-product'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: colors.textPrimary,
                      ),
                      onPressed: () async {
                        final made = await pushWithHorizontalTransition<bool>(
                          context,
                          GoodSteps.add(businessId: widget.business.id),
                        );
                        if (made == true && mounted) {
                          ref.invalidate(storeShelfProvider(key));
                        }
                      },
                      icon: const Icon(HugeIconsStroke.add01, size: 20),
                      label: const Text('It is not here yet: add a product'),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AzSpace.xl,
                AzSpace.sm,
                AzSpace.xl,
                AzSpace.md,
              ),
              child: FilledButton(
                key: const ValueKey('sale-done'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _chosen.isEmpty && widget.chosen.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(_chosen),
                child: Text(
                  _chosen.isEmpty
                      ? widget.chosen.isEmpty
                            ? 'Choose a product'
                            : 'Take the products off'
                      : 'Use ${_chosen.length} of $kStorySaleMax',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
