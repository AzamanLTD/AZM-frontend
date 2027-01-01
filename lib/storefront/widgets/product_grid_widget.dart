import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

import '../core/collection_products.dart';
import '../core/scroll_to_products_notification.dart';
import '../core/storefront_tracking_scope.dart';
import '../models/storefront_models.dart';
import '../../models/store_offer.dart';
import '../providers/storefront_provider.dart';
import '../services/storefront_tracking_service.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// A product collection on a published storefront (`product_grid`).
///
/// The published layout carries only what the business decided: the heading,
/// `palette`, `cardStyle` and the ids it recommends (`productIds`). The items
/// themselves come from the store's live catalogue, the same read the
/// "Browse & Order" list below uses, so a price or a sold-out mark is never
/// older than that list's. The business portal previews a collection with the
/// same rules (src/lib/storefrontCollection.js); change the two together.
class ProductGridWidget extends StatelessWidget {
  final Map<String, dynamic> props;
  final StorefrontBusinessInfo business;

  /// A shared collection has already resolved the published tile and its
  /// public catalogue together. It opens the exact item rather than scrolling.
  final ({List<Map<String, dynamic>> items, ValueChanged<String> open})? shared;

  const ProductGridWidget({
    super.key,
    required this.props,
    required this.business,
    this.shared,
  });

  static const int maxPicks = 12;

  /// The recommended ids: text only, each once, at most [maxPicks].
  static List<String> picksOf(Map<String, dynamic> props) {
    final raw = props['productIds'];
    if (raw is! List) return const [];
    return raw
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .take(maxPicks)
        .toList();
  }

  /// What this collection shows of [catalogue]: the picks still on sale, in
  /// the business's order, or with no picks the catalogue's first items.
  static List<Map<String, dynamic>> itemsOf(
    Map<String, dynamic> props,
    List<Map<String, dynamic>> catalogue,
  ) {
    final picks = picksOf(props);
    if (picks.isEmpty) {
      final max = _positiveInt(props['maxItems'], fallback: 6, max: 50);
      return catalogue.take(max).toList();
    }
    final byId = {for (final item in catalogue) item['id']: item};
    return [for (final id in picks) ?byId[id]];
  }

  static List<Map<String, dynamic>> _rows(dynamic raw) => raw is List
      ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : const [];

  @override
  Widget build(BuildContext context) {
    final look = _Look.of(context, props['palette']);
    if (shared case final selection?) {
      return _frame(context, look, _body(look, selection.items));
    }
    final businessId = StorefrontTrackingScope.of(context);
    if (businessId == null) {
      // Inline examples belong only to an unbound preview. Published pages
      // always resolve the current catalogue, including older saved layouts.
      final given = _rows(props['items']);
      if (given.isNotEmpty) return _frame(context, look, _body(look, given));
      // The owner's layout preview, which has no store to read from.
      return _frame(
        context,
        look,
        _Said(look: look, title: 'Your items appear here on the live page'),
      );
    }
    return Consumer(
      builder: (context, ref, _) {
        final source = storefrontProductsProvider(businessId);
        return _frame(
          context,
          look,
          ref
              .watch(source)
              .when(
                data: (data) => _body(look, collectionProducts(data)),
                loading: () => _Loading(look: look),
                error: (_, _) => _Said(
                  look: look,
                  title: 'These items could not be loaded',
                  action: TextButton(
                    onPressed: () => ref.invalidate(source),
                    style: TextButton.styleFrom(
                      foregroundColor: look.accent,
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('Try again'),
                  ),
                ),
              ),
        );
      },
    );
  }

  Widget _frame(BuildContext context, _Look look, Widget body) {
    final title = (props['title'] as Object? ?? 'Featured').toString().trim();
    final text = Theme.of(context).textTheme;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: (look.wash == null ? text.titleMedium : text.titleLarge)
                    ?.copyWith(
                      color: look.title,
                      fontWeight: look.wash == null ? null : FontWeight.w700,
                    ),
              ),
            ),
          ),
        body,
      ],
    );
    if (look.wash == null) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.wash,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: content),
    );
  }

  Widget _body(_Look look, List<Map<String, dynamic>> catalogue) {
    final items = itemsOf(props, catalogue);
    if (items.isEmpty) {
      return picksOf(props).isEmpty
          ? _Said(
              look: look,
              icon: HugeIconsStroke.package,
              title: 'No products available yet',
              body: 'Check back soon for new items.',
            )
          : _Said(
              look: look,
              icon: HugeIconsStroke.package,
              title: 'These picks are not available right now',
            );
    }
    final showPrice = props['showPrice'] is bool
        ? props['showPrice'] as bool
        : true;
    Widget card(Map<String, dynamic> item, _Shape shape) => _ProductCard(
      key: ValueKey('collection-item-${item['id']}'),
      product: item,
      openItem: shared?.open,
      showPrice: showPrice,
      shape: shape,
      look: look,
    );

    switch (props['cardStyle']) {
      case 'compact':
        return _Spaced(
          children: [for (final item in items) card(item, _Shape.compact)],
        );
      case 'feature':
        return _Spaced(
          children: [
            card(items.first, _Shape.feature),
            ..._tiles(items.skip(1).toList(), 2, card),
          ],
        );
      default:
        final columns = _positiveInt(props['columns'], fallback: 2, max: 4);
        return _Spaced(children: _tiles(items, columns, card));
    }
  }

  /// Rows of tiles as tall as their words need, so large text never overflows.
  static List<Widget> _tiles(
    List<Map<String, dynamic>> items,
    int columns,
    Widget Function(Map<String, dynamic>, _Shape) card,
  ) => [
    for (var start = 0; start < items.length; start += columns)
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = start; i < start + columns; i++) ...[
              if (i > start) const SizedBox(width: 10),
              Expanded(
                child: i < items.length
                    ? card(items[i], _Shape.tile)
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
  ];

  static int _positiveInt(
    dynamic value, {
    required int fallback,
    required int max,
  }) {
    final parsed = value is num ? value.toInt() : int.tryParse('$value');
    if (parsed == null || parsed < 1) return fallback;
    return parsed.clamp(1, max);
  }
}

