// =============================================================================
// MARKETPLACE SHARE — what a shared store, product or deal carries, and how it
// is sent to an Azaman chat.
//
// Only public listing facts go in: the name, the store, the shop's own cedi
// price, a public photo and the store's azaman.tech link. No basket, chosen
// options, order, address, account or payment detail is ever part of a share.
//
// It is sent as a chat LINK message, which every chat already draws as a card
// that opens the link. The content must stay the bare link: the card opens
// whatever the content says.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/store_price.dart' show cediPesewas;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/router/pending_deep_link.dart'
    show
        collectionLocation,
        kAzamanLinkBase,
        marketplaceLocation,
        storefrontLink,
        validDepartureId;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_media_service.dart' show LinkPreview;
import 'package:azaman/utils/az_money.dart';

enum ListingShortcut { none, store, save, chat }

/// A chat shortcut selects a known route on the same listing. The chat
/// transport already preserves the URL in sent messages and receipts.
/// No external target, price, arbitrary label or executable action travels.
class ListingCard {
  const ListingCard._(this.bizId, this.product, this.shortcut, this.url);

  final String bizId;
  final bool product;
  final ListingShortcut shortcut;
  final String url;

  String withShortcut(ListingShortcut choice) {
    if (!product) {
      return choice == ListingShortcut.none ? '$url?azCard=plain' : url;
    }
    return switch (choice) {
      ListingShortcut.store => '$url&azCard=store',
      ListingShortcut.save => '$url&azCard=save',
      _ => url,
    };
  }

  static ListingCard? parse({
    String? mediaUrl,
    String? content,
    String? previewUrl,
  }) {
    final raw = (mediaUrl ?? content)?.trim();
    if (raw == null ||
        raw.isEmpty ||
        (content != null &&
            content.trim().isNotEmpty &&
            content.trim() != raw) ||
        (previewUrl != null && previewUrl.trim() != raw)) {
      return null;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.hasFragment) return null;
    final path = marketplaceLocation(uri);
    if (path == null || !path.startsWith('/business/')) return null;
    final target = Uri.parse(path);
    if (target.hasQuery && !target.queryParameters.containsKey('product')) {
      return null;
    }
    final canonical = 'https://${uri.host}$path';
    final item = target.hasQuery;
    final shortcut = switch (uri.queryParameters['azCard']) {
      'store' => ListingShortcut.store,
      'save' => ListingShortcut.save,
      'plain' => ListingShortcut.none,
      _ => item ? ListingShortcut.none : ListingShortcut.chat,
    };
    final card = ListingCard._(
      target.pathSegments.last,
      item,
      shortcut,
      canonical,
    );
    return raw == card.withShortcut(shortcut) ? card : null;
  }
}

/// One public thing from the Marketplace, ready to share.
///
/// The factories return null for anything a customer could not open (no public
/// store ID, a suspended store, a product that is off the shelf or belongs to
/// another store). Hide the share control when that happens.
class MarketplaceShare {
  const MarketplaceShare._({
    required this.title,
    required this.storeName,
    required this.link,
    this.detail,
    this.imageUrl,
    this.localArtwork,
    this.isStore = false,
  });

  final String title;
  final String storeName;

  /// A public listing reference. The receiving app reloads its own catalogue.
  final String link;

  /// The price or terms, worded as they were when shared.
  final String? detail;
  final String? imageUrl;
  final bool isStore;

  /// A bundled illustration may appear in the local picker only.
  final String? localArtwork;

  bool get isDeparture => Uri.parse(link).pathSegments.first == 'ride';

  /// A public product listing (carries a `?product=` reference).
  bool get isProduct => Uri.parse(link).queryParameters.containsKey('product');

  /// The product id this share points at, if it is a product share.
  String? get productId => Uri.parse(link).queryParameters['product'];

  /// True when this product can be added to the sharer's own story: it is a
  /// public product and carries a public photo (a story is a visual post, so
  /// there must be an image to show). The server re-validates the product.
  bool get canAddToStory =>
      isProduct && (productId?.isNotEmpty ?? false) && imageUrl != null;

