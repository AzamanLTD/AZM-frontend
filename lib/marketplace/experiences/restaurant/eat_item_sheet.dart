// =============================================================================
// EAT ITEM SHEET — one dish, close up, with its choices and how many.
//
// Photo (Photo Studio cut-out first), name, price, words, then the dish's
// size and add-on groups exactly as the restaurant set them: a group the
// restaurant requires is marked "Required" and blocks Add until chosen; a
// group with a limit says "Up to N" and stops at it. A stepper sets how
// many, and the Add button carries the line total.
//
// Every figure comes from the server's prices: the cedi price plus each
// chosen option's stored cedi delta, times the quantity, in whole pesewas.
// Nothing is converted. A line the server gave no price for says "—" and
// cannot be added. Adding only hands the choices to [EatOrdering]; nothing
// is called ordered here (at a table the kitchen confirms it, and the page
// says so only after the server has).
// =============================================================================

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart'
    show EatSection;
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_portions.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/marketplace/restaurant_native_menu_journey.dart'
    show restaurantSelectionsFor;

/// The most of one dish a single add may carry.
const int eatMaxQuantity = 20;

/// What a configured dish costs, from the server's prices only.
class EatItemQuote {
  const EatItemQuote({this.unitGhs, this.unitUsdc});

  /// The cedi unit price, exact 2dp, or null when the server gave none (or a
  /// chosen option has no stored cedi delta).
  final String? unitGhs;

  /// The USDC unit price (a customer opt-in), or null.
  final double? unitUsdc;

  factory EatItemQuote.of({
    required BusinessProduct product,
    required RestaurantDish? dish,
    required Map<String, String> selections,
  }) {
    if (dish == null) {
      final ghs = AzMoney.ghsExact(product.priceGhs) == null
          ? null
          : ((cediPesewas(product.priceGhs) ?? 0) > 0
                ? product.priceGhs
                : null);
      return EatItemQuote(unitGhs: ghs, unitUsdc: product.knownPriceUsdc);
    }
    final ghs = restaurantEffectiveUnitPriceGhs(
      dish: dish,
      productPriceGhs: product.priceGhs,
      productPriceUsdc: product.priceUsdc,
      selections: selections,
    );
    return EatItemQuote(
      unitGhs: ghs,
      unitUsdc: restaurantEffectiveUnitPrice(
        dish: dish,
        fallbackPrice: product.priceUsdc,
        selections: selections,
      ),
    );
  }

  bool get known => unitGhs != null || (!kReleaseMode && unitUsdc != null);

  /// The line total as printed: cedi when the server priced the dish in
  /// cedi, else the USDC figure the customer opted into, else "—".
  String total(int quantity) {
    final ghs = cediTimes(unitGhs, quantity);
    if (ghs != null) return AzMoney.ghsExact(ghs) ?? '—';
    final usdc = unitUsdc;
    if (!kReleaseMode && usdc != null) {
      return '${AzMoney.amount(usdc * quantity)} USDC';
    }
    return '—';
  }
}

/// Whether the choices so far satisfy the dish: a size when it has sizes,
/// and at least one option in every required group.
bool eatChoicesComplete(
  RestaurantDish? dish,
  String? size,
  Map<String, Set<String>> options,
) {
  if (dish == null) return true;
  if (dish.variants.isNotEmpty && (size == null || size.isEmpty)) return false;
  for (final g in dish.optionGroups) {
    if (g.required && (options[g.id]?.isEmpty ?? true)) return false;
  }
  return true;
}

/// An option's price on its row: its stored cedi delta when the dish is
/// priced in cedi; else its USDC delta, unconverted; nothing when it is free.
String? eatDeltaLabel({
  required double usdcDelta,
  required int? ghsDeltaPesewas,
  required bool cedi,
}) {
  if (cedi && ghsDeltaPesewas != null) {
    return ghsDeltaPesewas == 0 ? null : cediDeltaLabel(ghsDeltaPesewas);
  }
  if (kReleaseMode || usdcDelta == 0) return null;
  return '+${usdcDelta.toStringAsFixed(2)}';
}

/// A shortlist is local to one restaurant visit. It never enters the basket
/// or kitchen until the customer reviews the current menu and presses Add.
enum EatDishAction { shortlist, remove, startOrder, add }

