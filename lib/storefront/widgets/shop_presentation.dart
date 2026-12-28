// =============================================================================
// SHOP PRESENTATION — the six layouts a shop can publish.
//
//   lookbook   a campaign cover that opens into a story of the collection
//   aisles     departments down the side, the chosen one's shelves beside them
//   drop       one launch in heavy type, then a numbered release rail
//   catalogue  a searchable, sortable index of names and prices
//   spotlight  one object on a stage, changed with arrows, a swipe or thumbs
//   boutique   collage boards with a paper price tag on every piece
//
// The presentation only arranges. Names, prices, stock and photos come from
// the live products it is given. Every active product can be reached in every
// layout: the ones the shop picked come first, the rest follow, and a sold-out
// product stays in place, marked.
//
// A shop may also publish detail styling: where the price sits, the face of the
// headings, a label on each product and how photos are cut. Without it every
// layout keeps its own look. A price is only placed on a photo that exists and
// is wide enough to carry it; otherwise it is printed with the name.
//
// The widget is an ordinary box for a vertical scroll view. It paints its own
// paper and wash, so it can run edge to edge.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

import 'package:azaman/storefront/widgets/store_detail_style.dart';

import '../models/store_presentation.dart';
import 'component_store.dart';

class ShopPresentation extends StatelessWidget {
  static Color headerFill(
    BuildContext context,
    StorePresentation design,
    Color brand,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tone = _tone(design.palette, brand);
    return switch (design.template) {
      'drop' => tone,
      'catalogue' || 'lookbook' => _paper(dark),
      _ => _wash(design.palette, dark, tone),
    };
  }

  const ShopPresentation({
    super.key,
    required this.presentation,
    required this.products,
    required this.onOpen,
    required this.brand,
    required this.storeName,
    this.branch,
    this.componentBrand,
    this.onCart,
    this.sectionNames = const {},
  });

  final StorePresentation presentation;

  /// The shop's live products, in the shop's own order.
  final List<BusinessProduct> products;
  final ValueChanged<BusinessProduct> onOpen;

  /// The shop's colour, used when the published palette is `brand`. It is
  /// darkened only as far as white words on it need.
  final Color brand;
  final String storeName;
  final String? branch;
  final Color? componentBrand;
  final VoidCallback? onCart;

  /// Catalogue section names by id, for the departments of `aisles`. A product
  /// outside them falls back to its own category.
  final Map<String, String> sectionNames;

  @override
  Widget build(BuildContext context) {
    final items = presentation.ordered(
      products.where((p) => p.isActive),
      (p) => p.id,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.hasBoundedWidth
            ? box.maxWidth
            : MediaQuery.sizeOf(context).width;
        final s = _Shop.of(context, this, items, width);
        if (presentation.components != null && items.isNotEmpty) {
          return ComponentStore(
            componentBrand: componentBrand,
            design: presentation,
            products: items,
            name: storeName,
            branch: branch,
            onCart: onCart,
            category: s.categoryOf,
            onOpen: onOpen,
            eat: false,
          );
        }
        return Material(
          color: s.paper,
          child: SizedBox(
            width: width,
            child: items.isEmpty
                ? _Empty(s)
                : switch (presentation.template) {
                    'lookbook' => _Lookbook(s),
                    'aisles' => _Aisles(s),
                    'drop' => _Drop(s),
                    'spotlight' => _Spotlight(s),
                    'boutique' => _Boutique(s),
                    _ => _Catalogue(s),
                  },
          ),
        );
      },
    );
  }
}

// ── Shared look ──────────────────────────────────────────────────────────────

const _tones = {
  'ink': Color(0xFF202330),
  'clay': Color(0xFF883619),
  'forest': Color(0xFF12483C),
  'plum': Color(0xFF64234D),
  'ocean': Color(0xFF174C72),
};

const _washes = {
  'ink': Color(0xFFE4E4EB),
  'clay': Color(0xFFFAE4CF),
  'forest': Color(0xFFDFEDE6),
  'plum': Color(0xFFF5E3ED),
  'ocean': Color(0xFFE2EDF5),
};

Color _tone(String palette, Color brand) =>
    _tones[palette] ??
    _readable(
      brand.withValues(alpha: 1),
      on: Colors.white,
      towards: Colors.black,
    );

Color _paper(bool dark) =>
    dark ? const Color(0xFF151716) : const Color(0xFFFAF9F6);

Color _wash(String palette, bool dark, Color tone) => dark
    ? Color.lerp(_paper(dark), tone, 0.4)!
    : _washes[palette] ?? Color.lerp(Colors.white, tone, 0.12)!;

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// [color], moved only as far [towards] the other as it takes to read [on] it.
Color _readable(Color color, {required Color on, required Color towards}) {
  for (var i = 0; i < 20; i++) {
    final c = Color.lerp(color, towards, i / 20)!;
    if (_contrast(c, on) >= 4.5) return c;
  }
  return towards;
}

/// Where a styled product prints its price.
enum _PriceAt {
  /// On the picture, by [storePhoto].
  photo,

  /// At the end of the name's line.
  beside,

  /// Straight under the name.
  under,

  /// After everything else.
  last,
}

/// Everything a layout needs: the products in order, the merchant's settings
/// resolved to colours and sizes, and the room there is.
class _Shop {
  const _Shop({
    required this.view,
    required this.items,
    required this.width,
    required this.scale,
    required this.paper,
    required this.ink,
    required this.quiet,
    required this.tone,
    required this.wash,
    required this.accent,
  });

  factory _Shop.of(
    BuildContext context,
    ShopPresentation view,
    List<BusinessProduct> items,
    double width,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = view.presentation.palette;
    final tone = _tone(palette, view.brand);
    final paper = _paper(dark);
    final wash = _wash(palette, dark, tone);
    return _Shop(
      view: view,
      items: items,
      width: width,
      scale: MediaQuery.textScalerOf(context).scale(16) / 16,
      paper: paper,
      ink: dark ? const Color(0xFFF3F2EE) : const Color(0xFF20231F),
      quiet: dark ? const Color(0xFFC6CAC5) : const Color(0xFF555B55),
      tone: tone,
      wash: wash,
      accent: dark
          ? _readable(tone, on: wash, towards: Colors.white)
          : _readable(tone, on: wash, towards: Colors.black),
    );
  }

  final ShopPresentation view;
  final List<BusinessProduct> items;
  final double width, scale;
  final Color paper, ink, quiet, tone, wash, accent;