  /// Public timetable fields only. Never include passengers, a seat, or a boarding code.
  static MarketplaceShare? departure({
    required String id,
    required String origin,
    required String destination,
    required String? operatorName,
    required DateTime departureAt,
    required String status,
    required String? fareGhs,
    DateTime? now,
  }) {
    final from = _line(origin);
    final to = _line(destination);
    if (!validDepartureId(id) ||
        from == null ||
        to == null ||
        !const {
          'SCHEDULED',
          'ACTIVE',
          'BOARDING',
          'DELAYED',
        }.contains(status) ||
        !departureAt.isAfter(now ?? DateTime.now())) {
      return null;
    }
    final time = departureAt.toUtc();
    final stamp = time
        .toIso8601String()
        .substring(0, 16)
        .replaceFirst('T', ' ');
    final price = _price(fareGhs);
    return MarketplaceShare._(
      title: '$from \u2192 $to',
      storeName: _line(operatorName) ?? 'Ride',
      detail: [
        '$stamp GMT',
        if (price != null) 'From $price when shared',
      ].join(' \u00b7 '),
      link: '$kAzamanLinkBase/ride/$id',
    );
  }

  /// A chat action needs a plain store address in the message itself. A
  /// sender-provided preview cannot create an action or change its destination.
  static String? storeTarget({
    String? mediaUrl,
    String? content,
    String? previewUrl,
  }) {
    final link = (mediaUrl ?? content)?.trim();
    if (link == null || link.isEmpty) return null;
    if (content != null &&
        content.trim().isNotEmpty &&
        content.trim() != link) {
      return null;
    }
    if (previewUrl != null && previewUrl.trim() != link) return null;
    final path = storefrontLink(link);
    if (path == null || Uri.parse(link).path != path) return null;
    final id = path.split('/').last;
    if (!RegExp(r'^BIZ-[a-zA-Z0-9_-]+$').hasMatch(id)) return null;
    return id;
  }

  static MarketplaceShare? store(BusinessProfile business) {
    final name = _line(business.businessName);
    final link = _storeLink(business.bizId);
    if (business.isSuspended || name == null || link == null) return null;
    return MarketplaceShare._(
      title: name,
      storeName: name,
      link: link,
      imageUrl:
          _publicImage(business.coverImageUrl) ??
          _publicImage(business.logoUrl),
      isStore: true,
    );
  }

  /// Only a published tile's public identity travels with the card. The
  /// recipient loads the current selection and prices on their own device.
  static MarketplaceShare? collection({
    required String bizId,
    required String businessName,
    required String collectionId,
    required String title,
  }) {
    final location = collectionLocation(bizId, collectionId);
    final store = _line(businessName);
    final name = _line(title);
    if (location == null || store == null || name == null) return null;
    return MarketplaceShare._(
      title: name,
      storeName: store,
      link: '$kAzamanLinkBase$location',
      detail: 'Collection',
    );
  }

  static MarketplaceShare? product(
    BusinessProfile business,
    BusinessProduct product,
  ) {
    if (business.isSuspended ||
        !product.isActive ||
        business.id.isEmpty ||
        product.businessProfileId != business.id) {
      return null;
    }
    final price = _price(product.priceGhs);
    return deal(
      bizId: business.bizId,
      businessName: business.businessName,
      title: product.name,
      productId: product.id,
      localArtwork: product.imageUrls
          .where((url) => url.startsWith('art:'))
          .firstOrNull,
      detail: price == null
          ? null
          : product.hasOptions
          ? '$price before options, when shared'
          : '$price when shared',
      imageUrl: product.imageUrls.map(_publicImage).nonNulls.firstOrNull,
    );
  }

  /// A deal, room, trip or any other public offer. [detail] is shown to the
  /// recipient word for word, so pass only public terms, priced in cedis.
  static MarketplaceShare? deal({
    required String? bizId,
    required String businessName,
    required String title,
    String? productId,
    String? roomId,
    String? localArtwork,
    String? detail,
    String? imageUrl,
  }) {
    final link = _storeLink(bizId);
    final target = <String, String>{
      if (productId != null && productId.isNotEmpty) 'product': productId,
      if (roomId != null && roomId.isNotEmpty) 'room': roomId,
    };
    if (target.length > 1) return null;
    final store = _line(businessName);
    final name = _line(title);
    if (link == null || store == null || name == null) return null;
    return MarketplaceShare._(
      title: name,
      storeName: store,
      link: target.isEmpty
          ? link
          : Uri.parse(link).replace(queryParameters: target).toString(),
      localArtwork: localArtwork?.startsWith('art:') == true
          ? localArtwork
          : null,
      detail: _line(detail),
      imageUrl: _publicImage(imageUrl),
    );
  }

