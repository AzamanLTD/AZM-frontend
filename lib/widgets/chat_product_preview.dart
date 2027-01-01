import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart'
    show RideDeparture;
// =============================================================================
// CHAT PRODUCT PREVIEW — an Azaman product link opened inside the chat.
//
// When a chat link points at a single Marketplace product
// (azaman.tech/business/<bizId>?product=<id>, reconstructed by
// `marketplaceLocation` into `/business/<bizId>?product=<id>`), tapping it no
// longer jumps straight to the storefront. It lifts a small preview sheet over
// the chat: a live lookup confirms the store is active and the item is still
// on the shelf, the photos swipe, one clear button opens the exact product in
// the store, and dismissing the sheet leaves the conversation exactly where it
// was.
//
// Only public listing facts are shown — the same facts the sender's share card
// already carried (name, store, the shop's own cedi price, public photos). The
// lookup is read-only and unauthenticated (public business routes). Nothing is
// ordered from here; the store screen owns the buy flow.
//
// This file owns the preview; the chat link bubble owns the decision to show
// it and the push into the store (so navigation stays with the chat surface).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart' show StoryActions;
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_loading.dart';

part 'chat_listing_preview.dart';

/// A chat link that resolves to one Marketplace product.
///
/// [listing] is the exact in-app location the store opens at (it carries the
/// `?product=` query), so "Open in store" lands on the right product.
class ChatProductRef {
  const ChatProductRef({
    required this.bizId,
    required this.productId,
    required this.listing,
  });

  final String bizId;
  final String productId;
  final String listing;

  /// Preview and bookmark actions rely on the same live listing. A caption
  /// or sender-provided photo never establishes that a shop owns an item.
  Future<({BusinessProfile business, BusinessProduct product})?> loadVerified(
    BusinessService service,
  ) async {
    final uri = Uri.tryParse('$kAzamanLinkBase$listing');
    if (uri == null ||
        listing != '/business/$bizId?product=$productId' ||
        marketplaceLocation(uri) != listing) {
      return null;
    }
    final rows = await Future.wait<Object?>([
      service.getBusinessByBizId(bizId),
      service.getProductById(productId),
    ]);
    final business = rows[0] as BusinessProfile?;
    final product = rows[1] as BusinessProduct?;
    if (business == null ||
        business.isSuspended ||
        business.bizId != bizId ||
        product == null ||
        product.id != productId ||
        !product.isActive ||
        product.businessProfileId.trim().isEmpty ||
        product.businessProfileId != business.id) {
      return null;
    }
    return (business: business, product: product);
  }

  /// Only acknowledge a change for the same member and conversation that
  /// requested it. Leave unconfirmed mutations to the caller's error path.
  Future<bool> setSaved({
    required BusinessService business,
    required StoryActions actions,
    required bool save,
    required bool Function() current,
  }) async {
    if (!current()) return false;
    final verified = await loadVerified(business);
    if (verified == null || !current()) return false;
    await actions.saveProduct(verified.product.id, save: save);
    return current();
  }
}

/// Reads a reconstructed marketplace [listing] (the string
/// `marketplaceLocation` returns) and returns a product reference when, and
/// only when, it is a `/business/<bizId>?product=<id>` link. A plain store
/// link, a `?room=` link, a ride link or anything else returns null, so the
/// caller keeps its existing behaviour for those.
ChatProductRef? chatProductRef(String? listing) {
  if (listing == null || listing.isEmpty) return null;
  final uri = Uri.tryParse(listing);
  if (uri == null) return null;
  final parts = uri.pathSegments;
  if (parts.length != 2 || parts.first != 'business' || parts.last.isEmpty) {
    return null;
  }
  final productId = uri.queryParameters['product'];
  if (productId == null || productId.isEmpty) return null;
  return ChatProductRef(
    bizId: parts.last,
    productId: productId,
    listing: listing,
  );
}