  StorePresentation get design => view.presentation;
  bool get describes => design.showDescription;

  /// Null while the shop has published no detail styling.
  StoreStyling? get styling => design.styling;
  bool get hidesPhotos => styling?.photo == 'hidden';

  /// Where [p]'s price goes when its photo is [width] wide.
  _PriceAt priceAt(BusinessProduct p, double width) => switch (styling?.price) {
    'aligned' => _PriceAt.beside,
    'below' => _PriceAt.last,
    'tag' || 'overlay'
        when !hidesPhotos && _hasPhoto(p) && width >= 120 * scale =>
      _PriceAt.photo,
    _ => _PriceAt.under,
  };

  /// A photo with the shop's edges, and [price] on it when given. [on] is the
  /// colour the photo lies on.
  Widget framed(Widget photo, {required Color on, String? price}) =>
      storePhoto(child: photo, styling: styling, paper: on, price: price);

  /// A product keeps its number when the list is filtered or sorted.
  Widget labelFor(BusinessProduct p, Color ink) => storeLabel(
    styling: styling,
    category: categoryOf(p) ?? '',
    index: items.indexOf(p),
    ink: ink,
  );

  TextStyle title(TextStyle base) => storeHeading(base, styling);

  /// The shop's own section name, else the product's category in words.
  String? categoryOf(BusinessProduct p) {
    final section = view.sectionNames[p.catalogSectionId]?.trim();
    if (section != null && section.isNotEmpty) return section;
    final raw = p.category?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (raw != raw.toUpperCase()) return raw;
    // A stored code such as HOME_LIVING, said as words.
    final words = raw.replaceAll('_', ' ').toLowerCase();
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Words are large enough that side-by-side text stops working on a phone.
  bool get largeText => scale > 1.35 && width < 560;

  double get gap => design.density == 'compact' ? 9 : 16;
  double get ratio => switch (design.media) {
    'portrait' => 4 / 5,
    'landscape' => 4 / 3,
    _ => 1,
  };
  Color get line => ink.withValues(alpha: 0.16);

  int columnsFor(double width) {
    if (largeText) return 1;
    if (width >= 840) return 4;
    return width >= 520 ? 3 : 2;
  }

  String heading(String fallback) {
    final own = design.heading.trim();
    return own.isEmpty ? fallback : own;
  }

  TextStyle sans(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w400,
    double height = 1.35,
    double spacing = 0,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    color: color ?? ink,
    fontWeight: weight,
    height: height,
    letterSpacing: spacing,
  );

  TextStyle serif(double size, {Color? color}) => TextStyle(
    fontFamily: 'serif',
    fontFamilyFallback: const ['Georgia', 'Times New Roman'],
    fontSize: size,
    color: color ?? ink,
    height: 1.06,
    letterSpacing: -size * 0.03,
  );
}

String? _descriptionOf(BusinessProduct p) {
  final text = p.description?.trim() ?? '';
  return text.isEmpty ? null : text;
}

String _priceOf(BusinessProduct p) => cataloguePriceLabel(p);

/// What the price was and until when, under the price while an offer is on.
Widget? _offerOf(BusinessProduct p, Color color, double size) {
  final offer = _soldOut(p) ? null : p.offerNow;
  return offer == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 3),
          child: OfferNote(offer, color: color, fontSize: size),
        );
}

bool _hasPhoto(BusinessProduct p) =>
    (p.primaryImage?.trim() ?? '').isNotEmpty || (p.cutoutUrl ?? '').isNotEmpty;

String _actionOf(BusinessProduct p) =>
    p.hasOptions && !_soldOut(p) ? 'See options' : 'View item';

bool _soldOut(BusinessProduct p) => p.soldOut || p.stock.soldOut;

/// The stock line, also for a product only marked unavailable by hand.
ProductStock _stockOf(BusinessProduct p) => p.soldOut && !p.stock.soldOut
    ? const ProductStock(state: StockState.soldOut)
    : p.stock;

/// Display type is already large; it grows with the reader's setting, but not
/// so far that a single word no longer fits the page.
class _Title extends StatelessWidget {
  const _Title(this.text, this.style);

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: style,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.s, this.text, {this.color});

  final _Shop s;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: s.sans(
      11,
      color: color ?? s.quiet,
      weight: FontWeight.w700,
      spacing: 1.1,
    ),
  );
}