  /// The second line of the chat card.
  String get summary => isDeparture
      ? '$storeName \u00b7 $detail'
      : isStore
      ? 'Store on Azaman'
      : [?detail, 'Sold by $storeName'].join(' · ');

  /// Only the in-app send receives this preference. Copy, external share
  /// and story publishing continue to use the original public listing.
  MarketplaceShare forChat({required ListingShortcut shortcut}) {
    final card = ListingCard.parse(content: link);
    if (card == null || (!isStore && !isProduct)) return this;
    return MarketplaceShare._(
      title: title,
      storeName: storeName,
      link: card.withShortcut(shortcut),
      detail: detail,
      imageUrl: imageUrl,
      localArtwork: localArtwork,
      isStore: isStore,
    );
  }

  /// The same share as plain text, for other apps.
  String get text => [title, summary, link].join('\n');

  LinkPreview get preview => LinkPreview(
    url: link,
    title: title,
    description: summary,
    image: imageUrl,
    siteName: 'Azaman Marketplace',
  );

  static String? _storeLink(String? bizId) {
    final id = bizId?.trim() ?? '';
    return id.isEmpty
        ? null
        : '$kAzamanLinkBase/business/${Uri.encodeComponent(id)}';
  }

  static String? _price(String? ghs) =>
      (cediPesewas(ghs) ?? 0) > 0 ? AzMoney.ghsExact(ghs) : null;

  static String? _line(String? raw) {
    final text = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }

  static String? _publicImage(String? raw) {
    final uri = Uri.tryParse(raw?.trim() ?? '');
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri.toString()
        : null;
  }
}

/// A chat the signed-in person can send to.
class ShareRecipient {
  const ShareRecipient({
    required this.id,
    required this.name,
    required this.isGroup,
    this.imageUrl,
    this.quiet = false,
  });

  /// The friendship ID, or the group ID.
  final String id;
  final String name;
  final bool isGroup;
  final String? imageUrl;
  final bool quiet;

  String get key => '${isGroup ? 'group' : 'friend'}-$id';
}

/// [incomplete] is true when some chats could not be loaded, so an empty list
/// is never mistaken for having no chats.
typedef ShareRecipients = ({List<ShareRecipient> chats, bool incomplete});

enum ShareSendResult {
  /// The server stored the message and returned its ID.
  sent,

  /// The server refused it; nothing was sent.
  refused,

  /// No usable answer came back. It may or may not have been sent.
  unconfirmed,
}

/// The outcome of adding a product to the signed-in person's own story.
enum StoryShareResult {
  /// The server created the story and returned its ID.
  added,

  /// The server refused it (e.g. the product is no longer public); none posted.
  refused,

  /// No usable answer came back. It may or may not have posted.
  unconfirmed,
}

final marketplaceShareServiceProvider = Provider<MarketplaceShareService>(
  (ref) => MarketplaceShareService(ref.watch(apiClientProvider)),
);

class MarketplaceShareService {
  const MarketplaceShareService(this._api);

  final ApiClient _api;

  Future<ShareRecipients> recipients() async {
    final (friends, groups) = await (_friends(), _groups()).wait;
    return (
      chats: [...friends.chats, ...groups.chats],
      incomplete: friends.incomplete || groups.incomplete,
    );
  }

  /// Every accepted friend: the server pages this list.
  Future<ShareRecipients> _friends() async {
    final found = <String, ShareRecipient>{};
    final cursors = <String>{};
    String? cursor;
    try {
      do {
        final query = Uri(
          queryParameters: {'limit': '100', 'cursor': ?cursor},
        ).query;
        final res = await _api.get('/friends?$query');
        final body = jsonDecode(res.body) as Map;
        for (final row in body['friends'] as List) {
          if (row is! Map) continue;
          final person = row['friend'] is Map ? row['friend'] as Map : row;
          final id = '${row['friendshipId'] ?? row['id'] ?? ''}';
          if (id.isEmpty) continue;
          found[id] = ShareRecipient(
            id: id,
            name: '${person['displayName'] ?? person['username'] ?? '—'}',
            isGroup: false,
            imageUrl: person['profilePictureUrl']?.toString(),
            quiet: row['muted'] == true || row['blockedByMe'] == true,
          );
        }
        cursor = body['hasMore'] == true
            ? body['nextCursor']?.toString()
            : null;
        // A repeated cursor would page forever.
      } while (cursor != null && cursors.add(cursor));
      return (chats: found.values.toList(), incomplete: cursor != null);
    } catch (_) {
      return (chats: found.values.toList(), incomplete: true);
    }
  }

