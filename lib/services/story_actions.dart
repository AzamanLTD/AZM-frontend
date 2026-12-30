// =============================================================================
// What a person does to one story, over HTTP.
//
//   DELETE /api/stories/:id           delete my own
//   GET    /api/stories/:id/viewers   who has seen my own
//   POST   /api/stories/:id/reply     answer a person's, in words or a reaction
//   GET    /api/stories/:id/action    what a shop's story leads to
//   PUT    /api/stories/from/:id/mute keep one friend's stories quiet
//
// Nothing here answers "done" before the server has. A server that does not
// have a route yet is told apart from a refusal, so the screen can leave the
// thing out instead of showing it broken.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/services/api_client.dart';

/// A step that did not happen, in words for the person.
class StoryActionFailure implements Exception {
  const StoryActionFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The quick reactions the server takes, and what a screen reader calls them.
const kStoryReactions = [
  ('❤️', 'love'),
  ('🔥', 'fire'),
  ('😂', 'laughter'),
  ('👏', 'applause'),
  ('😮', 'surprise'),
  ('😢', 'sadness'),
];

/// The longest reply the server takes.
const kStoryReplyMaxLength = 1000;

/// Somebody who opened a story.
class StoryViewer {
  const StoryViewer({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.viewedAt,
    this.reaction,
  });

  final int id;
  final String name;
  final String? avatarUrl;
  final DateTime? viewedAt;
  final String? reaction;

  static StoryViewer? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num) return null;
    final shown = json['displayName']?.toString().trim() ?? '';
    return StoryViewer(
      id: (json['id'] as num).toInt(),
      name: shown.isEmpty ? json['username']?.toString() ?? '' : shown,
      avatarUrl: json['profilePictureUrl']?.toString(),
      viewedAt: DateTime.tryParse('${json['viewedAt']}')?.toLocal(),
      reaction: json['reaction']?.toString(),
    );
  }
}

/// Everybody who opened a story. [people] holds the latest of [total].
typedef StoryViewers = ({int total, List<StoryViewer> people});

/// A saved product, and whose it is; no shop once it is no longer on offer.
typedef SavedProduct = ({StoryShopItem item, StoryShopBrand? shop});

/// True when the server has no such route, which older servers answer without
/// a reason of their own.
bool _routeMissing(ApiException e) =>
    e.statusCode == 404 && (e.code == null || e.code == 'NOT_FOUND');

class StoryActions {
  const StoryActions(this._api);

  final ApiClient _api;

  static const _unconfirmed =
      'We could not confirm that your story was deleted. Check your '
      'connection and try again.';

  /// Deletes the member's own story for everyone. Completes only when the
  /// server confirmed it; asking twice is safe.
  Future<void> delete(String storyId) async {
    try {
      final res = await _api.delete('/stories/$storyId');
      final body = jsonDecode(res.body);
      if (body is Map && body['success'] == true) return;
    } on ApiException catch (e) {
      if (e.code != null && e.statusCode < 500) {
        throw StoryActionFailure(e.message);
      }
    } catch (_) {
      // No answer, or one that cannot be read: nothing is claimed.
    }
    throw const StoryActionFailure(_unconfirmed);
  }

  /// Answers a person's story with [content]: words, or one of
  /// [kStoryReactions]. It becomes a message in the chat of the two people.
  /// Completes only when the server has it. Sending the same [localId] again
  /// after a lost answer is one message.
  Future<({String id, String friendshipId})?> reply(
    String storyId,
    String content, {
    required bool reaction,
    required String localId,
    required int authorId,
    required String? senderId,
  }) async {
    try {
      final res = await _api.post('/stories/$storyId/reply', {
        'localId': localId,
        if (reaction) 'reaction': content else 'text': content,
      });
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final message = body is Map ? body['message'] : null;
      if (res.statusCode == 201 &&
          body is Map &&
          body['success'] == true &&
          message is Map &&
          message['id'] is String &&
          (message['id'] as String).trim().isNotEmpty) {
        // Older builds returned just an ID. Preserve that confirmation,
        // but only cue a reply that matches the current conversation.
        if (message.length == 1) return null;
        final link = message['friendshipId'];
        final metadata = message['metadata'];
        final reply = metadata is Map ? metadata['storyReply'] : null;
        if (senderId != null &&
            message['senderId']?.toString() == senderId &&
            message['receiverId']?.toString() == authorId.toString() &&
            message['localId'] == localId &&
            message['content'] == content &&
            link is String &&
            link.trim().isNotEmpty &&
            reply is Map &&
            reply['storyId'] == storyId &&
            reply['reaction'] == reaction) {
          return (id: message['id'] as String, friendshipId: link);
        }
      }
    } on ApiException catch (e) {
      if (e.code != null && e.statusCode < 500) {
        throw StoryActionFailure(e.message);
      }
    } catch (_) {
      // No answer, or one that cannot be read: nothing is claimed.
    }
    throw StoryActionFailure(
      reaction
          ? 'Your reaction was not confirmed. Try again.'
          : 'Your reply was not confirmed. It is still here, so you can try '
                'again.',
    );
  }

