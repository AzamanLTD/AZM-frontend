import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/core/collection_products.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/widgets/product_grid_widget.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

typedef _Target = ({String bizId, String? collectionId});
typedef _Selection = ({
  StorefrontBusinessInfo business,
  String store,
  DateTime publishedAt,
  Map<String, dynamic> props,
  List<Map<String, dynamic>> items,
  int missing,
  MarketplaceShare? share,
});

// Read the live catalogue rather than the general store's cached first page.
// The same publication must supply both the tile and the extra catalogue rows.
final _collection = FutureProvider.autoDispose.family<_Selection?, _Target>((
  ref,
  target,
) async {
  final id = target.collectionId;
  if (id == null || collectionLocation(target.bizId, id) == null) return null;
  final businesses = ref.watch(businessServiceProvider);
  final storefront = ref.watch(storefrontServiceProvider);
  try {
    final business = await businesses.getBusinessByBizId(target.bizId);
    if (business == null ||
        business.isSuspended ||
        business.bizId != target.bizId ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(business.id)) {
      return null;
    }
    final (page, data) = await (
      storefront.renderStorefront(business.id),
      storefront.getStorefrontProducts(business.id),
    ).wait;
    final store = data['business'];
    final published = page?.publishedAt;
    if (page == null ||
        page.business.bizId != target.bizId ||
        published == null ||
        data['hasStorefront'] != true ||
        store is! Map ||
        store['id'] != business.id ||
        store['isPubliclyDiscoverable'] != true ||
        store['storefrontDisabled'] != false ||
        store['isPausedByOwner'] != false ||
        data['publishedAt'] is! String ||
        DateTime.tryParse(
              data['publishedAt'] as String,
            )?.isAtSameMomentAs(published) !=
            true) {
      return null;
    }
    final matches = page.layout.tiles.where((t) => t.id == id);
    if (matches.length != 1 || matches.single.widgetType != 'product_grid') {
      return null;
    }
    final props = matches.single.props;
    final raw = props['productIds'];
    final picks = ProductGridWidget.picksOf(props);
    // Ordinary product grids may fall back to the general shelf. A shared
    // collection must be an explicit, unambiguous list of public items.
    if (raw is! List ||
        picks.isEmpty ||
        raw.length != picks.length ||
        picks.any((p) => !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(p))) {
      return null;
    }
    final catalogue = collectionProducts(data).where(
      (item) =>
          item['isAvailable'] == true &&
          item['isActive'] != false &&
          (item['businessProfileId'] == null ||
              item['businessProfileId'] == business.id),
    );
    final items = ProductGridWidget.itemsOf(props, catalogue.toList());
    final heading = props['title'];
    final title = heading is String && heading.trim().isNotEmpty
        ? heading.trim()
        : 'Collection';
    final soldOut = items.where((item) => item['soldOut'] == true).length;
    return (
      business: page.business,
      store: business.id,
      publishedAt: published,
      props: {...props, 'title': title},
      items: items,
      missing: picks.length - items.length + soldOut,
      share: items.length == soldOut
          ? null
          : MarketplaceShare.collection(
              bizId: target.bizId,
              businessName: page.business.name,
              collectionId: id,
              title: title,
            ),
    );
  } on ApiException catch (e) {
    if (const {403, 404, 410}.contains(e.statusCode)) return null;
    rethrow;
  }
});

/// A shared shelf opens in place over the conversation. Only selecting a
/// current item enters the shop or restaurant's own product flow.
class SharedCollection extends ConsumerStatefulWidget {
  const SharedCollection({
    super.key,
    required this.bizId,
    required this.collectionId,
  });

  final String bizId;
  final String? collectionId;

  @override
  ConsumerState<SharedCollection> createState() => _SharedCollectionState();
}

class _SharedCollectionState extends ConsumerState<SharedCollection>
    with WidgetsBindingObserver {
  _Target get _target =>
      (bizId: widget.bizId, collectionId: widget.collectionId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(_collection(_target));
    }
  }

  Future<_Selection?> _reload() async {
    try {
      return await ref.refresh(_collection(_target).future);
    } catch (_) {
      // The provider presents the failure with an explicit retry.
      return null;
    }
  }

  Future<void> _open(_Selection shown, String id) async {
    final target = _target;
    final current = await _reload();
    if (!mounted ||
        target != _target ||
        current == null ||
        ModalRoute.of(context)?.isCurrent != true ||
        ref.read(_collection(target)).asData?.value != current) {
      return;
    }
    final item = current.items.where((p) => p['id'] == id).firstOrNull;
    if (current.store != shown.store ||
        !current.publishedAt.isAtSameMomentAs(shown.publishedAt) ||
        item == null ||
        item['soldOut'] == true ||
        item['priceGhs'] !=
            shown.items.firstWhere((p) => p['id'] == id)['priceGhs']) {
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage('This collection changed. Review the latest items.'),
      );
      return;
    }
    await context.push<void>('/business/${target.bizId}?product=$id');
    if (mounted && _target == target) ref.invalidate(_collection(target));
  }

  Widget _problem(String message) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(
            onPressed: _reload,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_collection(_target));
    final data = state.asData?.value;
    final share = state.isLoading ? null : data?.share;
    return AzTwoTonePage(
      title: data?.business.name ?? 'Collection',
      actions: [
        if (share != null)
          AzFrameIconButton(
            icon: HugeIconsStroke.share01,
            label: 'Share collection',
            onTap: () => showMarketplaceShareSheet(context, share),
          ),
      ],
      body: state.when(
        skipLoadingOnRefresh: false,
        loading: () => const AzLoadingRows(label: 'Loading collection'),
        error: (_, _) => _problem('This collection could not be loaded.'),
        data: (view) {
          if (view == null) return _problem('This collection is unavailable.');
          return AzPullToRefresh(
            onRefresh: () async {
              await _reload();
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (view.business.isTesting)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: TestingTag(),
                  ),
                if (view.missing > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      view.missing == 1
                          ? '1 item is unavailable.'
                          : '${view.missing} items are unavailable.',
                    ),
                  ),
                ProductGridWidget(
                  props: view.props,
                  business: view.business,
                  shared: (items: view.items, open: (id) => _open(view, id)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