typedef EatDishResult = ({EatDishAction action, EatDishDraft draft});

class EatDishDraft {
  EatDishDraft._({
    required this.businessId,
    required this.productId,
    required this.quantity,
    required this.note,
    required this.total,
    required this.variantId,
    required Map<String, String> selections,
    required Map<String, Set<String>> options,
  }) : selections = Map.unmodifiable(selections),
       options = Map.unmodifiable({
         for (final group in options.entries)
           if (group.value.isNotEmpty)
             group.key: Set<String>.unmodifiable(group.value),
       });

  final String businessId;
  final String productId;
  final int quantity;
  final String? note;
  final String total;
  final String? variantId;
  final Map<String, String> selections;
  final Map<String, Set<String>> options;

  /// A shortlist survives refreshed inventory. Price the same option IDs
  /// against the current menu, or require review when the dish has changed.
  String currentTotal(MenuItemView item) {
    final product = item.product;
    final dish = item.dish;
    if (product.id != productId ||
        product.businessProfileId != businessId ||
        !product.orderable ||
        !item.availableNow ||
        dish?.available == false ||
        (product.stock.left ?? eatMaxQuantity) < quantity) {
      return '—';
    }
    if (dish == null &&
        (variantId != null || options.isNotEmpty || product.hasOptions)) {
      return '—';
    }
    if (dish != null && dish.id != productId) return '—';
    final size = dish?.variants
        .where((v) => v.id == variantId)
        .firstOrNull
        ?.name;
    if (variantId != null && size == null) return '—';
    for (final choice in options.entries) {
      final group = dish?.optionGroups
          .where((g) => g.id == choice.key)
          .firstOrNull;
      if (group == null ||
          group.maxSelection < choice.value.length ||
          !group.options.map((o) => o.id).toSet().containsAll(choice.value)) {
        return '—';
      }
    }
    if (!eatChoicesComplete(dish, size, options)) return '—';
    final quote = EatItemQuote.of(
      product: product,
      dish: dish,
      selections: dish == null
          ? const {}
          : restaurantSelectionsFor(dish, size, options),
    );
    return quote.unitGhs == null ? '—' : quote.total(quantity);
  }
}

Future<EatDishResult?> showEatDishDetail(
  BuildContext context, {
  required MenuItemView item,
  required EatSection section,
  required AzamanColors colors,
  EatDishDraft? saved,
  int guests = 1,
  bool guided = false,
  bool saveOnly = false,
  bool canStartOrder = true,
  String? unavailableReason,
}) {
  final product = item.product;
  final dish = item.dish;
  final missing =
      product.hasOptions &&
      (dish == null || (dish.variants.isEmpty && dish.optionGroups.isEmpty));
  final reason =
      section.unavailableReason(item) ??
      unavailableReason ??
      (!product.orderable || dish?.available == false
          ? 'Not available'
          : missing || (dish != null && dish.id != product.id)
          ? 'Dish choices are unavailable. Reopen the menu and try again.'
          : null);
  return AzamanSheet.showPanel<EatDishResult>(
    context,
    initialFraction: AzSheetGeometry.panelExtendedFraction,
    builder: (_, controller) => EatItemSheet(
      product: product,
      dish: dish,
      icon: section.icon,
      colors: colors,
      scrollController: controller,
      unavailableReason: reason,
      guests: guided ? guests : 1,
      detailStyle: 'editorial',
      sectionTitle: section.title,
      guided: guided,
      canStartOrder: canStartOrder,
      saveOnly: saveOnly,
      saved:
          saved?.productId == product.id &&
              saved?.businessId == product.businessProfileId
          ? saved
          : null,
      onAdd: null,
    ),
  );
}

class EatItemSheet extends StatefulWidget {
  const EatItemSheet({
    super.key,
    required this.product,
    required this.dish,
    required this.icon,
    required this.colors,
    required this.scrollController,
    required this.onAdd,
    this.unavailableReason,
    this.unavailableTag,
    this.atTable = false,
    this.guided = false,
    this.saveOnly = false,
    this.canStartOrder = true,
    this.saved,
    this.sectionTitle,
    this.guests = 1,
    this.detailStyle,
    this.showCalories = false,
  });