enum _Shape { tile, feature, compact }

/// The colours of one collection. A house palette is two-tone: its ink on its
/// wash above, paper cards on top of it. Those are fixed pairs that read well
/// on any store theme; without one the store's theme is used as it is.
class _Look {
  final Color? wash;
  final Color title;
  final Color card;
  final Color text;
  final Color accent;
  final Color line;
  final Color photo;

  const _Look({
    this.wash,
    required this.title,
    required this.card,
    required this.text,
    required this.accent,
    required this.line,
    required this.photo,
  });

  factory _Look.of(BuildContext context, dynamic palette) {
    _Look house(Color ink, Color wash) => _Look(
      wash: wash,
      title: ink,
      card: const Color(0xFFFAF9F5),
      text: const Color(0xFF202C2A),
      accent: ink,
      line: ink.withValues(alpha: 0.15),
      photo: ink.withValues(alpha: 0.13),
    );
    switch (palette) {
      case 'clay':
        return house(const Color(0xFF823C28), const Color(0xFFF5DED0));
      case 'forest':
        return house(const Color(0xFF154D46), const Color(0xFFDCEEE8));
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Look(
      title: scheme.onSurface,
      card: scheme.surface,
      text: scheme.onSurface,
      accent: scheme.primary,
      line: theme.dividerColor,
      photo: scheme.primary.withValues(alpha: 0.13),
    );
  }
}

class _Spaced extends StatelessWidget {
  final List<Widget> children;

  const _Spaced({required this.children});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const SizedBox(height: 10),
        child,
      ],
    ],
  );
}

class _Loading extends StatelessWidget {
  final _Look look;

  const _Loading({required this.look});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading items',
    child: Container(
      key: const Key('collection-loading'),
      height: 160,
      decoration: BoxDecoration(
        color: look.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: look.line),
      ),
    ),
  );
}

class _Said extends StatelessWidget {
  final _Look look;
  final IconData? icon;
  final String title;
  final String? body;
  final Widget? action;

