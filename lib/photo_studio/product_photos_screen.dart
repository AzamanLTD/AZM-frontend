// lib/photo_studio/product_photos_screen.dart
// =============================================================================
// Product photos: the job, for whoever does it.
//
// A business can hand its catalogue's pictures to one person (the
// products.photos.manage right) without handing them prices or stock. This
// is that person's screen: every product with its picture, the ones still
// without one first. Tap a product, shoot or choose a photo, edit it in the
// studio, and it is saved as that product's main picture.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/business_models.dart';
import '../providers/theme_provider.dart';
import '../services/business_service.dart';
import 'photo_studio.dart';

/// The rights that let someone change product pictures.
const productPhotoRights = [
  'products.photos.manage',
  'restaurant.menu.manage',
  'retail.manage',
];

/// Opens the studio for one product. Swapped out in tests.
typedef ProductPhotoMaker =
    Future<ProductPhoto?> Function(
      BuildContext context,
      BusinessProduct product,
    );

class ProductPhotosScreen extends ConsumerStatefulWidget {
  const ProductPhotosScreen({super.key, this.service, this.makePhoto});

  final BusinessService? service;
  final ProductPhotoMaker? makePhoto;

  @override
  ConsumerState<ProductPhotosScreen> createState() =>
      _ProductPhotosScreenState();
}

class _ProductPhotosScreenState extends ConsumerState<ProductPhotosScreen> {
  late final BusinessService _service = widget.service ?? BusinessService();
  List<BusinessProduct>? _products;
  String? _error;

  /// Products whose new photo is on its way to the server.
  final Set<String> _saving = {};

  /// Photos that are uploaded but not yet confirmed on their product. Kept
  /// until they are, so a missed message never costs the shoot and the edit.
  final Map<String, ProductPhoto> _unsaved = {};

  /// Counts loads, so only the latest one is shown.
  int _loadSeq = 0;