  final bool guided;
  final bool saveOnly;
  final bool canStartOrder;
  final String? sectionTitle;
  final EatDishDraft? saved;
  final String? detailStyle;
  final bool showCalories;
  final BusinessProduct product;
  final RestaurantDish? dish;
  final IconData icon;
  final AzamanColors colors;
  final ScrollController scrollController;

  /// Called with the choices, how many, and what the kitchen should know
  /// ("no pepper", or null), when Add is pressed.
  final void Function(
    Map<String, String> selections,
    int quantity,
    String? note,
  )?
  onAdd;

  /// Why the dish cannot be ordered now, in the customer's words; null when
  /// it can.
  final String? unavailableReason;
  final String? unavailableTag;

  /// A table bill is open: Add sends to the kitchen, so the button says so.
  final bool atTable;

  /// Guest 1 is the person ordering. These numbers belong to this meal only.
  final int guests;

  @override
  State<EatItemSheet> createState() => _EatItemSheetState();
}

class _EatItemSheetState extends State<EatItemSheet> {
  bool _returning = false;
  String? _size;
  final Map<String, Set<String>> _options = {};
  int _quantity = 1;
  final _note = TextEditingController();
  List<int>? _split;

  int get _limit =>
      (widget.product.stock.left ?? eatMaxQuantity).clamp(1, eatMaxQuantity);

  @override
  void initState() {
    super.initState();
    final saved = widget.saved;
    if (saved == null) return;
    _quantity = saved.quantity.clamp(1, _limit);
    _note.text = saved.note ?? '';
    // Resolve against today's item by identifier. Never send the old names,
    // totals or options that have since been removed from the menu.
    final dish = widget.dish;
    if (dish == null) return;
    for (final variant in dish.variants) {
      if (variant.id == saved.variantId) _size = variant.name;
    }
    for (final group in dish.optionGroups) {
      final selected = saved.options[group.id];
      if (selected == null) continue;
      final valid = group.options
          .map((o) => o.id)
          .where(selected.contains)
          .toSet();
      if (valid.length <= group.maxSelection) _options[group.id] = valid;
    }
  }

  void _returnDraft(EatDishAction action, EatItemQuote quote) {
    if (_returning || ModalRoute.of(context)?.isCurrent == false) return;
    if (action == EatDishAction.remove) {
      _returning = true;
      Navigator.of(
        context,
      ).pop<EatDishResult>((action: action, draft: widget.saved!));
      return;
    }
    final note = _kitchenNote;
    if (note == null || note.length > 200) return;
    final draft = EatDishDraft._(
      productId: widget.product.id,
      businessId: widget.product.businessProfileId,
      variantId: _dish?.variants.where((v) => v.name == _size).firstOrNull?.id,
      options: _options,
      selections: _selections,
      quantity: _quantity,
      note: note.isEmpty ? null : note,
      total:
          quote.unitGhs == null || !eatChoicesComplete(_dish, _size, _options)
          ? '—'
          : quote.total(_quantity),
    );
    _returning = true;
    Navigator.of(context).pop<EatDishResult>((action: action, draft: draft));
  }

  String? get _kitchenNote {
    final text = _note.text.trim();
    if (widget.guests <= 1) return text;
    final count = widget.guests.clamp(1, 8);
    final split = _split ?? List.generate(count, (i) => i == 0 ? _quantity : 0);
    if (split.length != count ||
        split.any((n) => n < 0) ||
        split.reduce((a, b) => a + b) != _quantity) {
      return null;
    }
    final assignments = [
      for (var i = 0; i < split.length; i++)
        if (split[i] > 0) 'Guest ${i + 1} x ${split[i]}',
    ];
    return [assignments.join(', '), if (text.isNotEmpty) text].join('\n');
  }

  @override
  void didUpdateWidget(EatItemSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.guests <= 1) _split = null;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  RestaurantDish? get _dish => widget.dish;

  Map<String, String> get _selections => _dish == null
      ? const {}
      : restaurantSelectionsFor(_dish!, _size, _options);

  /// Option prices show in cedi only when the dish itself is priced in cedi.
  bool get _cedi => AzMoney.ghsExact(widget.product.priceGhs) != null;