/// One press target: at least 48 high, ink above whatever it covers, and one
/// spoken label in place of its parts.
class _Tap extends StatelessWidget {
  const _Tap({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.selected,
    this.radius = 0,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final bool? selected;
  final double radius;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    selected: selected,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(radius),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A product as one press target.
class _Item extends StatelessWidget {
  const _Item(
    this.s,
    this.product, {
    super.key,
    this.heading,
    required this.child,
  });

  final _Shop s;
  final BusinessProduct product;

  /// The page heading, when it is printed inside this target.
  final String? heading;
  final Widget child;

  @override
  Widget build(BuildContext context) => _Tap(
    label: [
      ?heading,
      product.name,
      _priceOf(product),
      if (!_soldOut(product)) ?product.offerNow?.line(),
      ?_stockOf(product).shelfNote,
      if (s.styling?.label == 'category') ?s.categoryOf(product),
      if (s.describes) ?_descriptionOf(product),
    ].join(', '),
    onTap: () => s.view.onOpen(product),
    child: child,
  );
}

class _Pill extends StatelessWidget {
  const _Pill(
    this.s,
    this.text, {
    super.key,
    this.selected,
    required this.onTap,
  });

  final _Shop s;
  final String text;

  /// Null for a plain action, which is neither chosen nor unchosen.
  final bool? selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Tap(
    label: text,
    selected: selected,
    onTap: onTap,
    radius: 14,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: selected == true ? s.tone : s.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected == true ? s.accent : s.line),
      ),
      child: Text(
        text,
        style: s.sans(
          13,
          color: selected == true ? Colors.white : s.ink,
          weight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// The product's photo filling its box, or its first letter when there is no
/// photo to show. [cutout] prefers the background-free picture.
class _Photo extends StatelessWidget {
  const _Photo(this.s, this.product, {this.cutout = false, this.radius = 0});

  final _Shop s;
  final BusinessProduct product;
  final bool cutout;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final photo = product.primaryImage?.trim() ?? '';
    final alone = product.cutoutUrl ?? '';
    final useAlone = alone.isNotEmpty && (cutout || photo.isEmpty);
    final url = useAlone ? alone : photo;
    final name = product.name.trim();
    final blank = ColoredBox(
      color: s.wash,
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.42,
          heightFactor: 0.42,
          child: FittedBox(
            child: name.isEmpty
                ? Icon(HugeIconsStroke.image01, color: s.accent)
                : Text(
                    name.characters.first.toUpperCase(),
                    textScaler: TextScaler.noScaling,
                    style: s.serif(60, color: s.accent),
                  ),
          ),
        ),
      ),
    );
    final picture = url.isEmpty
        ? blank
        : ColoredBox(
            color: s.wash,
            child: AzamanNetworkImage(
              imageUrl: url,
              fit: useAlone || s.styling?.photo == 'whole'
                  ? BoxFit.contain
                  : BoxFit.cover,
              placeholder: (_, _) => ColoredBox(color: s.wash),
              errorWidget: (_, _, _) => blank,
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Opacity(
        opacity: _soldOut(product) ? 0.5 : 1,
        child: SizedBox.expand(child: picture),
      ),
    );
  }
}

/// Name, price, stock and (when the shop wants it) the description.
class _Words extends StatelessWidget {
  const _Words(this.s, this.product);

  final _Shop s;
  final BusinessProduct product;

  @override
  Widget build(BuildContext context) {
    final description = s.describes ? _descriptionOf(product) : null;
    final stock = _stockOf(product);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          product.name,
          maxLines: s.largeText ? 4 : 2,
          overflow: TextOverflow.ellipsis,
          style: s.sans(13, weight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(_priceOf(product), style: s.sans(13)),
        ?_offerOf(product, s.quiet, 12),
        if (stock.shelfNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: StockNote(stock: stock, quietColor: s.quiet, fontSize: 12),
          ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              description,
              maxLines: s.largeText ? 4 : 2,
              overflow: TextOverflow.ellipsis,
              style: s.sans(12, color: s.quiet),
            ),
          ),
      ],
    );
  }
}

/// The words of a product in a shop with detail styling: its label, name,
/// stock and description, with the price where the shop wants it.
class _StyledWords extends StatelessWidget {
  const _StyledWords(
    this.s,
    this.product, {
    required this.at,
    required this.name,
    required this.price,
    this.ink,
    this.quiet,
    this.small = 12,
    this.nameLines,
    this.textLines,
    this.nameScaler,
  });

  final _Shop s;
  final BusinessProduct product;

  /// [_PriceAt.photo] when the price is printed elsewhere.
  final _PriceAt at;
  final TextStyle name, price;
  final Color? ink, quiet;

  /// Size of the stock line and the description.
  final double small;
  final int? nameLines, textLines;
  final TextScaler? nameScaler;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final description = s.describes ? _descriptionOf(product) : null;
      final stock = _stockOf(product);
      final title = Text(
        product.name,
        maxLines: nameLines,
        overflow: nameLines == null ? null : TextOverflow.ellipsis,
        style: name,
        textScaler: nameScaler,
      );
      Text cost([TextAlign align = TextAlign.start]) => Text(
        _priceOf(product),
        textAlign: align,
        style: price.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
      // A narrow card keeps the name whole and ends the price at the same
      // edge on a line of its own, so prices still line up down a column.
      final room = box.maxWidth >= 240 * s.scale;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          s.labelFor(product, ink ?? s.ink),
          if (at == _PriceAt.beside && room)
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: title),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45),
                  child: cost(TextAlign.end),
                ),
              ],
            )
          else ...[
            title,
            if (at == _PriceAt.beside || at == _PriceAt.under) ...[
              const SizedBox(height: 2),
              if (at == _PriceAt.under)
                cost()
              else
                SizedBox(width: double.infinity, child: cost(TextAlign.end)),
            ],
          ],
          ?_offerOf(product, quiet ?? s.quiet, small),
          if (stock.shelfNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: StockNote(
                stock: stock,
                quietColor: quiet ?? s.quiet,
                fontSize: small,
              ),
            ),
          if (description != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                description,
                maxLines: textLines,
                overflow: textLines == null ? null : TextOverflow.ellipsis,
                style: s.sans(small, color: quiet ?? s.quiet),
              ),
            ),
          if (at == _PriceAt.last)
            Padding(padding: const EdgeInsets.only(top: 6), child: cost()),
        ],
      );
    },
  );
}

/// The words of a styled card, at the sizes of [_Words].
Widget _cardWords(_Shop s, BusinessProduct product, _PriceAt at) =>
    _StyledWords(
      s,
      product,
      at: at,
      name: s.sans(13, weight: FontWeight.w600),
      price: s.sans(13, weight: FontWeight.w600),
      nameLines: s.largeText ? 4 : 2,
      textLines: s.largeText ? 4 : 2,
    );

/// Photo above words, the common card of the grids and rails.
class _Card extends StatelessWidget {
  const _Card(this.s, this.product, {this.radius = 0, this.ratio, this.tag});

  final _Shop s;
  final BusinessProduct product;
  final double radius;
  final double? ratio;

  /// The layout's own small print, replaced by the label of a styled shop.
  final String? tag;

  @override
  Widget build(BuildContext context) => s.styling == null
      ? _plain()
      : LayoutBuilder(builder: (_, box) => _styled(box.maxWidth));

  /// Without its photo a card is a ruled entry of words.
  Widget _styled(double width) {
    final at = s.priceAt(product, width);
    return _Item(
      s,
      product,
      key: ValueKey('shop-item-${product.id}'),
      child: s.hidesPhotos
          ? Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: s.line)),
              ),
              child: _cardWords(s, product, at),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: ratio ?? s.ratio,
                  child: s.framed(
                    _Photo(s, product, radius: radius),
                    on: s.paper,
                    price: at == _PriceAt.photo ? _priceOf(product) : null,
                  ),
                ),
                const SizedBox(height: 8),
                _cardWords(s, product, at),
              ],
            ),
    );
  }

  Widget _plain() => _Item(
    s,
    product,
    key: ValueKey('shop-item-${product.id}'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: ratio ?? s.ratio,
          child: _Photo(s, product, radius: radius),
        ),
        const SizedBox(height: 8),
        if (tag != null) _Tag(s, tag!),
        _Words(s, product),
      ],
    ),
  );
}

/// Rows of cards. Rows are as tall as their words, so nothing is cut off.
class _Grid extends StatelessWidget {
  const _Grid(
    this.s,
    this.items, {
    required this.width,
    this.radius = 0,
    this.shelf = false,
  });

  final _Shop s;
  final List<BusinessProduct> items;
  final double width, radius;