/// Lifts the product preview over the chat. Resolves to `true` when the person
/// asked to open the item in the store (the caller then pushes [ref.listing]),
/// and to `false`/null on any dismissal — so the chat stays put.
Future<bool> showChatProductPreview(
  BuildContext context,
  ChatProductRef ref,
) async {
  final opened = await AzamanSheet.showPanel<bool>(
    context,
    initialFraction: 0.74,
    builder: (ctx, controller) =>
        _ChatProductPreview(reference: ref, scrollController: controller),
  );
  return opened ?? false;
}

enum _Phase { loading, ready, unavailable, failed }

class _ChatProductPreview extends ConsumerStatefulWidget {
  const _ChatProductPreview({
    required this.reference,
    required this.scrollController,
  });

  final ChatProductRef reference;
  final ScrollController scrollController;

  @override
  ConsumerState<_ChatProductPreview> createState() =>
      _ChatProductPreviewState();
}

class _ChatProductPreviewState extends ConsumerState<_ChatProductPreview> {
  _Phase _phase = _Phase.loading;
  BusinessProfile? _business;
  BusinessProduct? _product;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = ref.read(businessServiceProvider);
    final ref0 = widget.reference;
    try {
      final verified = await ref0.loadVerified(service);
      if (!mounted) return;
      setState(() {
        _business = verified?.business;
        _product = verified?.product;
        _phase = verified == null ? _Phase.unavailable : _Phase.ready;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _phase = _Phase.failed);
    }
  }

  void _dismiss() => Navigator.of(context).pop();

  void _openInStore() {
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: switch (_phase) {
        _Phase.loading => _LoadingState(colors: colors),
        _Phase.failed => Column(
          children: [
            Text(
              'Could not load this item',
              style: TextStyle(color: colors.textPrimary),
            ),
            _SecondaryButton(
              colors: colors,
              label: 'Try again',
              onTap: () {
                setState(() => _phase = _Phase.loading);
                _load();
              },
            ),
            _SecondaryButton(colors: colors, label: 'Close', onTap: _dismiss),
          ],
        ),
        _Phase.unavailable => _UnavailableState(
          colors: colors,
          onClose: _dismiss,
        ),
        _Phase.ready => _ReadyState(
          colors: colors,
          business: _business!,
          product: _product!,
          onOpen: _openInStore,
          onClose: _dismiss,
        ),
      },
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 260,
      child: Center(child: AzTurning(size: 26, color: colors.accent)),
    );
  }
}

class _UnavailableState extends StatelessWidget {
  const _UnavailableState({required this.colors, required this.onClose});

  final AzamanColors colors;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colors.softSurface,
            borderRadius: AzRadius.brLg,
          ),
          child: Icon(
            HugeIconsStroke.package,
            color: colors.textTertiary,
            size: 26,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'This item isn’t available',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'It may have sold out or the store is no longer open. The link still '
          'works if it comes back.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 20),
        _SecondaryButton(colors: colors, label: 'Close', onTap: onClose),
      ],
    );
  }
}

/// Identity comes only from the confirmed listing, never the shared payload.
class _MerchantLabel extends StatelessWidget {
  const _MerchantLabel(this.name, this.accent, this.child, {this.logo});
  final String name;
  final Color? accent;
  final Widget child;
  final String? logo;

  @override
  Widget build(BuildContext context) {
    final paint = accent;
    final url = _photos([logo]).firstOrNull;
    if (paint == null && url == null) return child;
    final fill = paint ?? Theme.of(context).colorScheme.surface;
    final fallback = ColoredBox(
      color: fill,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            merchantInitials(name),
            style: TextStyle(
              color: merchantInk(fill),
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            key: const ValueKey('listing-identity'),
            width: 40,
            height: 40,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(13),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: url == null
                  ? fallback
                  : AzamanNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => fallback,
                      errorWidget: (_, __, ___) => fallback,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: child),
      ],
    );
  }
}

class _ReadyState extends StatelessWidget {
  const _ReadyState({
    required this.colors,
    required this.business,
    required this.product,
    required this.onOpen,
    required this.onClose,
  });

