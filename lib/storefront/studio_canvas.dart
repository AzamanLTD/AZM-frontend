import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/business_models.dart';
import '../widgets/az_message.dart';
import 'models/store_presentation.dart';
import 'widgets/eat_presentation.dart';
import 'widgets/shop_presentation.dart';

/// A local, read-only view of one unsaved catalogue. The editor owns the
/// draft. This entry point has no sign-in, order or publishing actions.
class StudioDraft {
  StudioDraft._(
    this.revision,
    this.category,
    this.name,
    this.branchLabel,
    this.brand,
    this.presentation,
    this.products,
    this.groups,
  );

  final int revision;
  final String category, name;
  final String? branchLabel;
  final Color? brand;
  final StorePresentation presentation;
  final List<BusinessProduct> products;
  final Map<String, String> groups;

  static final _image = RegExp(
    r'^https://res\.cloudinary\.com/[\w-]+/image/upload/[\w./%-]+$',
  );

  /// Ignore unrelated messages and out-of-order updates. Reject drafts that
  /// cannot be represented faithfully, so the editor can return to its preview.
  static StudioDraft? read(String message, String session, int lastRevision) {
    if (message.length > 2000000) throw const FormatException();
    final data = jsonDecode(message);
    if (data is! Map ||
        data['type'] != 'azaman.studio.render' ||
        data['session'] != session) {
      return null;
    }
    final revision = data['revision'];
    if (revision is! int || revision <= lastRevision) return null;
    final category = data['category'];
    final name = data['name'];
    final experience = data['experience'];
    final entries = data['products'];
    if (data['version'] != 1 ||
        (category != 'RETAIL' && category != 'FOOD_BEVERAGE') ||
        name is! String ||
        experience is! Map ||
        entries is! List ||
        entries.isEmpty ||
        entries.length > 500) {
      throw const FormatException();
    }
    final design = StorePresentation.fromExperience(experience, category);
    if (design == null ||
        (experience['styling'] != null && design.styling == null) ||
        (experience['components'] != null && design.components == null) ||
        (experience['sections'] != null &&
            design.components?.sections == null)) {
      throw const FormatException();
    }
    // A split header displays exactly one published location. The portal
    // resolves that choice. Never accept an address object or a list here.
    final branch = data['branchLabel'];
    if (data.containsKey('branchLabel') &&
        (design.components?['header'] != 'split' ||
            branch is! String ||
            branch.trim().isEmpty ||
            branch.length > 120 ||
            RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]').hasMatch(branch))) {
      throw const FormatException();
    }
    final ids = <String>{};
    final products = <BusinessProduct>[];
    final groups = <String, String>{};
    for (final item in entries) {
      if (item is! Map<String, dynamic> ||
          item['id'] is! String ||
          (item['id'] as String).isEmpty ||
          !ids.add(item['id']) ||
          item['name'] is! String) {
        throw const FormatException();
      }
      final product = BusinessProduct.fromJson(item);
      if (product.imageUrls.any((url) => !_image.hasMatch(url)) ||
          (product.cutoutUrl != null && !_image.hasMatch(product.cutoutUrl!))) {
        throw const FormatException();
      }
      products.add(product);
      final key = category == 'RETAIL' ? product.catalogSectionId : product.id;
      final group = item['group'];
      if (key != null && group is String && group.isNotEmpty) {
        groups[key] = group;
      }
    }
    final brand = StoreSections.rgb(data['brand']);
    return StudioDraft._(
      revision,
      category,
      name,
      (branch as String?)?.trim(),
      brand == null ? null : Color(brand),
      design,
      products,
      groups,
    );
  }
}

class StudioCanvas extends StatelessWidget {
  const StudioCanvas({super.key, required this.draft});

  final StudioDraft draft;

  @override
  Widget build(BuildContext context) {
    void inspect(BusinessProduct product) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          azMessage(
            'Preview only · ${product.name}',
            stay: const Duration(seconds: 2),
          ),
        );
    }

    // ComponentStore chooses its own Eat or Shop accent when no colour was
    // chosen. Only the older template renderer needs a concrete fallback.
    final brand = draft.brand ?? const Color(0xff264c77);
    return Scaffold(
      body: SingleChildScrollView(
        key: ValueKey((draft.category, draft.presentation.template)),
        child: draft.category == 'RETAIL'
            ? ShopPresentation(
                presentation: draft.presentation,
                products: draft.products,
                brand: brand,
                componentBrand: draft.brand,
                storeName: draft.name,
                branch: draft.branchLabel,
                sectionNames: draft.groups,
                onOpen: inspect,
              )
            : EatPresentation(
                presentation: draft.presentation,
                products: draft.products,
                brand: brand,
                componentBrand: draft.brand,
                storeName: draft.name,
                branch: draft.branchLabel,
                sections: draft.groups,
                onOpen: inspect,
              ),
      ),
    );
  }
}
