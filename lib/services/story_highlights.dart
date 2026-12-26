// =============================================================================
// Highlights: stories somebody keeps after their day is over.
//
//   GET    /api/stories/highlights[?userId=]        a person's, with one picture
//   GET    /api/stories/highlights/:id              one, with all it keeps
//   POST   /api/stories/highlights                  { title, storyIds }
//   DELETE /api/stories/highlights/:id
//   POST   /api/stories/highlights/:id/items        { storyId }
//   DELETE /api/stories/highlights/:id/items/:item
//
// Nothing here answers "done" before the server has.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/story_model.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/story_actions.dart' show StoryActionFailure;

/// The longest name the server takes.
const kHighlightNameMaxLength = 50;

class StoryHighlight {
  const StoryHighlight({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.count,
    this.coverUrl,
    this.stories = const [],
  });

  final int id;
  final int ownerId;
  final String title;

  /// How many stories it keeps.
  final int count;
  final String? coverUrl;

  /// What it keeps, oldest first. In a list this is the first one alone.
  final List<StoryItem> stories;

  static StoryHighlight? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num) return null;
    final id = (json['id'] as num).toInt();
    final title = json['title']?.toString() ?? '';
    final stories = [
      for (final item in json['items'] as List? ?? const [])
        if (item is Map && item['id'] is num)
          StoryItem.fromHighlight(item, highlightId: id, title: title),
    ];
    final cover = json['coverUrl']?.toString() ?? '';
    return StoryHighlight(
      id: id,
      ownerId: (json['userId'] as num?)?.toInt() ?? 0,
      title: title,
      count: (json['itemCount'] as num?)?.toInt() ?? stories.length,
      coverUrl: cover.isNotEmpty ? cover : stories.firstOrNull?.mediaUrl,
      stories: stories,
    );
  }
}

class StoryHighlightsApi {
  const StoryHighlightsApi(this._api);

  final ApiClient _api;

  /// The highlights of [userId], newest first; the member's own without one.
  Future<List<StoryHighlight>> of(int? userId) async {
    final body = _read(
      await _api.get(
        '/stories/highlights${userId == null ? '' : '?userId=$userId'}',
      ),
    );
    final rows = body['data'];
    if (rows is! List) throw const FormatException('highlights');
    return [
      for (final row in rows)
        if (StoryHighlight.fromJson(row) case final highlight?)
          // A server that does not take a person answers with the caller's
          // own, which must not be shown as somebody else's.
          if (userId == null || highlight.ownerId == userId) highlight,
    ];
  }

  Future<StoryHighlight> open(int id) => _ask(
    () => _api.get('/stories/highlights/$id'),
    'This did not open. Try again.',
    (data) => StoryHighlight.fromJson(data),
  );

  Future<StoryHighlight> create(String title, List<String> storyIds) => _ask(
    () => _api.post('/stories/highlights', {
      'title': title,
      'storyIds': [for (final id in storyIds) int.parse(id)],
    }),
    'The highlight was not made. Try again.',
    (data) => StoryHighlight.fromJson(data),
  );

  Future<void> keep(int highlightId, String storyId) => _ask<bool>(
    () => _api.post('/stories/highlights/$highlightId/items', {
      'storyId': int.parse(storyId),
    }),
    'The story was not added. Try again.',
    (data) => data is Map ? true : null,
  );

  Future<void> letGo(int highlightId, int itemId) => _ask<bool>(
    () => _api.delete('/stories/highlights/$highlightId/items/$itemId'),
    'The story is still there. Try again.',
    (_) => true,
  );

  Future<void> delete(int highlightId) => _ask<bool>(
    () => _api.delete('/stories/highlights/$highlightId'),
    'The highlight is still there. Try again.',
    (_) => true,
  );

  static Map _read(http.Response res) {
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map || body['success'] != true) {
      throw const FormatException('highlights');
    }
    return body;
  }

  /// The answer of [call] read by [read], or a [StoryActionFailure]: the
  /// server's reason when it refused, else [otherwise].
  Future<T> _ask<T extends Object>(
    Future<http.Response> Function() call,
    String otherwise,
    T? Function(Object? data) read,
  ) async {
    try {
      final value = read(_read(await call())['data']);
      if (value != null) return value;
    } on ApiException catch (e) {
      if (e.statusCode >= 400 && e.statusCode < 500 && e.message.isNotEmpty) {
        throw StoryActionFailure(e.message);
      }
    } catch (_) {
      // No answer, or one that cannot be read: nothing is claimed.
    }
    throw StoryActionFailure(otherwise);
  }
}

final storyHighlightsApiProvider = Provider<StoryHighlightsApi>(
  (ref) => StoryHighlightsApi(ref.watch(apiClientProvider)),
);

/// The highlights of a person by their id; null is the member themself.
final storyHighlightsProvider = FutureProvider.autoDispose
    .family<List<StoryHighlight>, int?>(
      (ref, userId) => ref.watch(storyHighlightsApiProvider).of(userId),
    );