  /// Products saved since the latest load began. Its answer may have been
  /// read before they were, and showing it would put the old pictures back
  /// (and the next save would then write the old list over the new photo).
  final Map<String, BusinessProduct> _savedSinceLoad = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final load = ++_loadSeq;
    _savedSinceLoad.clear();
    setState(() => _error = null);
    try {
      final all = <BusinessProduct>[];
      String? cursor;
      // The whole catalogue, a page at a time; a shop's list is short.
      for (var page = 0; page < 20; page++) {
        final result = await _service.getMyProducts(limit: 50, cursor: cursor);
        all.addAll(result.products);
        cursor = result.nextCursor;
        if (!result.hasMore || cursor == null || result.products.isEmpty) break;
      }
      if (!mounted || load != _loadSeq) return;
      for (var i = 0; i < all.length; i++) {
        all[i] = _savedSinceLoad[all[i].id] ?? all[i];
      }
      // Products still without a picture first: that is the work to do.
      all.sort((a, b) {
        final byPhoto = (a.primaryImage == null ? 0 : 1).compareTo(
          b.primaryImage == null ? 0 : 1,
        );
        return byPhoto != 0
            ? byPhoto
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      setState(() => _products = all);
    } catch (e) {
      if (!mounted || load != _loadSeq) return;
      if (_products != null && refusalStatus(e) != 403) {
        // The list already here is still worth working from.
        _say('The products could not be refreshed. Pull down to try again.');
        return;
      }
      setState(() {
        _error = refusalStatus(e) == 403
            ? 'You are not allowed to see this business\'s products. Ask the owner for the product photos right.'
            : 'The products could not be loaded. Pull down to try again.';
      });
    }
  }

  Future<void> _shoot(BusinessProduct product) async {
    if (_saving.contains(product.id)) return;
    final waiting = _unsaved[product.id];
    if (waiting != null) {
      final saveIt = await _askAboutUnsaved(product);
      if (saveIt == null || !mounted) return;
      if (saveIt) return _attach(product, waiting);
    }
    final accent = ref.read(themeProvider).colors.accent;
    final make = widget.makePhoto;
    final photo = make != null
        ? await make(context, product)
        : await openProductPhotoStudio(
            context,
            accent: accent,
            title: product.name,
          );
    if (photo == null || !mounted) return;
    await _attach(product, photo);
  }

  /// Puts an uploaded photo on its product. The upload is already done, so a
  /// failure here can be tried again without shooting and editing again.
  Future<void> _attach(BusinessProduct product, ProductPhoto photo) async {
    if (!mounted || _saving.contains(product.id)) return;
    setState(() {
      _saving.add(product.id);
      _unsaved[product.id] = photo;
    });
    // As the product is now: it may have been refreshed since the photo was
    // taken.
    final latest = (_products ?? const <BusinessProduct>[]).firstWhere(
      (p) => p.id == product.id,
      orElse: () => product,
    );
    try {
      final updated = await _service.updateProductPhotos(
        product.id,
        imageUrls: photo.firstAmong(latest.imageUrls),
        media: photo.media,
      );
      if (!mounted) return;
      if (updated.id != product.id ||
          updated.businessProfileId != product.businessProfileId ||
          updated.primaryImage != photo.imageUrl) {
        throw const FormatException('The product photo was not confirmed.');
      }
      setState(() {
        _saving.remove(product.id);
        _unsaved.remove(product.id);
        _savedSinceLoad[updated.id] = updated;
        _products = [
          for (final p in _products ?? const <BusinessProduct>[])
            p.id == updated.id ? updated : p,
        ];
      });
      _say('${product.name} has its new photo.');
    } catch (e) {
      if (!mounted) return;
      final refused = refusalStatus(e) == 403;
      setState(() {
        _saving.remove(product.id);
        if (refused) _unsaved.remove(product.id);
      });
      if (refused) {
        _say('You are not allowed to change this product\'s photo.');
      } else {
        _say(
          'The photo was uploaded but could not be saved on the product. Try again.',
          retry: () {
            // Only the photo still waiting: a newer one may have replaced it.
            if (identical(_unsaved[product.id], photo)) {
              _attach(product, photo);
            }
          },
        );
      }
    }
  }

  /// True to save the waiting photo, false to take another, null for neither.
  Future<bool?> _askAboutUnsaved(BusinessProduct product) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('This photo is not saved yet'),
      content: Text(
        'The new photo for ${product.name} was uploaded but is not on the product. Save it now, or take another.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Take another'),
        ),
        TextButton(
          key: const ValueKey('product-photo-save-waiting'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save it'),
        ),
      ],
    ),
  );

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave before the photos are saved?'),
        content: Text(
          _unsaved.length == 1
              ? '1 new photo is not on its product yet and may be lost.'
              : '${_unsaved.length} new photos are not on their products yet and may be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    // Its "Try again" would do nothing once this screen is gone.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    Navigator.of(context).pop();
  }

  void _say(String message, {VoidCallback? retry}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          // Long enough to notice and reach.
          duration: Duration(seconds: retry == null ? 4 : 20),
          action: retry == null
              ? null
              : SnackBarAction(label: 'Try again', onPressed: retry),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final products = _products;
    final missing = products?.where((p) => p.primaryImage == null).length ?? 0;
    return PopScope(
      canPop: _unsaved.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        backgroundColor: colors.scaffoldBackground,
        appBar: AppBar(
          backgroundColor: colors.scaffoldBackground,
          foregroundColor: colors.textPrimary,
          elevation: 0,
          title: const Text('Product photos'),
        ),
        body: RefreshIndicator(
          color: colors.accent,
          onRefresh: _load,
          child: _error != null
              ? ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                )
              : products == null
              ? Center(
                  child: CircularProgressIndicator(
                    color: colors.accent,
                    strokeWidth: 2.4,
                    semanticsLabel: 'Loading products',
                  ),
                )
              : products.isEmpty
              ? ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'There are no products yet. Once the business adds some, they appear here for their photos.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Text(
                          missing == 0
                              ? 'Every product has a photo. Tap one to retake it.'
                              : missing == 1
                              ? '1 product still needs a photo. Tap it to take one.'
                              : '$missing products still need a photo. Tap one to take it.',
                          key: const ValueKey('product-photos-summary'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 200,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.78,
                            ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => _ProductPhotoCard(
                            product: products[i],
                            colors: colors,
                            saving: _saving.contains(products[i].id),
                            unsaved: _unsaved.containsKey(products[i].id),
                            onTap: () => _shoot(products[i]),
                          ),
                          childCount: products.length,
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

class _ProductPhotoCard extends StatelessWidget {
  const _ProductPhotoCard({
    required this.product,
    required this.colors,
    required this.saving,
    required this.unsaved,
    required this.onTap,
  });

  final BusinessProduct product;
  final AzamanColors colors;
  final bool saving;

  /// A new photo is waiting to be saved on this product.
  final bool unsaved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = product.primaryImage;
    return Semantics(
      container: true,
      button: true,
      enabled: !saving,
      onTap: saving ? null : onTap,
      // The label says it all; the card's own texts would only repeat it.
      excludeSemantics: true,
      label: saving
          ? '${product.name}. Saving its new photo.'
          : unsaved
          ? '${product.name}. New photo not saved yet.'
          : image == null
          ? '${product.name}. No photo yet.'
          : '${product.name}. Retake photo.',
      child: InkWell(
        key: ValueKey('product-photo-${product.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: saving ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: image == null
                  ? colors.accent.withValues(alpha: 0.55)
                  : colors.border,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      AzamanNetworkImage(
                        imageUrl: image,
                        errorWidget: (_, _, _) => _empty(
                          Icons.broken_image_outlined,
                          'Photo missing',
                        ),
                      )
                    else
                      _empty(Icons.add_a_photo_outlined, 'No photo yet'),
                    if (unsaved && !saving)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: double.infinity,
                          color: colors.surface,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Text(
                            'New photo not saved',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.danger,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (saving)
                      ColoredBox(
                        color: colors.surface.withValues(alpha: 0.8),
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(IconData icon, String label) => ColoredBox(
    color: colors.card,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: colors.accent, size: 26),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 12),
        ),
      ],
    ),
  );
}
