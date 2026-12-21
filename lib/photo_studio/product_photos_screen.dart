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
  String? _savingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
      // Products still without a picture first: that is the work to do.
      all.sort((a, b) {
        final byPhoto = (a.primaryImage == null ? 0 : 1).compareTo(
          b.primaryImage == null ? 0 : 1,
        );
        return byPhoto != 0
            ? byPhoto
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (mounted) setState(() => _products = all);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = refusalStatus(e) == 403
            ? 'You are not allowed to see this business\'s products. Ask the owner for the product photos right.'
            : 'The products could not be loaded. Pull down to try again.';
      });
    }
  }

  Future<void> _shoot(BusinessProduct product) async {
    if (_savingId != null) return;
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
    if (!mounted || _savingId != null) return;
    setState(() => _savingId = product.id);
    try {
      final updated = await _service.updateProductPhotos(
        product.id,
        imageUrls: photo.firstAmong(product.imageUrls),
        media: photo.media,
      );
      if (!mounted) return;
      setState(() {
        _savingId = null;
        _products = [
          for (final p in _products ?? const <BusinessProduct>[])
            p.id == updated.id ? updated : p,
        ];
      });
      _say('${product.name} has its new photo.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingId = null);
      if (refusalStatus(e) == 403) {
        _say('You are not allowed to change this product\'s photo.');
      } else {
        _say(
          'The photo was uploaded but could not be saved on the product. Try again.',
          retry: () => _attach(product, photo),
        );
      }
    }
  }

  void _say(String message, {VoidCallback? retry}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          // Long enough to notice and reach: missing it means editing again.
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
    return Scaffold(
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
                          saving: _savingId == products[i].id,
                          onTap: () => _shoot(products[i]),
                        ),
                        childCount: products.length,
                      ),
                    ),
                  ),
                ],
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
    required this.onTap,
  });

  final BusinessProduct product;
  final AzamanColors colors;
  final bool saving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = product.primaryImage;
    return Semantics(
      button: true,
      label: image == null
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
                      Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _empty(
                          Icons.broken_image_outlined,
                          'Photo missing',
                        ),
                      )
                    else
                      _empty(Icons.add_a_photo_outlined, 'No photo yet'),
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