  void _setQuantity(int q) {
    if (q < 1 || q > _limit) {
      AzamanHaptics.warn();
      return;
    }
    AzamanHaptics.selection();
    setState(() => _quantity = q);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final product = widget.product;
    final dish = _dish;
    final reason = widget.unavailableReason;
    final quote = EatItemQuote.of(
      product: product,
      dish: dish,
      selections: _selections,
    );
    final complete = eatChoicesComplete(dish, _size, _options);
    final combined = _kitchenNote;
    final error = combined == null
        ? 'Check that portions match the quantity.'
        : combined.length > 200
        ? 'Shorten your note by ${combined.length - 200} characters.'
        : null;
    final detail = widget.onAdd == null;
    final browsing = detail && !widget.guided;
    final canAdd =
        reason == null &&
        complete &&
        quote.known &&
        error == null &&
        (!detail || quote.unitGhs != null);
    final description = product.description?.trim();
    final facts = [
      if (widget.showCalories && product.calorieCount != null)
        '${product.calorieCount} kcal',
      if (product.preparationMins != null)
        'About ${product.preparationMins} min',
      ...product.tags.where((t) => t.trim().isNotEmpty).take(3),
    ];
    final from = cataloguePriceLabel(product);

    return Padding(
      key: Key('eat-dish-sheet-${product.id}'),
      // The note stays above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              controller: widget.scrollController,
              padding: const EdgeInsets.fromLTRB(
                AzSpace.lg,
                AzSpace.sm,
                AzSpace.lg,
                AzSpace.lg,
              ),
              children: [
                if (widget.sectionTitle case final title?) ...[
                  Text(
                    title,
                    style: AzText.label.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 8),
                ],
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: LayoutBuilder(
                    builder: (context, box) => EatDishPhoto(
                      product: product,
                      icon: widget.icon,
                      colors: c,
                      width: box.maxWidth,
                      height: box.maxHeight,
                      unavailableLabel: reason == null
                          ? null
                          : (widget.unavailableTag ?? reason),
                    ),
                  ),
                ),
                const SizedBox(height: AzSpace.md),
                Text(
                  product.name,
                  style: AzText.titleL.copyWith(
                    fontFamily: switch (widget.detailStyle) {
                      'editorial' => 'DMSerifDisplay',
                      'poster' => 'Anton',
                      _ => AzText.titleL.fontFamily,
                    },
                    fontSize:
                        const [
                          'editorial',
                          'poster',
                        ].contains(widget.detailStyle)
                        ? 30
                        : null,
                    color: c.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reason ?? (quote.known ? from : '—'),
                  key: const Key('eat-item-price'),
                  style: AzText.label.copyWith(
                    color: reason == null ? c.textPrimary : c.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (description != null && description.isNotEmpty) ...[
                  const SizedBox(height: AzSpace.sm),
                  Text(
                    description,
                    style: AzText.body.copyWith(color: c.textSecondary),
                  ),
                ],
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: AzSpace.md),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in facts)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AzRadius.pill),
                            border: Border.all(color: c.divider),
                          ),
                          child: Text(
                            f,
                            style: AzText.caption.copyWith(
                              color: c.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (detail) ...[
                  const SizedBox(height: AzSpace.md),
                  Text(
                    'Ask the restaurant about allergies before ordering.',
                    style: AzText.body.copyWith(color: c.textSecondary),
                  ),
                ],
                if (reason == null && dish != null) ...[
                  if (dish.variants.isNotEmpty) _sizeGroup(dish, c),
                  for (final g in dish.optionGroups) _optionGroup(g, c),
                ],
                if (browsing && reason == null)
                  Row(
                    children: [
                      ..._quantityControls(c),
                      Expanded(
                        child: Text(
                          !complete
                              ? 'Choose required options'
                              : quote.unitGhs == null
                              ? 'Price unavailable'
                              : quote.total(_quantity),
                          key: const Key('eat-preview-total'),
                          style: AzText.label.copyWith(color: c.textPrimary),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                if (reason == null) ...[
                  const SizedBox(height: AzSpace.lg),
                  if (widget.guests > 1) ...[
                    EatPortions(
                      guests: widget.guests,
                      quantity: _quantity,
                      colors: c,
                      onChanged: (split) => setState(() => _split = split),
                    ),
                    const SizedBox(height: AzSpace.md),
                  ],
                  TextField(
                    key: const Key('eat-item-note'),
                    controller: _note,
                    maxLength: 200,
                    maxLengthEnforcement: MaxLengthEnforcement.none,
                    onChanged: (_) => setState(() {}),
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    scrollPadding: const EdgeInsets.only(bottom: 140),
                    style: AzText.body.copyWith(color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Anything the kitchen should know?',
                      hintStyle: AzText.body.copyWith(color: c.textTertiary),
                      counterText: '',
                      errorText: error,
                      errorMaxLines: 3,
                      filled: true,
                      fillColor: c.textPrimary.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AzSpace.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ReportGoodLink(
                    product: product,
                    what: 'dish',
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (browsing && (reason == null || widget.saved != null))
            _shortlistBar(c, quote, error == null)
          else if (reason == null)
            _actionBar(c, quote, canAdd, complete),
        ],
      ),
    );
  }

  Widget _sizeGroup(RestaurantDish dish, AzamanColors c) {
    return _GroupFrame(
      title: 'Size',
      note: 'Required',
      colors: c,
      children: [
        for (final v in dish.variants)
          _OptionRow(
            key: Key('eat-size-${v.id}'),
            label: v.name,
            delta: eatDeltaLabel(
              usdcDelta: v.priceDelta,
              ghsDeltaPesewas: v.priceDeltaGhsPesewas,
              cedi: _cedi,
            ),
            selected: _size == v.name,
            single: true,
            colors: c,
            onTap: () {
              AzamanHaptics.selection();
              setState(() => _size = v.name);
            },
          ),
      ],
    );
  }

  Widget _optionGroup(RestaurantOptionGroup g, AzamanColors c) {
    final chosen = _options.putIfAbsent(g.id, () => <String>{});
    final multi = g.maxSelection > 1;
    return _GroupFrame(
      title: g.name,
      note: g.required
          ? (multi ? 'Required · up to ${g.maxSelection}' : 'Required')
          : (multi ? 'Up to ${g.maxSelection}' : 'Optional'),
      required: g.required,
      done: chosen.isNotEmpty,
      colors: c,
      children: [
        for (final o in g.options)
          _OptionRow(
            key: Key('eat-option-${g.id}-${o.id}'),
            label: o.name,
            delta: eatDeltaLabel(
              usdcDelta: o.priceDelta,
              ghsDeltaPesewas: o.priceDeltaGhsPesewas,
              cedi: _cedi,
            ),
            selected: chosen.contains(o.id),
            single: !multi,
            colors: c,
            onTap: () {
              if (chosen.contains(o.id)) {
                // A required single choice swaps, never empties.
                if (g.required && !multi) return;
                AzamanHaptics.selection();
                setState(() => chosen.remove(o.id));
              } else if (!multi) {
                AzamanHaptics.selection();
                setState(() {
                  chosen
                    ..clear()
                    ..add(o.id);
                });
              } else if (chosen.length < g.maxSelection) {
                AzamanHaptics.selection();
                setState(() => chosen.add(o.id));
              } else {
                AzamanHaptics.warn();
              }
            },
          ),
      ],
    );
  }

  List<Widget> _quantityControls(AzamanColors c) => [
    _StepButton(
      key: const Key('eat-qty-minus'),
      icon: HugeIconsStroke.minusSign,
      tooltip: 'One fewer',
      colors: c,
      onTap: _quantity > 1 ? () => _setQuantity(_quantity - 1) : null,
    ),
    SizedBox(
      width: 40,
      child: Semantics(
        liveRegion: true,
        label: 'Quantity $_quantity',
        child: Text(
          '$_quantity',
          key: const Key('eat-qty'),
          textAlign: TextAlign.center,
          style: AzText.label.copyWith(
            color: c.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    ),
    _StepButton(
      key: const Key('eat-qty-plus'),
      icon: HugeIconsStroke.plusSign,
      tooltip: 'One more',
      colors: c,
      onTap: _quantity < _limit ? () => _setQuantity(_quantity + 1) : null,
    ),
  ];

  Widget _shortlistBar(AzamanColors c, EatItemQuote quote, bool canSave) {
    final saved = widget.saved != null;
    final disabled = widget.unavailableReason != null;
    final canConfigure = !disabled && canSave;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AzSpace.lg, 8, AzSpace.lg, 12),
        child: Row(
          children: [
            if (saved)
              IconButton(
                key: const Key('eat-remove-dish'),
                tooltip: 'Remove from shortlist',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  HugeIconsStroke.minusSignCircle,
                  color: c.textPrimary,
                ),
                onPressed: () => _returnDraft(EatDishAction.remove, quote),
              ),
            if (!disabled) ...[
              Expanded(
                child: TextButton(
                  key: const Key('eat-save-dish'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: c.textPrimary,
                  ),
                  onPressed: canConfigure
                      ? () => _returnDraft(EatDishAction.shortlist, quote)
                      : null,
                  child: Text(
                    widget.saveOnly
                        ? (saved ? 'Update selection' : 'Save for this course')
                        : saved
                        ? 'Update'
                        : 'Shortlist',
                  ),
                ),
              ),
              if (!widget.saveOnly) const SizedBox(width: 6),
              if (!widget.saveOnly)
                Expanded(
                  child: FilledButton(
                    key: const Key('eat-start-order'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: c.textPrimary,
                      foregroundColor: c.background,
                    ),
                    onPressed: canConfigure && widget.canStartOrder
                        ? () => _returnDraft(EatDishAction.startOrder, quote)
                        : null,
                    child: const Text(
                      'Start order',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionBar(
    AzamanColors c,
    EatItemQuote quote,
    bool canAdd,
    bool complete,
  ) {
    final label =
        !quote.known || (widget.onAdd == null && quote.unitGhs == null)
        ? 'Price unavailable'
        : !complete
        ? 'Choose what is required'
        : widget.atTable
        ? 'Send to the kitchen · ${quote.total(_quantity)}'
        : 'Add · ${quote.total(_quantity)}';
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.sm,
          AzSpace.lg,
          AzSpace.md,
        ),
        child: Row(
          children: [
            ..._quantityControls(c),
            const SizedBox(width: AzSpace.md),
            Expanded(
              child: FilledButton(
                key: const Key('eat-dish-add'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.textPrimary,
                  foregroundColor: c.background,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(32),
                  ),
                ),
                onPressed: canAdd
                    ? () {
                        final note = _kitchenNote;
                        if (note == null || note.length > 200) return;
                        if (widget.onAdd == null) {
                          _returnDraft(EatDishAction.add, quote);
                          return;
                        }
                        if (_returning) return;
                        _returning = true;
                        widget.onAdd!(
                          _selections,
                          _quantity,
                          note.isEmpty ? null : note,
                        );
                        Navigator.of(context).pop();
                      }
                    : null,
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupFrame extends StatelessWidget {
  const _GroupFrame({
    required this.title,
    required this.note,
    required this.colors,
    required this.children,
    this.required = false,
    this.done = true,
  });

  final String title;
  final String note;
  final bool required;
  final bool done;
  final AzamanColors colors;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final pending = required && !done;
    return Padding(
      padding: const EdgeInsets.only(top: AzSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AzText.label.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                note,
                style: AzText.caption.copyWith(
                  color: pending ? c.textPrimary : c.textTertiary,
                  fontWeight: pending ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          ...children,
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.label,
    required this.delta,
    required this.selected,
    required this.single,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final String? delta;
  final bool selected;
  final bool single;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Semantics(
      inMutuallyExclusiveGroup: single,
      checked: selected,
      label: delta == null ? label : '$label, $delta',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(
                selected
                    ? (single
                          ? HugeIconsSolid.checkmarkCircle02
                          : HugeIconsSolid.checkmarkSquare02)
                    : (single
                          ? HugeIconsStroke.circle
                          : HugeIconsStroke.square),
                size: 22,
                color: selected ? c.textPrimary : c.textTertiary,
              ),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Text(
                  label,
                  style: AzText.body.copyWith(color: c.textPrimary),
                ),
              ),
              if (delta != null)
                Text(
                  delta!,
                  style: AzText.caption.copyWith(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: tooltip,
      excludeSemantics: true,
      child: Material(
        color: colors.textPrimary.withValues(
          alpha: onTap == null ? 0.04 : 0.08,
        ),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        child: InkWell(
          customBorder: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null ? colors.textTertiary : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