  /// Mutes a friend's stories for this member alone, or stops. The friend is
  /// never told. Completes only when the server confirmed.
  Future<void> mute(int authorId, {required bool muted}) async {
    try {
      final res = await _api.put('/stories/from/$authorId/mute', {
        'muted': muted,
      });
      final body = jsonDecode(res.body);
      if (body is Map && body['success'] == true && body['muted'] == muted) {
        return;
      }
    } on ApiException catch (e) {
      if (e.code != null && e.statusCode < 500) {
        throw StoryActionFailure(e.message);
      }
    } catch (_) {
      // Said below: nothing changed that we know of.
    }
    throw const StoryActionFailure('This was not saved. Try again.');
  }

  /// What a shop's story leads to, or null when this server cannot say or the
  /// story has gone meanwhile.
  Future<StoryShop?> shop(String storyId) async {
    try {
      final res = await _api.get('/stories/$storyId/action');
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      return StoryShop.fromJson(body is Map ? body['action'] : null);
    } on ApiException catch (e) {
      if (e.statusCode >= 400 && e.statusCode < 500 && e.statusCode != 429) {
        return null;
      }
      rethrow;
    }
  }

  /// Keeps a product to look at again, or lets it go. Private to the member.
  /// Completes only when the server confirmed.
  Future<void> saveProduct(String productId, {required bool save}) async {
    try {
      final res = save
          ? await _api.post('/bookmarks/products', {'productId': productId})
          : await _api.delete('/bookmarks/products/$productId');
      final body = jsonDecode(res.body);
      if (body is Map && body['success'] == true && body['saved'] == save) {
        return;
      }
    } on ApiException catch (e) {
      if (e.code != null && e.statusCode < 500) {
        throw StoryActionFailure(e.message);
      }
    } catch (_) {
      // Said below: nothing changed that we know of.
    }
    throw StoryActionFailure(
      save ? 'It was not saved. Try again.' : 'That did not work. Try again.',
    );
  }

  /// See [savedProductsProvider].
  Future<List<SavedProduct>?> savedProducts() async {
    try {
      final res = await _api.get('/bookmarks/products');
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is! Map || body['products'] is! List) return null;
      return [
        for (final row in body['products'] as List)
          if (row is Map)
            if (StoryShopItem.fromJson(row['item'], StoryShopState.unknown)
                case final item?)
              (item: item, shop: StoryShopBrand.fromJson(row['shop'])),
      ];
    } on ApiException catch (e) {
      if (_routeMissing(e)) return null;
      rethrow;
    }
  }

  /// Follows a business, or stops. Completes only when the server confirmed.
  Future<void> follow(String businessId, {required bool follow}) async {
    try {
      final res = follow
          ? await _api.post('/follows', {'businessProfileId': businessId})
          : await _api.delete('/follows/$businessId');
      final body = jsonDecode(res.body);
      if (body is Map && body['success'] == true) return;
    } catch (_) {
      // Said below: nothing changed that we know of.
    }
    throw StoryActionFailure(
      follow
          ? 'We could not follow this business. Try again.'
          : 'We could not change that. Try again.',
    );
  }

  /// Who has seen the member's own story, or null when this server cannot say.
  Future<StoryViewers?> viewers(String storyId) async {
    try {
      final res = await _api.get('/stories/$storyId/viewers');
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is! Map || body['viewers'] is! List || body['total'] is! num) {
        return null;
      }
      return (
        total: (body['total'] as num).toInt(),
        people: [
          for (final row in body['viewers'] as List) ?StoryViewer.fromJson(row),
        ],
      );
    } on ApiException catch (e) {
      if (_routeMissing(e)) return null;
      rethrow;
    }
  }
}

/// The products the member saved, newest first, each as it is now. Null when
/// this server does not keep them.
final savedProductsProvider = FutureProvider.autoDispose<List<SavedProduct>?>(
  (ref) => ref.watch(storyActionsProvider).savedProducts(),
);

final storyActionsProvider = Provider<StoryActions>(
  (ref) => StoryActions(ref.watch(apiClientProvider)),
);

/// What a shop's story leads to; null when the server cannot say. Asked again
/// each time the story is opened, because stock and hours move.
final storyShopProvider = FutureProvider.autoDispose.family<StoryShop?, String>(
  (ref, storyId) => ref.watch(storyActionsProvider).shop(storyId),
);

/// Who has seen one of the member's own stories; null when the server cannot
/// say. Asked again each time the story is opened.
final storyViewersProvider = FutureProvider.autoDispose
    .family<StoryViewers?, String>(
      (ref, storyId) => ref.watch(storyActionsProvider).viewers(storyId),
    );
