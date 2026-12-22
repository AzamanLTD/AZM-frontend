import 'dart:convert';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';

/// Bound by the restaurant page, never by a typed request or a model.
class MenuTarget {
  const MenuTarget({
    required this.bizId,
    required this.businessId,
    required this.label,
    required this.locationId,
    required this.open,
    required this.tableId,
  });
  final String bizId, businessId, label;
  final String? locationId, tableId;
  final void Function(MenuHit) open;

  bool samePlace(MenuTarget? other) =>
      other != null &&
      other.businessId == businessId &&
      other.bizId == bizId &&
      other.locationId == locationId &&
      other.tableId == tableId;

  Future<List<MenuHit>> read(ApiClient api) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(bizId) || businessId.isEmpty) {
      throw const FormatException('Invalid restaurant');
    }
    final url = Uri(
      path: '/business/$bizId/menu',
      queryParameters: locationId == null ? null : {'locationId': locationId!},
    );
    final response = await api
        .get(url.toString(), requireAuth: false)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw const FormatException('Menu unavailable');
    }
    return decodeMenu(jsonDecode(response.body));
  }

  List<MenuHit> decodeMenu(Object? body) {
    const bad = FormatException('Menu could not be verified');
    if (body is! Map ||
        body['success'] != true ||
        body['locationId'] != locationId ||
        body['sections'] is! List ||
        body['uncategorised'] is! List) {
      throw bad;
    }
    final seen = <String>{};
    final result = <MenuHit>[];
    bool scoped(Map row) =>
        row['businessProfileId'] == businessId &&
        (row['locationId'] == null || row['locationId'] == locationId);
    void collect(Object? products, bool? serving, String? section) {
      if (products is! List) throw bad;
      for (final row in products) {
        if (row is! Map<String, dynamic> ||
            !scoped(row) ||
            row['id'] is! String ||
            (row['id'] as String).trim().isEmpty ||
            !seen.add(row['id']) ||
            row['name'] is! String ||
            (row['name'] as String).trim().isEmpty ||
            row['isActive'] != true) {
          throw bad;
        }
        final item = BusinessProduct.fromJson(row);
        final status = switch ((row['soldOut'], serving)) {
          (true, _) => 'Sold out',
          (_, false) => 'Outside serving hours',
          (false, true) when row['isAvailable'] != false =>
            'Available on the menu',
          _ => 'Availability unconfirmed',
        };
        result.add(MenuHit(item, status, section));
      }
    }

    for (final section in body['sections']) {
      if (section is! Map || !scoped(section) || section['isActive'] != true) {
        throw bad;
      }
      collect(
        section['products'],
        section['availableNow'] as bool?,
        section['name'] as String?,
      );
    }
    collect(body['uncategorised'], true, null);
    return result;
  }
}

class MenuHit {
  const MenuHit(this.item, this.status, this.section);
  final BusinessProduct item;
  final String status;
  final String? section;
  bool get canReview =>
      status == 'Available on the menu' && item.priceGhs != null;
  bool unchanged(MenuHit other) =>
      canReview &&
      other.canReview &&
      item.id == other.item.id &&
      item.name == other.item.name &&
      item.priceGhs == other.item.priceGhs &&
      item.businessProfileId == other.item.businessProfileId &&
      item.locationId == other.item.locationId &&
      section == other.section;
  String get details => [
    if (section != null) section!,
    status,
    item.priceGhs == null ? 'Price —' : 'GH₵ ${item.priceGhs}',
  ].join(' · ');
}

String _words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

String? dishQuery(String input, {bool bare = false}) {
  if (input.length > 180) return null;
  final text = _words(input);
  final match = RegExp(
    r'^(?:do (?:they|you) (?:have|serve|sell)|can i (?:get|order)|i want(?: to order)?|show me|find|order|is there|is) (.+)$',
  ).firstMatch(text);
  if (match == null && !bare) return null;
  final term = (match?.group(1) ?? text)
      .replaceFirst(
        RegExp(r' (?:available|on the menu|in stock|today|please)$'),
        '',
      )
      .trim();
  return term.length < 2 ? null : term;
}

List<MenuHit> searchDishes(List<MenuHit> items, String term) {
  final parts = term.split(' ').toSet();
  return items
      .where(
        (hit) => _words(hit.item.name).split(' ').toSet().containsAll(parts),
      )
      .toList();
}

bool dietaryQuestion(String input) => RegExp(
  r'\b(?:no|not|never|without|except|avoid|exclude|excluding|allerg\w*|intoleran\w*|free|vegan|vegetarian|halal|kosher|safe|contains?|ingredients?|cannot|don t|can t)\b',
).hasMatch(_words(input));