  const _Said({
    required this.look,
    required this.title,
    this.icon,
    this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: look.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 30, color: look.accent),
            const SizedBox(height: 8),
          ],
          Text(
            title,
            textAlign: TextAlign.center,
            style: text.titleSmall?.copyWith(color: look.text),
          ),
          if (body != null) ...[
            const SizedBox(height: 4),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: look.text),
            ),
          ],
          ?action,
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final ValueChanged<String>? openItem;
  final bool showPrice;
  final _Shape shape;
  final _Look look;

  const _ProductCard({
    super.key,
    required this.product,
    required this.openItem,
    required this.showPrice,
    required this.shape,
    required this.look,
  });

  /// Shows the customer where the item can be ordered.
  void _open(BuildContext context) {
    if (openItem case final open?) {
      open(product['id'] as String);
      return;
    }
    final bizId = StorefrontTrackingScope.of(context);
    if (bizId != null) {
      StorefrontTrackingService.instance.trackEvent(bizId, 'product_tap', {
        'productId': product['id'] ?? product['productId'],
        'widgetType': 'product_grid',
      });
    }
    ScrollToProductsNotification().dispatch(context);
  }

  String get _photo {
    final photos = product['imageUrls'];
    final first = photos is List && photos.isNotEmpty ? photos.first : null;
    return (first ?? product['imageUrl'] ?? product['image'] ?? '').toString();
  }

  StoreOffer? get _offer {
    final offer = StoreOffer.read(product['offer']);
    return offer == null || offer.overAt(DateTime.now()) ? null : offer;
  }

  /// The confirmed cedi price, or words saying there is none.
  String get _price {
    // A row given in the layout itself names its own currency.
    if (product['price'] != null) {
      return _formatPrice(product['price'], product['currency']?.toString());
    }
    final ghs = _offer?.now ?? product['priceGhs'];
    return StorePrice.fromParts(priceGhs: ghs is String ? ghs : null).ghs ??
        StorePrice.unavailable;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = (product['name'] ?? product['title'] ?? 'Product').toString();
    final soldOut = product['soldOut'] == true;
    final disabled = openItem != null && soldOut;
    final price = showPrice ? _price : null;

    final nameText = Text(
      name,
      style: text.labelLarge?.copyWith(color: look.text),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final priceText = price == null
        ? null
        : Text(
            price,
            style: text.labelLarge?.copyWith(
              color: look.accent,
              fontWeight: FontWeight.w700,
            ),
          );
    final offer = soldOut || price == null ? null : _offer;
    final soldOutText = soldOut
        ? Text('Sold out', style: text.bodySmall?.copyWith(color: look.text))
        : offer != null
        ? OfferNote(offer, color: look.text)
        : null;

    final words = shape == _Shape.feature
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                runSpacing: 3,
                children: [nameText, ?priceText],
              ),
              ?soldOutText,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              nameText,
              if (priceText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: priceText,
                ),
              ?soldOutText,
            ],
          );
    final photo = Opacity(
      opacity: soldOut ? 0.5 : 1,
      child: _photo.isEmpty
          ? _NoPhoto(look: look)
          : AzamanNetworkImage(
              imageUrl: _photo,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => _NoPhoto(look: look),
            ),
    );

    return Semantics(
      button: true,
      label: [name, ?price, if (soldOut) 'Sold out'].join(', '),
      enabled: !disabled,
      hint: disabled ? null : 'Shows where to order',
      onTap: disabled ? null : () => _open(context),
      excludeSemantics: true,
      child: Material(
        color: look.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: look.line),
        ),
        child: InkWell(
          onTap: disabled ? null : () => _open(context),
          child: shape == _Shape.compact
              ? Row(
                  children: [
                    SizedBox.square(dimension: 84, child: photo),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: words,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: shape == _Shape.feature ? 1.7 : 1.2,
                      child: photo,
                    ),
                    Padding(
                      padding: EdgeInsets.all(shape == _Shape.feature ? 12 : 8),
                      child: words,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  static String _formatPrice(dynamic value, String? currency) {
    final symbol = switch (currency?.toUpperCase()) {
      'GHS' => 'GH₵',
      'NGN' => '₦',
      'USD' => r'$',
      'EUR' => '€',
      'GBP' => '£',
      _ => currency?.isNotEmpty == true ? '$currency ' : '',
    };
    if (value is num) return '$symbol${value.toStringAsFixed(2)}';
    return '$symbol$value';
  }
}

class _NoPhoto extends StatelessWidget {
  final _Look look;

  const _NoPhoto({required this.look});

  @override
  Widget build(BuildContext context) => Container(
    color: look.photo,
    alignment: Alignment.center,
    child: Icon(HugeIconsStroke.image01, size: 34, color: look.accent),
  );
}