  /// Draws the edge of a shelf under each row.
  final bool shelf;

  @override
  Widget build(BuildContext context) {
    final columns = s.columnsFor(width);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var start = 0; start < items.length; start += columns) ...[
          if (start > 0) SizedBox(height: s.gap + 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = start; i < start + columns; i++) ...[
                if (i > start) SizedBox(width: s.gap),
                Expanded(
                  child: i < items.length
                      ? _Card(s, items[i], radius: radius)
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
          if (shelf)
            Container(
              height: 3,
              margin: EdgeInsets.only(top: s.gap),
              color: s.tone.withValues(alpha: 0.28),
            ),
        ],
      ],
    );
  }
}

/// Cards side by side, scrolled sideways.
class _Rail extends StatelessWidget {
  const _Rail(this.s, this.items, {super.key, this.tag});

  final _Shop s;
  final List<BusinessProduct> items;
  final String Function(int index)? tag;

  @override
  Widget build(BuildContext context) {
    final card = (s.width * (s.largeText ? 0.72 : 0.42)).clamp(132.0, 230.0);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: s.gap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, p) in items.indexed) ...[
            if (i > 0) SizedBox(width: s.gap),
            SizedBox(
              width: card,
              child: _Card(s, p, tag: tag?.call(i)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Builds a long list a page at a time, so a shop with hundreds of products
/// does not lay out and download them all at once. The button says how many
/// are left; none are dropped.
class _Batched extends StatefulWidget {
  const _Batched(this.s, this.items, {super.key, required this.builder});

  static const page = 24;

  final _Shop s;
  final List<BusinessProduct> items;
  final Widget Function(List<BusinessProduct> shown) builder;

  @override
  State<_Batched> createState() => _BatchedState();
}

class _BatchedState extends State<_Batched> {
  int _shown = _Batched.page;

  @override
  Widget build(BuildContext context) {
    final left = widget.items.length - _shown;
    final text = 'Show more ($left left)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.builder(widget.items.take(_shown).toList()),
        if (left > 0)
          Padding(
            padding: EdgeInsets.symmetric(vertical: widget.s.gap),
            child: _Pill(
              widget.s,
              text,
              key: const Key('shop-show-more'),
              onTap: () => setState(() => _shown += _Batched.page),
            ),
          ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.s);

  final _Shop s;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
    child: Column(
      children: [
        _Title(s.heading(s.view.storeName), s.title(s.serif(28))),
        const SizedBox(height: 10),
        Text(
          'No products available yet',
          textAlign: TextAlign.center,
          style: s.sans(14, color: s.quiet),
        ),
      ],
    ),
  );
}

// ── 1. Lookbook ──────────────────────────────────────────────────────────────

class _Lookbook extends StatelessWidget {
  const _Lookbook(this.s);

  final _Shop s;

  static const _edit = 6;

  @override
  Widget build(BuildContext context) {
    final lead = s.items.first;
    final edit = s.items.skip(1).take(_edit).toList();
    final story = s.items.skip(1 + _edit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cover(lead),
        if (edit.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap + 10, s.gap, s.gap),
            child: _Title('The edit', s.title(s.serif(24))),
          ),
          _Rail(s, edit, key: const Key('shop-lookbook-rail')),
        ],
        if (story.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap + 14, s.gap, 0),
            child: _Batched(
              s,
              story,
              builder: (shown) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < shown.length; i += 3) _chapter(shown, i),
                ],
              ),
            ),
          ),
        SizedBox(height: s.gap),
      ],
    );
  }

  /// The words keep their own dark ground, so they read on any photo and the
  /// cover grows when the reader's text is large.
  Widget _cover(BusinessProduct lead) {
    final stock = _stockOf(lead).shelfNote;
    final description = s.describes ? _descriptionOf(lead) : null;
    const veil = Color(0xB8000000);
    final height = (s.width / s.ratio).clamp(300.0, 540.0);
    final styled = s.styling != null;
    final at = s.priceAt(lead, s.width);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Tag(s, s.view.storeName, color: Colors.white),
        const SizedBox(height: 8),
        _Title(
          s.heading('The new collection'),
          s.title(s.serif(38, color: Colors.white)),
        ),
        const SizedBox(height: 10),
        if (styled)
          _StyledWords(
            s,
            lead,
            at: at,
            name: s.sans(14, color: Colors.white, weight: FontWeight.w600),
            price: s.sans(15, color: Colors.white, weight: FontWeight.w700),
            ink: Colors.white,
            quiet: Colors.white,
            small: 13,
            textLines: 3,
          )
        else ...[
          Text(
            [
              lead.name,
              _priceOf(lead),
              if (stock == null) ?lead.offerNow?.line(),
              ?stock,
            ].join(' · '),
            style: s.sans(14, color: Colors.white, weight: FontWeight.w600),
          ),
          if (description != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: s.sans(13, color: Colors.white),
              ),
            ),
        ],
      ],
    );
    // A price on the photo needs the photo clear of words, so they move to a
    // band of the shop's colour below it. Without a photo the band is all.
    if (!_hasPhoto(lead) ||
        styled &&
            (s.hidesPhotos ||
                s.styling?.photo == 'whole' ||
                at == _PriceAt.photo)) {
      return _Item(
        s,
        lead,
        key: const Key('shop-lead'),
        heading: s.heading('The new collection'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!s.hidesPhotos && _hasPhoto(lead))
              SizedBox(
                height: height,
                child: s.framed(
                  _Photo(s, lead),
                  on: s.paper,
                  price: at == _PriceAt.photo ? _priceOf(lead) : null,
                ),
              ),
            Container(
              color: s.tone,
              padding: EdgeInsets.fromLTRB(s.gap, s.gap + 4, s.gap, s.gap + 4),
              child: words,
            ),
          ],
        ),
      );
    }
    return _Item(
      s,
      lead,
      key: const Key('shop-lead'),
      heading: s.heading('The new collection'),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Positioned.fill(child: s.framed(_Photo(s, lead), on: s.paper)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  height: 72,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), veil],
                      ),
                    ),
                  ),
                ),
                Container(
                  color: veil,
                  padding: EdgeInsets.fromLTRB(s.gap, 0, s.gap, s.gap + 4),
                  child: words,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One wide picture, then a pair.
  Widget _chapter(List<BusinessProduct> shown, int start) {
    final pair = shown.skip(start + 1).take(2).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: s.gap + 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Card(s, shown[start], ratio: math.max(s.ratio, 1.2)),
          if (pair.isNotEmpty) ...[
            SizedBox(height: s.gap + 6),
            _Grid(s, pair, width: math.min(s.width, 519)),
          ],
        ],
      ),
    );
  }
}

