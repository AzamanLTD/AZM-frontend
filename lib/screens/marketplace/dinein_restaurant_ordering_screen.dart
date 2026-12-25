import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_book_tab.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class DineInRestaurantOrderingScreen extends ConsumerStatefulWidget {
  final DineInTab tab;

  const DineInRestaurantOrderingScreen({super.key, required this.tab});

  @override
  ConsumerState<DineInRestaurantOrderingScreen> createState() =>
      _DineInRestaurantOrderingScreenState();
}

class _DineInRestaurantOrderingScreenState
    extends ConsumerState<DineInRestaurantOrderingScreen> {
  BusinessProfile? _business;
  List<CatalogSection> _sections = const [];
  List<BusinessProduct> _uncategorisedProducts = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bizId = widget.tab.businessBizId;
    if (bizId == null || bizId.isEmpty) {
      setState(() => _error = 'This restaurant is no longer available.');
      return;
    }

    try {
      final business = await BusinessService().getBusinessByBizId(bizId);
      if (business == null) {
        if (mounted)
          setState(() => _error = 'This restaurant is no longer available.');
        return;
      }

      final locationId = widget.tab.locationId;
      final menuUri = locationId == null || locationId.isEmpty
          ? '/business/$bizId/menu'
          : '/business/$bizId/menu?locationId=${Uri.encodeQueryComponent(locationId)}';
      final response = await apiClient.get(menuUri, requireAuth: false);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawSections = body['sections'] as List<dynamic>? ?? const [];
      final rawUncategorised =
          (body['uncategorised'] ?? body['uncategorisedProducts'])
              as List<dynamic>? ??
          const [];

      // The menu carries each item's cedi price (priceGhs, backend #447).
      // An older server's menu has none; then the storefront product read
      // fills them in (best effort — without it the menu keeps its prices).
      Map<String, String> ghsById = const {};
      if (!menuCarriesGhsPrices(body)) {
        try {
          ghsById = ghsPricesFromStorefrontProducts(
            await ref.read(storefrontProductsProvider(business.id).future),
          );
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _business = business;
        _sections = sectionsWithServerGhsPrices(
          rawSections
              .whereType<Map<String, dynamic>>()
              .map(CatalogSection.fromJson)
              .toList(growable: false),
          ghsById,
        );
        _uncategorisedProducts = withServerGhsPrices(
          rawUncategorised
              .whereType<Map<String, dynamic>>()
              .map(BusinessProduct.fromJson)
              .toList(growable: false),
          ghsById,
        );
      });
    } catch (error) {
      if (mounted) setState(() => _error = plainError(error));
    }
  }

  Future<void> _addToTab(
    BusinessProduct product,
    Map<String, String> selections,
    int quantity,
  ) async {
    final item = await ref
        .read(dineInTabProvider(widget.tab.id).notifier)
        .addItem(
          widget.tab.id,
          productId: product.id,
          selection: selections,
          quantity: quantity,
        );
    if (!mounted) return;
    if (item == null) {
      throw StateError(
        'The restaurant could not add this dish to the open tab.',
      );
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(azMessage('${product.name} added to your table tab.'));
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final business = _business;

    if (_error != null) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          title: const Text('Order at the restaurant'),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(HugeIconsStroke.arrowLeft01),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        ),
      );
    }

    if (business == null) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          title: const Text('Order at the restaurant'),
        ),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: SkeletonList(itemHeight: 84, count: 4),
        ),
      );
    }

    final tableContext =
        widget.tab.tableLabel == null || widget.tab.tableLabel!.isEmpty
        ? 'Dine-in'
        : 'Dine-in · ${widget.tab.tableLabel}';

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: Text(
          business.businessName,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(HugeIconsStroke.arrowLeft01, color: colors.textSecondary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            color: colors.surface,
            child: Row(
              children: [
                Icon(
                  HugeIconsStroke.restaurantTable,
                  size: 18,
                  color: colors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tableContext,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'Open tab',
                  style: TextStyle(color: colors.textTertiary, fontSize: 10.5),
                ),
              ],
            ),
          ),
          Expanded(
            child: BusinessBookTab(
              business: business,
              colors: colors,
              menuSections: _sections,
              uncategorisedProducts: _uncategorisedProducts,
              dineInContext: tableContext,
              onDineInAddToTab: _addToTab,
            ),
          ),
        ],
      ),
    );
  }
}
