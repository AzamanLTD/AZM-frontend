// =============================================================================
// What a person does to one story, over HTTP.
//
//   DELETE /api/stories/:id           delete my own
//   GET    /api/stories/:id/viewers   who has seen my own
//   GET    /api/stories/:id/reply-context  check the chat without reading it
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
  const StoryActionFailure(this.message, {this.privateChat});
  final String? privateChat;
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

  static const _checkReply = StoryActionFailure(
    'Chat verification is incomplete. Your reply was not sent. Try again.',
  );
  static StoryActionFailure _privateReply(String id) => StoryActionFailure(
    'Open your private conversation to reply.',
    privateChat: id,
  );

  // Opening the story does not prove we are still friends. Check the
  // accepted relationship and the sender's current mode without including
  // any of the reply in either request. Never open or mark a thread read.
  Future<String> _replyChat(
    String storyId,
    String senderId,
    int authorId,
    bool Function(String? friendship) allowed,
  ) async {
    if (authorId <= 0 || !allowed(null)) throw _checkReply;
    try {
      try {
        final response = await _api.get(
          '/stories/${Uri.encodeComponent(storyId)}/reply-context',
        );
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final proof = body is Map ? body['context'] : null;
        if (!allowed(null) ||
            response.statusCode != 200 ||
            body is! Map ||
            body['success'] != true ||
            proof is! Map ||
            proof['storyId'] is! int ||
            proof['storyId'].toString() != storyId ||
            proof['senderId'] is! int ||
            proof['senderId'].toString() != senderId ||
            proof['authorId'] != authorId) {
          throw _checkReply;
        }
        final id = proof['friendshipId'];
        if (id is! String || id.trim().isEmpty || !allowed(id)) {
          throw _checkReply;
        }
        if (proof['mode'] == 'PRIVATE') throw _privateReply(id);
        if (proof['mode'] != 'ORDINARY') throw _checkReply;
        return id;
      } on ApiException catch (e) {
        // Only an older server without this endpoint can fall back. A
        // refusal, an incomplete answer or a timeout never releases a draft.
        if (!_routeMissing(e) || !allowed(null)) rethrow;
      }
      final profile = await _api.get('/friends/profile/$authorId');
      final result = jsonDecode(utf8.decode(profile.bodyBytes));
      if (!allowed(null) ||
          profile.statusCode != 200 ||
          result is! Map ||
          result['success'] != true ||
          result['profile'] is! Map ||
          result['profile']['id'] != authorId) {
        throw _checkReply;
      }
      final tie = result['friendship'];
      if (tie is! Map || tie['status'] != 'ACCEPTED') {
        throw const StoryActionFailure('Only friends can reply to this story.');
      }
      final id = tie['id'];
      if (id is! String || id.trim().isEmpty) throw _checkReply;
      if (!allowed(id)) throw _checkReply;
      final history = await _api.get(
        '/friends/chat/${Uri.encodeComponent(id)}/messages?limit=1',
      );
      final page = jsonDecode(utf8.decode(history.bodyBytes));
      if (!allowed(id) ||
          history.statusCode != 200 ||
          page is! Map ||
          page['success'] != true ||
          page['friend'] is! Map ||
          page['friend']['id'] != authorId ||
          page['messages'] is! List) {
        throw _checkReply;
      }
      // Pending belongs to the sender only. The other person's approval
      // alone does not pause ordinary replies. Old responses cannot prove
      // the mode, even if this conversation has no messages yet.
      if (page['encryptionRequired'] == true ||
          page['encryptionPending'] == true) {
        throw _privateReply(id);
      }
      if (page['encryptionRequired'] != false ||
          page['encryptionPending'] != false) {
        throw _checkReply;
      }
      for (final row in page['messages'] as List) {
        if (row is! Map || row['friendshipId'] != id) throw _checkReply;
        final metadata = row['metadata'];
        if (metadata is Map && metadata.containsKey('e2ee')) {
          throw _privateReply(id);
        }
      }
      return id;
    } on StoryActionFailure {
      rethrow;
    } on ApiException catch (e) {
      if (e.code == 'STORY_GONE') {
        throw const StoryActionFailure('This story is no longer available.');
      }
      if (e.code == 'NOT_FRIENDS') {
        throw const StoryActionFailure('Only friends can reply to this story.');
      }
      throw switch (e.statusCode) {
        401 => const StoryActionFailure('Sign in again to reply.'),
        403 || 404 => const StoryActionFailure(
          'This conversation is no longer available for replies.',
        ),
        429 => const StoryActionFailure(
          'Too many requests. Wait a moment and try again.',
        ),
        _ => _checkReply,
      };
    } on TimeoutException {
      throw const StoryActionFailure('Chat verification timed out. Try again.');
    } catch (_) {
      throw _checkReply;
    }
  }

  /// Answers a person's story with [content]: words, or one of
  /// [kStoryReactions]. It becomes a message in the chat of the two people.
  /// The draft supplies its retry ID only after the chat has been checked.
  Future<({String id, String friendshipId})?> reply(
    String storyId,
    String content, {
    required bool reaction,
    required String Function() localIdForReply,
    required int authorId,
    required String senderId,
    required bool Function(String? friendship) allowed,
  }) async {
    if (senderId.isEmpty || senderId == '$authorId') throw _checkReply;
    final chat = await _replyChat(storyId, senderId, authorId, allowed);
    if (!allowed(chat)) throw _checkReply;
    final localId = localIdForReply();
    try {
      final res = await _api.postWhileCurrent(
        '/stories/${Uri.encodeComponent(storyId)}/reply',
        {
          'localId': localId,
          if (reaction) 'reaction': content else 'text': content,
        },
        stillWanted: () => allowed(chat),
      );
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
        if (message['senderId']?.toString() == senderId &&
            message['receiverId']?.toString() == authorId.toString() &&
            message['localId'] == localId &&
            message['content'] == content &&
            link == chat &&
            reply is Map &&
            reply['storyId']?.toString() == storyId &&
            reply['reaction'] == reaction) {
          return (id: message['id'] as String, friendshipId: chat);
        }
      }
    } on ApiException catch (e) {
      if (e.statusCode == 409 && e.code == 'E2EE_REQUIRED') {
        throw _privateReply(chat);
      }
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
      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          body is Map &&
          body['success'] == true &&
          body['saved'] == save) {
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