// ── 2. Aisles ────────────────────────────────────────────────────────────────

class _Aisles extends StatefulWidget {
  const _Aisles(this.s);

  final _Shop s;

  @override
  State<_Aisles> createState() => _AislesState();
}

class _AislesState extends State<_Aisles> {
  /// The chosen department, by its folded name, so new stock or a new order
  /// does not move the shopper to another aisle.
  String? _chosen;
  final _top = GlobalKey();

  static const _other = 'Other';

  void _choose(String key, {bool backToTop = false}) {
    setState(() => _chosen = key);
    if (!backToTop) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final top = _top.currentContext;
      if (!mounted || top == null) return;
      Scrollable.ensureVisible(
        top,
        duration: AzMotion.duration(context, const Duration(milliseconds: 250)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final aisles = <String, ({String name, List<BusinessProduct> items})>{};
    for (final p in s.items) {
      final name = s.categoryOf(p) ?? _other;
      aisles
          .putIfAbsent(name.toLowerCase(), () => (name: name, items: []))
          .items
          .add(p);
    }
    final keys = aisles.keys.toList();
    final key = aisles.containsKey(_chosen) ? _chosen! : keys.first;
    final aisle = aisles[key]!;
    final sidebar = keys.length > 1 && s.width >= 340 && s.scale <= 1.35;
    final side = s.width >= 600 ? 176.0 : 104.0;
    final shelfWidth = s.width - (sidebar ? side : 0);
    final next = keys.length > 1
        ? keys[(keys.indexOf(key) + 1) % keys.length]
        : null;

    final shelf = Container(
      decoration: BoxDecoration(
        color: s.paper,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(sidebar ? 22 : 0),
        ),
      ),
      padding: EdgeInsets.all(s.gap),
      child: Column(
        key: ValueKey('shop-shelf-$key'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            keys.length > 1
                ? '${aisle.name} · ${aisle.items.length}'
                : aisle.items.length == 1
                ? '1 item'
                : '${aisle.items.length} items',
            style: s.title(s.sans(15, weight: FontWeight.w700)),
          ),
          SizedBox(height: s.gap),
          _Batched(
            s,
            aisle.items,
            key: ValueKey('shop-aisle-items-$key'),
            builder: (shown) =>
                _Grid(s, shown, width: shelfWidth, radius: 14, shelf: true),
          ),
          if (next != null)
            Padding(
              padding: EdgeInsets.only(top: s.gap),
              child: _Pill(
                s,
                'Next aisle: ${aisles[next]!.name}',
                key: const Key('shop-next-aisle'),
                onTap: () => _choose(next, backToTop: true),
              ),
            ),
        ],
      ),
    );

    return ColoredBox(
      key: _top,
      color: s.wash,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap + 4, s.gap, s.gap),
            child: _Title(
              s.heading('Shop by aisle'),
              s.title(
                s.sans(26, weight: FontWeight.w800, height: 1.1, spacing: -0.8),
              ),
            ),
          ),
          if (keys.length > 1 && !sidebar)
            SingleChildScrollView(
              key: const Key('shop-aisle-tabs'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(s.gap, 0, s.gap, s.gap),
              child: Row(
                children: [
                  for (final (i, k) in keys.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _Pill(
                      s,
                      aisles[k]!.name,
                      key: ValueKey('shop-aisle-$k'),
                      selected: k == key,
                      onTap: () => _choose(k),
                    ),
                  ],
                ],
              ),
            ),
          if (sidebar)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  key: const Key('shop-aisle-sidebar'),
                  width: side,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final k in keys)
                        _sideEntry(
                          k,
                          aisles[k]!.name,
                          aisles[k]!.items.length,
                          k == key,
                        ),
                    ],
                  ),
                ),
                Expanded(child: shelf),
              ],
            )
          else
            shelf,
        ],
      ),
    );
  }

  Widget _sideEntry(String key, String name, int count, bool on) {
    final s = widget.s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
      child: _Tap(
        key: ValueKey('shop-aisle-$key'),
        label: '$name, $count ${count == 1 ? 'item' : 'items'}',
        selected: on,
        radius: 14,
        onTap: () => _choose(key),
        child: AnimatedContainer(
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 180),
          ),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
          decoration: BoxDecoration(
            color: on ? s.tone : s.tone.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: on ? s.accent : s.accent.withValues(alpha: 0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                name,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: s.sans(
                  12.5,
                  color: on ? Colors.white : s.ink,
                  weight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              Text(
                '$count',
                style: s.sans(12, color: on ? Colors.white : s.quiet),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 3. Drop ──────────────────────────────────────────────────────────────────

class _Drop extends StatefulWidget {
  const _Drop(this.s);

  final _Shop s;

  @override
  State<_Drop> createState() => _DropState();
}

class _DropState extends State<_Drop> {
  bool _availableOnly = false;

  static const _railLength = 10;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final lead = s.items.first;
    final rest = s.items.skip(1).toList();
    final available = rest.where((p) => !_soldOut(p)).toList();
    // The filter is only worth offering while it separates something.
    final filters = available.isNotEmpty && available.length < rest.length;
    final shown = filters && _availableOnly ? available : rest;
    // A release keeps its number when the list is filtered.
    final number = {for (final (i, p) in s.items.indexed) p.id: i + 1};
    final more = shown.skip(_railLength).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _launch(lead),
        if (rest.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap + 6, s.gap, s.gap),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Title(
                  'More from the collection',
                  s.title(s.sans(18, weight: FontWeight.w900, spacing: -0.4)),
                ),
                if (filters)
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _Pill(
                        s,
                        'All ${rest.length}',
                        key: const Key('shop-drop-all'),
                        selected: !_availableOnly,
                        onTap: () => setState(() => _availableOnly = false),
                      ),
                      _Pill(
                        s,
                        'Available ${available.length}',
                        key: const Key('shop-drop-available'),
                        selected: _availableOnly,
                        onTap: () => setState(() => _availableOnly = true),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          _Rail(
            s,
            shown.take(_railLength).toList(),
            key: ValueKey('shop-drop-rail-$_availableOnly'),
            tag: (i) => 'No. ${'${number[shown[i].id]}'.padLeft(2, '0')}',
          ),
        ],
        if (more.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap + 10, s.gap, 0),
            child: _Batched(
              s,
              more,
              builder: (page) => _Grid(s, page, width: s.width),
            ),
          ),
        SizedBox(height: s.gap),
      ],
    );
  }

  Widget _launch(BusinessProduct lead) {
    final s = widget.s;
    final description = s.describes ? _descriptionOf(lead) : null;
    final stock = _stockOf(lead);
    final styled = s.styling != null;
    final photoWidth = math.min(s.width - s.gap * 2, 620 * s.ratio);
    final at = s.priceAt(lead, photoWidth);
    // The bar closes the launch with the price, unless that is already shown.
    final priced = !styled || at == _PriceAt.last || at == _PriceAt.under;
    return ColoredBox(
      color: s.tone,
      child: _Item(
        s,
        lead,
        key: const Key('shop-lead'),
        heading: s.heading('The drop'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(s.gap, s.gap + 6, s.gap, s.gap + 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Tag(s, s.view.storeName, color: Colors.white),
              const SizedBox(height: 8),
              _Title(
                s.heading('The drop').toUpperCase(),
                s.title(
                  s.sans(
                    (s.width / 7.6).clamp(38.0, 84.0),
                    color: Colors.white,
                    weight: FontWeight.w900,
                    height: 0.98,
                    spacing: -1.6,
                  ),
                ),
              ),
              SizedBox(height: s.gap),
              // On a tablet the picture is held to the height of a screen.
              if (!s.hidesPhotos && _hasPhoto(lead)) ...[
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 620 * s.ratio),
                    child: AspectRatio(
                      aspectRatio: s.ratio,
                      child: s.framed(
                        _Photo(s, lead, cutout: true),
                        on: s.tone,
                        price: at == _PriceAt.photo ? _priceOf(lead) : null,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: s.gap),
              ],
              if (styled)
                _StyledWords(
                  s,
                  lead,
                  at: priced ? _PriceAt.photo : at,
                  name: s.sans(
                    18,
                    color: Colors.white,
                    weight: FontWeight.w800,
                    height: 1.2,
                  ),
                  price: s.sans(
                    17,
                    color: Colors.white,
                    weight: FontWeight.w800,
                    height: 1.2,
                  ),
                  ink: Colors.white,
                  quiet: Colors.white,
                  small: 13.5,
                  textLines: 4,
                )
              else
                Text(
                  lead.name,
                  style: s.sans(
                    18,
                    color: Colors.white,
                    weight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              if (!styled && description != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    description,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: s.sans(13.5, color: Colors.white),
                  ),
                ),
              if (!styled) ?_offerOf(lead, Colors.white, 13),
              if (!styled && stock.shelfNote != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: StockNote(
                      stock: stock,
                      quietColor: Colors.white,
                      fontSize: 13,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                color: Colors.white,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        priced ? _priceOf(lead) : _actionOf(lead),
                        style: s.sans(
                          16,
                          color: s.tone,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Icon(HugeIconsStroke.arrowRight01, color: s.tone, size: 22),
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

// ── 4. Catalogue ─────────────────────────────────────────────────────────────

class _Catalogue extends StatefulWidget {
  const _Catalogue(this.s);

  final _Shop s;

  @override
  State<_Catalogue> createState() => _CatalogueState();
}

class _CatalogueState extends State<_Catalogue> {
  final _search = TextEditingController();
  bool _byPrice = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Every word typed must be found somewhere in what the shop wrote.
  bool _matches(BusinessProduct p, List<String> words) {
    final text = [
      p.name,
      ?p.category,
      ?widget.s.view.sectionNames[p.catalogSectionId],
      ?p.description,
      ...p.tags,
    ].join(' ').toLowerCase();
    return words.every(text.contains);
  }

  /// Lowest cedi price first. A product without one goes last, and equal
  /// prices keep the shop's order.
  List<BusinessProduct> _sorted(List<BusinessProduct> items) {
    int? price(BusinessProduct p) => startingPesewas(p);

    final rows = [for (final (i, p) in items.indexed) (i, price(p), p)];
    rows.sort((a, b) {
      final x = a.$2, y = b.$2;
      if (x == y) return a.$1.compareTo(b.$1);
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    });
    return [for (final r in rows) r.$3];
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final query = _search.text.trim().toLowerCase();
    final words = query.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final found = s.items.where((p) => _matches(p, words.toList())).toList();
    final rows = _byPrice ? _sorted(found) : found;
    final number = {for (final (i, p) in s.items.indexed) p.id: i + 1};
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: BorderSide(color: color, width: width),
    );
    return Padding(
      padding: EdgeInsets.all(s.gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Title(
            s.heading('All pieces'),
            s.title(
              s.sans(28, weight: FontWeight.w400, height: 1.1, spacing: -1.1),
            ),
          ),
          SizedBox(height: s.gap),
          TextField(
            key: const Key('shop-search'),
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            cursorColor: s.accent,
            style: s.sans(15),
            decoration: InputDecoration(
              filled: true,
              fillColor: s.paper,
              hintText: 'Search this shop',
              hintStyle: s.sans(15, color: s.quiet),
              prefixIcon: Icon(
                HugeIconsStroke.search01,
                size: 20,
                color: s.quiet,
              ),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('shop-search-clear'),
                      tooltip: 'Clear search',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => setState(_search.clear),
                      icon: Icon(
                        HugeIconsStroke.cancel01,
                        size: 18,
                        color: s.ink,
                      ),
                    ),
              enabledBorder: border(s.quiet, 1),
              focusedBorder: border(s.accent, 2),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Pill(
                s,
                'Shop order',
                key: const Key('shop-sort-shop'),
                selected: !_byPrice,
                onTap: () => setState(() => _byPrice = false),
              ),
              _Pill(
                s,
                'Lowest price',
                key: const Key('shop-sort-price'),
                selected: _byPrice,
                onTap: () => setState(() => _byPrice = true),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  rows.length == 1 ? '1 item' : '${rows.length} items',
                  style: s.sans(12.5, color: s.quiet),
                ),
              ),
            ],
          ),
          SizedBox(height: s.gap),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Text(
                'Nothing in this shop matches your search',
                textAlign: TextAlign.center,
                style: s.sans(14, color: s.quiet),
              ),
            )
          else
            _Batched(
              s,
              rows,
              key: ValueKey('shop-rows-$query-$_byPrice'),
              builder: (shown) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final p in shown) _row(p, number[p.id]!)],
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(BusinessProduct p, int number) {
    final s = widget.s;
    final description = s.describes ? _descriptionOf(p) : null;
    final stock = _stockOf(p);
    // The thumb is too small for a price, so it is in the column or below.
    final below = s.largeText || s.styling?.price == 'below';
    final price = Text(
      _priceOf(p),
      textAlign: below ? TextAlign.start : TextAlign.end,
      style: s
          .sans(13.5, color: s.ink, weight: FontWeight.w600)
          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    const thumb = 62.0;
    return _Item(
      s,
      p,
      key: ValueKey('shop-item-${p.id}'),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: s.gap * 0.7),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: s.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!s.hidesPhotos) ...[
              SizedBox(
                width: thumb,
                height: thumb / s.ratio,
                child: s.framed(_Photo(s, p), on: s.paper),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (s.styling == null)
                    Text(
                      '$number'.padLeft(3, '0'),
                      style: s.sans(11, color: s.quiet, spacing: 0.6),
                    )
                  else
                    s.labelFor(p, s.ink),
                  Text(p.name, style: s.sans(14.5, height: 1.25)),
                  if (description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        description,
                        maxLines: s.largeText ? 4 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: s.sans(12, color: s.quiet),
                      ),
                    ),
                  ?_offerOf(p, s.quiet, 12),
                  if (stock.shelfNote != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: StockNote(
                        stock: stock,
                        quietColor: s.quiet,
                        fontSize: 12,
                      ),
                    ),
                  if (below)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: price,
                    ),
                ],
              ),
            ),
            if (!below) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: s.width * 0.32),
                child: price,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── 5. Spotlight ─────────────────────────────────────────────────────────────

class _Spotlight extends StatefulWidget {
  const _Spotlight(this.s);

  final _Shop s;

  @override
  State<_Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<_Spotlight> {
  /// The object on the stage, by id: a refreshed catalogue keeps it there.
  String? _id;
  final _strip = ScrollController();

  static const _thumb = 64.0, _step = 72.0;

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  void _show(int index) {
    final items = widget.s.items;
    final i = index % items.length;
    setState(() => _id = items[i].id);
    if (!_strip.hasClients) return;
    final at = _strip.position;
    final target = (i * _step - at.viewportDimension / 2 + _thumb).clamp(
      0.0,
      at.maxScrollExtent,
    );
    final time = AzMotion.duration(context, const Duration(milliseconds: 220));
    if (time == Duration.zero) {
      _strip.jumpTo(target);
    } else {
      _strip.animateTo(target, duration: time, curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final found = s.items.indexWhere((p) => p.id == _id);
    final index = found < 0 ? 0 : found;
    final p = s.items[index];
    final many = s.items.length > 1;
    final description = s.describes ? _descriptionOf(p) : null;
    final stock = _stockOf(p);
    final at = s.priceAt(p, math.min(s.width, 560 * s.ratio));

    final stage = GestureDetector(
      key: const Key('shop-stage'),
      excludeFromSemantics: true,
      onHorizontalDragEnd: !many
          ? null
          : (drag) {
              final v = drag.primaryVelocity ?? 0;
              if (v.abs() < 150) return;
              _show(v < 0 ? index + 1 : index - 1);
            },
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560 * s.ratio),
          child: AspectRatio(
            // Keep a swipe target without giving a placeholder the whole stage.
            aspectRatio: _hasPhoto(p) ? s.ratio : 3.0,
            child: AnimatedSwitcher(
              // A running switcher retains its old reverse duration. Replace it
              // when motion is disabled so no previous product remains.
              key: ValueKey(
                AzMotion.duration(context, const Duration(milliseconds: 220)),
              ),
              duration: AzMotion.duration(
                context,
                const Duration(milliseconds: 220),
              ),
              child: _Item(
                s,
                p,
                key: ValueKey('shop-spotlight-${p.id}'),
                child: s.framed(
                  _Photo(s, p, cutout: true),
                  on: s.wash,
                  price: at == _PriceAt.photo ? _priceOf(p) : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return ColoredBox(
      color: s.wash,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(s.gap, s.gap, s.gap, 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Title(
                        s.heading('In the spotlight'),
                        s.title(
                          s.sans(17, weight: FontWeight.w600, height: 1.2),
                        ),
                      ),
                      Semantics(
                        liveRegion: true,
                        label: '${p.name}, ${index + 1} of ${s.items.length}',
                        excludeSemantics: true,
                        child: Text(
                          '${index + 1} / ${s.items.length}',
                          style: s.sans(12.5, color: s.quiet),
                        ),
                      ),
                    ],
                  ),
                ),
                if (many) ...[
                  _arrow(
                    const Key('shop-previous'),
                    HugeIconsStroke.arrowLeft01,
                    'Previous item',
                    () => _show(index - 1),
                  ),
                  const SizedBox(width: 6),
                  _arrow(
                    const Key('shop-next'),
                    HugeIconsStroke.arrowRight01,
                    'Next item',
                    () => _show(index + 1),
                  ),
                ],
              ],
            ),
          ),
          if (!s.hidesPhotos) stage,
          // The thumbs sit above the words, so they stay still while the
          // length of a name or a description changes.
          if (many)
            SizedBox(
              height: _thumb + s.gap * 2,
              child: ListView.builder(
                key: const Key('shop-thumbs'),
                controller: _strip,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.all(s.gap),
                itemExtent: _step,
                itemCount: s.items.length,
                itemBuilder: (_, i) => _thumbnail(i, i == index),
              ),
            ),
          Container(
            color: s.paper,
            padding: EdgeInsets.all(s.gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (s.styling != null)
                  _StyledWords(
                    s,
                    p,
                    at: at,
                    name: s.title(s.serif(32)),
                    price: s.sans(17, weight: FontWeight.w600),
                    small: 14,
                    nameScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.4),
                  )
                else ...[
                  Text(
                    p.name,
                    style: s.serif(32),
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.4),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _priceOf(p),
                    style: s.sans(17, color: s.ink, weight: FontWeight.w600),
                  ),
                  ?_offerOf(p, s.quiet, 13),
                  if (stock.shelfNote != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: StockNote(
                          stock: stock,
                          quietColor: s.quiet,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  if (description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(description, style: s.sans(14, height: 1.5)),
                    ),
                ],
                SizedBox(height: s.gap),
                _Tap(
                  key: const Key('shop-spotlight-open'),
                  label: 'View ${p.name}',
                  radius: 14,
                  onTap: () => s.view.onOpen(p),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: s.tone,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _actionOf(p),
                            style: s.sans(
                              15,
                              color: Colors.white,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(
                          HugeIconsStroke.arrowRight01,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _arrow(Key key, IconData icon, String label, VoidCallback onTap) {
    final s = widget.s;
    return _Tap(
      key: key,
      label: label,
      radius: 24,
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: s.accent),
        ),
        child: Icon(icon, color: s.accent, size: 20),
      ),
    );
  }

  Widget _thumbnail(int i, bool on) {
    final s = widget.s;
    final p = s.items[i];
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox.square(
        dimension: _thumb,
        child: _Tap(
          key: ValueKey('shop-thumb-${p.id}'),
          label: [p.name, ?_stockOf(p).shelfNote].join(', '),
          selected: on,
          onTap: () => _show(i),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: s.paper,
              border: Border.all(
                color: on ? s.accent : s.line,
                width: on ? 2 : 1,
              ),
            ),
            // Without photos the strip still reaches every item, by number.
            child: s.hidesPhotos
                ? Center(
                    child: Text(
                      '${i + 1}',
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.4),
                      style: s.sans(
                        15,
                        color: _soldOut(p) ? s.quiet : s.ink,
                        weight: FontWeight.w700,
                      ),
                    ),
                  )
                : _Photo(s, p),
          ),
        ),
      ),
    );
  }
}

// ── 6. Boutique ──────────────────────────────────────────────────────────────

class _Boutique extends StatelessWidget {
  const _Boutique(this.s);

  final _Shop s;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: s.wash,
    child: Padding(
      padding: EdgeInsets.all(s.gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Tag(s, s.view.storeName),
          const SizedBox(height: 6),
          _Title(s.heading('The style board'), s.title(s.serif(36))),
          SizedBox(height: s.gap),
          _Batched(
            s,
            s.items,
            // A collage needs pictures; without them the pieces are a list.
            builder: (shown) => s.hidesPhotos
                ? _Grid(s, shown, width: s.width - s.gap * 2)
                : _collection(shown),
          ),
        ],
      ),
    ),
  );

  // Keep the merchant's sequence, including unpictured featured items.
  Widget _collection(List<BusinessProduct> shown) {
    final children = <Widget>[];
    var mirrored = false;
    for (var i = 0; i < shown.length;) {
      final product = shown[i];
      if (!_hasPhoto(product)) {
        children.add(
          _Item(
            s,
            product,
            key: ValueKey('shop-item-${product.id}'),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: s.line)),
              ),
              child: _cardWords(
                s,
                product,
                s.priceAt(product, s.width - 2 * s.gap),
              ),
            ),
          ),
        );
        i++;
        continue;
      }
      final start = i;
      while (i < shown.length && i - start < 3 && _hasPhoto(shown[i])) {
        i++;
      }
      if (start > 0) children.add(SizedBox(height: s.gap));
      children.add(_board(shown.sublist(start, i), mirrored: mirrored));
      mirrored = !mirrored;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  /// One tall piece beside two small ones; the next board is mirrored. With
  /// large text the pieces stack, so every tag has the full width.
  Widget _board(List<BusinessProduct> items, {required bool mirrored}) {
    const seam = 5.0;
    final width = s.width - s.gap * 2;
    final half = (width - seam) / 2;
    final small = (half / s.ratio).clamp(130.0, 340.0);
    Widget pictures;
    if (s.largeText || items.length == 1) {
      pictures = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in items.indexed) ...[
            if (i > 0) const SizedBox(height: seam),
            _piece(p, (width / s.ratio).clamp(200.0, 460.0)),
          ],
        ],
      );
    } else if (items.length == 2) {
      pictures = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _piece(items[0], small * 1.4)),
          const SizedBox(width: seam),
          Expanded(child: _piece(items[1], small * 1.4)),
        ],
      );
    } else {
      final tall = Expanded(child: _piece(items[0], small * 2 + seam));
      final pair = Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _piece(items[1], small),
            const SizedBox(height: seam),
            _piece(items[2], small),
          ],
        ),
      );
      pictures = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: mirrored
            ? [pair, const SizedBox(width: seam), tall]
            : [tall, const SizedBox(width: seam), pair],
      );
    }
    final notes = [
      // A styled piece carries its own description.
      if (s.describes && s.styling == null)
        for (final p in items)
          if (_descriptionOf(p) case final text?) (p.name, text),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pictures,
        // Each picture already speaks its description.
        if (notes.isNotEmpty)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (name, text) in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text.rich(
                        TextSpan(
                          text: '$name  ',
                          style: s.sans(12.5, weight: FontWeight.w700),
                          children: [
                            TextSpan(
                              text: text,
                              style: s.sans(12.5, color: s.quiet),
                            ),
                          ],
                        ),
                        maxLines: s.largeText ? 6 : 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _piece(BusinessProduct p, double height) => s.styling == null
      ? _tagged(p, height)
      : LayoutBuilder(
          builder: (_, box) {
            final at = s.priceAt(p, box.maxWidth);
            return _Item(
              s,
              p,
              key: ValueKey('shop-item-${p.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: height,
                    child: s.framed(
                      _Photo(s, p),
                      on: s.wash,
                      price: at == _PriceAt.photo ? _priceOf(p) : null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
                    child: _cardWords(s, p, at),
                  ),
                ],
              ),
            );
          },
        );

  /// The board's own look: name, price and stock on one paper tag.
  Widget _tagged(BusinessProduct p, double height) => _Item(
    s,
    p,
    key: ValueKey('shop-item-${p.id}'),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        alignment: Alignment.bottomLeft,
        children: [
          Positioned.fill(child: _Photo(s, p)),
          Padding(padding: const EdgeInsets.all(8), child: _priceTag(p)),
        ],
      ),
    ),
  );

  /// A paper tag with its punched hole. Paper in light and dark alike.
  Widget _priceTag(BusinessProduct p) {
    const ink = Color(0xFF20231F);
    final note = _stockOf(p).shelfNote;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 11, 7),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFDF8),
        borderRadius: BorderRadius.horizontal(
          left: Radius.circular(14),
          right: Radius.circular(4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: s.tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  p.name,
                  maxLines: s.largeText ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.sans(11.5, color: ink),
                ),
                Text(
                  _priceOf(p),
                  style: s.sans(13, color: ink, weight: FontWeight.w700),
                ),
                ?_offerOf(p, ink, 11.5),
                if (note != null)
                  Text(
                    note,
                    style: s.sans(11.5, color: ink, weight: FontWeight.w700),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
