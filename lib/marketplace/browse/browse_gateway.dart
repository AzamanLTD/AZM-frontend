// The server side of browsing things across shops (GET /api/discovery/*).

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/services/api_client.dart';

typedef BrowsePage = ({List<BrowseCard> cards, String? next});

/// Browsing across shops is not switched on at the server.
class BrowseOffException implements Exception {
  const BrowseOffException();
}

/// The place in the feed is no longer kept: start again from the top.
class BrowseCursorException implements Exception {
  const BrowseCursorException();
}

class BrowseGateway {
  BrowseGateway([ApiClient? api]) : _api = api ?? ApiClient();
  final ApiClient _api;

  Future<BrowsePage> feed(
    String category, {
    String? subcategory,
    String? query,
    String? cursor,
  }) => _page('/discovery/feed', {
    'category': category,
    'subcategory': ?subcategory,
    if (query != null && query.isNotEmpty) 'q': query,
    'cursor': ?cursor,
  });

  Future<BrowsePage> saved({String? cursor}) =>
      _page('/discovery/saved', {'cursor': ?cursor});

  /// The first card is the one in the middle.
  Future<List<BrowseCard>> carousel(String category) async =>
      (await _page('/discovery/carousel', {'category': category})).cards;

  /// What stands between the pictures; none for a server without them.
  Future<List<BrowseBanner>> banners(String category) async {
    final body = await _get('/discovery/banners', {'category': category});
    return [
      if (body['banners'] case final List<Object?> rows)
        for (final row in rows) ?BrowseBanner.tryParse(row),
    ];
  }

  Future<List<BrowseSubcategory>> subcategories(String category) async {
    final body = await _get('/discovery/subcategories', {'category': category});
    final groups = body['categories'];
    return [
      if (groups is List)
        for (final g in groups)
          if (g is Map &&
              g['category'] == category &&
              g['subcategories'] is List)
            for (final s in g['subcategories'] as List)
              if (s is Map && s['id'] is String && s['label'] is String)
                BrowseSubcategory(s['id'] as String, s['label'] as String),
    ];
  }

  /// Answers once the server has kept it.
  Future<void> setSaved(String id, bool on) => _mark(id, 'save', on);
  Future<void> setHidden(String id, bool on) => _mark(id, 'hide', on);

  /// False when the person has "Picks for you" off: stop sending.
  Future<bool> signals(
    String batchId,
    List<({String id, String kind})> events,
  ) async {
    final res = await _api.post('/discovery/signals', {
      'batchId': batchId,
      'events': [
        for (final e in events) {'itemId': e.id, 'kind': e.kind},
      ],
    });
    final body = jsonDecode(res.body);
    return body is! Map || body['personal'] != false;
  }

  Future<void> _mark(String id, String mark, bool on) async {
    final path = '/discovery/items/${Uri.encodeComponent(id)}/$mark';
    on ? await _api.put(path, const {}) : await _api.delete(path);
  }

  Future<BrowsePage> _page(String path, Map<String, String> query) async {
    final body = await _get(path, query);
    final rows = body['items'];
    if (rows is! List) throw const FormatException('no items');
    final next = body['nextCursor'];
    return (
      cards: [for (final row in rows) ?BrowseCard.tryParse(row)],
      next: next is String && next.isNotEmpty ? next : null,
    );
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> query,
  ) async {
    try {
      final res = await _api.get(
        query.isEmpty ? path : '$path?${Uri(queryParameters: query).query}',
      );
      final body = jsonDecode(res.body);
      if (body is Map<String, dynamic> && body['success'] == true) return body;
      throw const FormatException('not a browse answer');
    } on ApiException catch (e) {
      if (e.statusCode == 404) throw const BrowseOffException();
      if (e.statusCode == 422 && query.containsKey('cursor')) {
        throw const BrowseCursorException();
      }
      rethrow;
    }
  }
}

final browseGatewayProvider = Provider<BrowseGateway>((_) => BrowseGateway());