  final AzamanColors colors;
  final BusinessProfile business;
  final BusinessProduct product;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    // Only public https photos and our own locally drawn art belong in the
    // swipe; other schemes are never fetched here.
    final photos = _photos(product.imageUrls);
    final priceExact = AzMoney.ghsExact(product.priceGhs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (photos.isNotEmpty || product.soldOut)
          SizedBox(
            height: (MediaQuery.sizeOf(context).height * .26).clamp(
              120.0,
              260.0,
            ),
            child: _PhotoSwiper(
              colors: colors,
              photos: photos,
              soldOut: product.soldOut,
            ),
          ),
        const SizedBox(height: 16),
        _MerchantLabel(
          business.businessName,
          business.storefrontAccent,
          Text(
            business.businessName.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          logo: business.logoUrl,
        ),
        const SizedBox(height: 6),
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w800,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              priceExact ?? '—',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (priceExact != null && product.hasOptions) ...[
              const SizedBox(width: 8),
              Text(
                'before options',
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ],
          ],
        ),
        if (product.description != null &&
            product.description!.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            product.description!.trim(),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 20),
        _PrimaryButton(
          colors: colors,
          label: 'Open in store',
          icon: HugeIconsStroke.store01,
          onTap: onOpen,
        ),
        const SizedBox(height: 10),
        if (business.category == 'RETAIL') ...[
          _SecondaryButton(
            colors: colors,
            label: 'Ask the shop',
            onTap: () {
              if (ModalRoute.of(context)?.isCurrent != true) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ProductQuestionScreen(
                    business: business,
                    product: product,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
        _SecondaryButton(colors: colors, label: 'Not now', onTap: onClose),
      ],
    );
  }
}

/// The swipeable photo strip. Swiping is a direct manipulation, so it is kept
/// under reduce-motion; only the dot indicator's own tween is dropped there.
class _PhotoSwiper extends StatefulWidget {
  const _PhotoSwiper({
    required this.colors,
    required this.photos,
    required this.soldOut,
  });

  final AzamanColors colors;
  final List<String> photos;
  final bool soldOut;

  @override
  State<_PhotoSwiper> createState() => _PhotoSwiperState();
}

class _PhotoSwiperState extends State<_PhotoSwiper> {
  late final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final photos = widget.photos;
    final shape = ClipRRect(
      borderRadius: AzRadius.brLg,
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: photos.isEmpty
            ? Container(
                color: colors.softSurface,
                alignment: Alignment.center,
                child: Icon(
                  HugeIconsStroke.image01,
                  color: colors.textTertiary,
                  size: 34,
                ),
              )
            : PageView.builder(
                controller: _controller,
                itemCount: photos.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => AzamanNetworkImage(
                  imageUrl: photos[i],
                  fit: BoxFit.cover,
                  semanticLabel: 'Photo ${i + 1} of ${photos.length}',
                  errorWidget: (_, __, ___) =>
                      Container(color: colors.softSurface),
                ),
              ),
      ),
    );

    return Stack(
      alignment: Alignment.center,
      children: [
        shape,
        if (widget.soldOut)
          Positioned(
            top: 10,
            left: 10,
            child: _Chip(colors: colors, label: 'Sold out today'),
          ),
        if (photos.length > 1)
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: _Dots(
              count: photos.length,
              index: _index,
              color: Colors.white,
            ),
          ),
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.color});

  final int count;
  final int index;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (i) {
        final active = i == index;
        final dot = Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: color.withValues(alpha: active ? 0.95 : 0.5),
            borderRadius: AzRadius.brPill,
          ),
        );
        if (!animate) return dot;
        return AnimatedContainer(
          duration: MotionTokens.control,
          curve: MotionTokens.enter,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: color.withValues(alpha: active ? 0.95 : 0.5),
            borderRadius: AzRadius.brPill,
          ),
        );
      }),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.colors, required this.label});

  final AzamanColors colors;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.danger,
        borderRadius: AzRadius.brPill,
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.colors,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final AzamanColors colors;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.accent,
      borderRadius: AzRadius.brLg,
      child: InkWell(
        onTap: onTap,
        borderRadius: AzRadius.brLg,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colors.onAccent, size: 19),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: colors.onAccent,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.colors,
    required this.label,
    required this.onTap,
  });

  final AzamanColors colors;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: AzRadius.brLg,
      child: InkWell(
        onTap: onTap,
        borderRadius: AzRadius.brLg,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