  Future<ShareRecipients> _groups() async {
    try {
      final body = jsonDecode((await _api.get('/group-chats')).body) as Map;
      return (
        chats: [
          for (final row in body['groups'] as List)
            if (row is Map &&
                row['id'] != null &&
                (row['status'] ?? 'ACTIVE') == 'ACTIVE')
              ShareRecipient(
                id: '${row['id']}',
                name: '${row['name'] ?? '—'}',
                isGroup: true,
                imageUrl: row['avatarUrl']?.toString(),
                quiet: row['muted'] == true,
              ),
        ],
        incomplete: false,
      );
    } catch (_) {
      return (chats: const <ShareRecipient>[], incomplete: true);
    }
  }

  /// Sends [share] to [to] once. Call only from an explicit Send tap: the
  /// server cannot recognise a repeat, so this never retries by itself.
  Future<ShareSendResult> send(
    MarketplaceShare share,
    ShareRecipient to, {
    String? senderId,
    void Function(String id)? onConfirmed,
  }) async {
    final id = Uri.encodeComponent(to.id);
    final preview = share.preview.toJson();
    try {
      final res = to.isGroup
          ? await _api.post('/group-chats/$id/messages', {
              'type': 'LINK',
              'content': share.link,
              'media': {
                'url': share.link,
                'type': 'LINK',
                'linkPreview': preview,
              },
            })
          : await _api.post('/friends/chat/$id/messages', {
              'messageType': 'LINK',
              'content': share.link,
              'mediaUrl': share.link,
              'mediaType': 'LINK',
              'linkPreview': preview,
            });
      final body = jsonDecode(res.body);
      if (res.statusCode != 201 || body is! Map || body['success'] == false) {
        return ShareSendResult.unconfirmed;
      }
      final message = body['message'];
      if (message is! Map) return ShareSendResult.unconfirmed;
      final messageId = message['id'];
      if (messageId is! String || messageId.trim().isEmpty) {
        return ShareSendResult.unconfirmed;
      }
      // Older receipts only had an ID. Only play the cue for a receipt
      // confirming this sender, destination and public link.
      if (senderId != null) {
        if (body['success'] != true ||
            message['senderId']?.toString() != senderId ||
            message[to.isGroup ? 'groupId' : 'friendshipId'] != to.id ||
            message[to.isGroup ? 'type' : 'messageType'] != 'LINK' ||
            message['content'] != share.link) {
          return ShareSendResult.unconfirmed;
        }
        onConfirmed?.call(messageId);
      }
      return ShareSendResult.sent;
    } on ApiException catch (e) {
      return e.statusCode >= 400 && e.statusCode < 500 && e.statusCode != 408
          ? ShareSendResult.refused
          : ShareSendResult.unconfirmed;
    } catch (_) {
      return ShareSendResult.unconfirmed;
    }
  }

  /// Adds the public product [share] to the signed-in person's OWN story,
  /// through the existing story endpoint (POST /api/stories). No media is
  /// uploaded: the server takes the product's public photo and re-validates
  /// the product (public, active, in stock) before posting. The story stays
  /// personal — it is never attributed to the shop. Call only from an explicit
  /// publish tap; the server cannot recognise a repeat, so this never retries.
  Future<StoryShareResult> addProductToMyStory(
    MarketplaceShare share, {
    String? note,
  }) async {
    final id = share.productId;
    if (!share.isProduct || id == null || id.isEmpty) {
      return StoryShareResult.refused;
    }
    final trimmed = note?.trim() ?? '';
    try {
      final res = await _api.post('/stories', {
        'productId': id,
        if (trimmed.isNotEmpty) 'caption': trimmed,
      });
      final body = jsonDecode(res.body);
      final story = body is Map ? body['story'] : null;
      final storyId = story is Map ? '${story['id'] ?? ''}' : '';
      return storyId.isEmpty
          ? StoryShareResult.unconfirmed
          : StoryShareResult.added;
    } on ApiException catch (e) {
      return e.statusCode >= 400 && e.statusCode < 500 && e.statusCode != 408
          ? StoryShareResult.refused
          : StoryShareResult.unconfirmed;
    } catch (_) {
      return StoryShareResult.unconfirmed;
    }
  }
}
