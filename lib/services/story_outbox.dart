/// Stories that were published on this phone and are not in the feed yet.
///
/// The upload belongs to this object, not to a screen, so the editor can close
/// at once and the story carries on. A copy of each unposted story is kept on
/// the phone for the open account only: signing out deletes it, and another
/// account that opens it finds nothing and deletes it too.
///
/// The server has no idempotency key for stories. Nothing here is therefore
/// ever sent again by itself: a second attempt is always the member's choice.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';

import 'package:azaman/models/pending_story.dart';
import 'package:azaman/screens/story_publish.dart';

/// Posts one story and returns the server's id for it, or throws a
/// [StoryPublishFailure].
typedef StorySender =
    Future<String> Function(StoryUpload upload, String? caption);

class StoryOutbox extends ChangeNotifier {
  StoryOutbox({
    required String Function() account,
    required StorySender send,
    this.onPosted,
    FlutterSecureStorage? storage,
    Future<Directory?> Function()? folder,
    DateTime Function()? now,
  }) : _signedIn = account,
       _send = send,
       _storage = storage ?? const FlutterSecureStorage(),
       _folder = folder ?? _defaultFolder,
       _now = now ?? DateTime.now;

  static const storageKey = 'azm.story.outbox';

  /// The signed-in member's id now, or empty.
  final String Function() _signedIn;
  final StorySender _send;

  /// Called after the server confirmed a story, to fetch the real one.
  final VoidCallback? onPosted;
  final FlutterSecureStorage _storage;
  final Future<Directory?> Function() _folder;
  final DateTime Function() _now;

  final Map<String, PendingStory> _items = {};

  /// What an attempt sends. Held while it may still be needed from memory.
  final Map<String, StoryUpload> _uploads = {};
  String _account = '';
  int _count = 0;

  /// Moves on when the account changes, so older work is dropped.
  int _generation = 0;
  Future<void> _loading = Future.value();
  Future<void> _writes = Future.value();
  bool _disposed = false;

  static Future<Directory?> _defaultFolder() async {
    if (kIsWeb) return null;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/pending_stories');
  }

  /// Newest first, as the feed orders stories.
  List<PendingStory> get items =>
      _items.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  PendingStory? find(String id) => _items[id];

  /// Completes when everything asked for so far is on the phone.
  @visibleForTesting
  Future<void> get written => _writes;

  /// Opens the signed-in account, if it is not open yet, and reads what was
  /// kept for it. Listeners hear about it once that is read.
  Future<void> openForSession() {
    final account = _signedIn();
    if (account == _account) return _loading;
    _account = account;
    _items.clear();
    _uploads.clear();
    final generation = ++_generation;
    if (account.isEmpty) return _loading = Future.value();
    return _loading = _load(account, generation, _writes);
  }

  Future<void> _load(String account, int generation, Future<void> after) async {
    await after;
    try {
      final raw = await _storage.read(key: storageKey);
      if (raw == null || raw.isEmpty || generation != _generation) return;
      final record = jsonDecode(raw);
      if (record is! Map || record['user'] != account) {
        await _erase();
        return;
      }
      final folder = await _folder();
      if (folder == null) return;
      final found = <PendingStory>[];
      for (final json in record['stories'] as List) {
        final path = '${folder.path}/${_fileName('${(json as Map)['id']}')}';
        final story = PendingStory.fromJson(json, path: path);
        if (story != null && await File(path).exists()) found.add(story);
      }
      if (generation != _generation) return;
      for (final story in found) {
        _items.putIfAbsent(story.id, () => story);
      }
      if (found.isNotEmpty) _changed();
    } catch (e) {
      debugPrint('[StoryOutbox] could not be read: ${e.runtimeType}');
    }
  }

  /// Shows [upload] at once and starts sending it. [outcome] is null when the
  /// server confirmed it. [replacing] is an unposted story this one stands in
  /// for, whose doubt it inherits. [path] is where a video can be played from.
  ({String id, Future<StoryPublishFailure?> outcome}) post(
    StoryUpload upload, {
    required bool video,
    String? caption,
    String? path,
    String? replacing,
  }) {
    openForSession();
    final earlier = replacing == null ? null : _items.remove(replacing);
    if (earlier != null) _uploads.remove(earlier.id);
    final now = _now();
    final words = caption?.trim() ?? '';
    final story = PendingStory(
      id: 'pending-${now.microsecondsSinceEpoch}-${_count++}',
      name: upload.name,
      mimeType: upload.type.toString(),
      video: video,
      createdAt: now,
      caption: words.isEmpty ? null : words,
      mayBePosted: earlier?.mayBePosted ?? false,
      bytes: video ? null : upload.bytes,
      path: path,
      sale: upload.sale,
      closeFriends: upload.closeFriends,
    );
    _items[story.id] = story;
    _uploads[story.id] = upload;
    _changed();
    _keep();
    return (id: story.id, outcome: _attempt(story.id));
  }

  /// Sends an unposted story again. The caller has asked first when it may
  /// already be posted.
  Future<StoryPublishFailure?> retry(String id) async {
    final story = _items[id];
    if (story == null || story.stage != PendingStoryStage.notPosted) {
      return null;
    }
    _items[id] = story.copyWith(stage: PendingStoryStage.sending);
    _changed();
    _keep();
    return _attempt(id);
  }

  /// The member gave this one up.
  void discard(String id) {
    if (_items[id]?.stage != PendingStoryStage.notPosted) return;
    _items.remove(id);
    _uploads.remove(id);
    _changed();
    _keep();
  }

  /// The feed now carries these stories, so their local copies are done.
  void settle(Iterable<String> storyIds) {
    final ids = storyIds.toSet();
    final before = _items.length;
    _items.removeWhere(
      (_, story) =>
          story.stage == PendingStoryStage.posted &&
          ids.contains(story.storyId),
    );
    if (_items.length != before) _changed();
  }

  /// Sign-out: nothing of this account's stories stays on the phone.
  Future<void> clear() {
    _generation++;
    _account = '';
    _items.clear();
    _uploads.clear();
    _loading = Future.value();
    _changed();
    return _writes = _writes.then((_) async {
      try {
        await _erase();
      } catch (e) {
        debugPrint('[StoryOutbox] could not be cleared: ${e.runtimeType}');
      }
    });
  }

  Future<StoryPublishFailure?> _attempt(String id) async {
    final generation = _generation;
    StoryPublishFailure failure;
    try {
      final story = _items[id]!;
      final upload = _uploads[id] ??= await _read(story);
      if (generation != _generation) return null;
      final storyId = await _send(upload, story.caption);
      if (generation != _generation) return null;
      _uploads.remove(id);
      _items[id] = _items[id]!.copyWith(
        stage: PendingStoryStage.posted,
        storyId: storyId,
      );
      _changed();
      _keep();
      onPosted?.call();
      return null;
    } on StoryPublishFailure catch (error) {
      failure = error;
    } catch (_) {
      failure = const StoryPublishFailure(
        'We could not confirm whether your story was posted.',
        mayBePosted: true,
      );
    }
    if (generation != _generation) return failure;
    final story = _items[id]!;
    _items[id] = story.copyWith(
      stage: PendingStoryStage.notPosted,
      mayBePosted: story.mayBePosted || failure.mayBePosted,
      reason: failure.message,
    );
    _changed();
    _keep();
    return failure;
  }

  Future<StoryUpload> _read(PendingStory story) async {
    try {
      return StoryUpload(
        bytes: await File(story.path!).readAsBytes(),
        name: story.name,
        type: MediaType.parse(story.mimeType),
        sale: story.sale,
        closeFriends: story.closeFriends,
      );
    } catch (_) {
      throw const StoryPublishFailure(
        'This story could not be read from your phone, so nothing was sent.',
      );
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  static String _fileName(String id) => '$id.media';

  /// Writes the unposted stories as they are now.
  Future<void> _keep() {
    final generation = _generation;
    final loaded = _loading;
    if (_account.isEmpty) return _writes;
    return _writes = _writes.then((_) async {
      await loaded;
      if (generation != _generation) return;
      try {
        final folder = await _folder();
        if (folder == null) return;
        await folder.create(recursive: true);
        final kept = <String>{};
        for (final story in items) {
          if (story.stage == PendingStoryStage.posted) continue;
          final file = File('${folder.path}/${_fileName(story.id)}');
          if (!await file.exists()) {
            final bytes = _uploads[story.id]?.bytes;
            if (bytes == null) continue;
            // Named only once whole, so a half-written copy is never read.
            final part = File('${file.path}.part');
            await part.writeAsBytes(bytes, flush: true);
            await part.rename(file.path);
          }
          kept.add(story.id);
          final now = _items[story.id];
          if (now != null && now.path != file.path) {
            _items[story.id] = now.copyWith(path: file.path);
          }
        }
        if (generation != _generation) return;
        final stories = [
          for (final story in items)
            if (kept.contains(story.id) &&
                story.stage != PendingStoryStage.posted)
              story.toJson(),
        ];
        if (stories.isEmpty) {
          await _erase();
          return;
        }
        await _storage.write(
          key: storageKey,
          value: jsonEncode({'user': _account, 'stories': stories}),
        );
        final names = {
          for (final story in stories) _fileName('${story['id']}'),
        };
        await for (final entry in folder.list()) {
          final name = entry.uri.pathSegments.last;
          if (!names.contains(name)) await entry.delete();
        }
      } catch (e) {
        // Still held in memory and shown; it only would not survive a restart.
        debugPrint('[StoryOutbox] could not be written: ${e.runtimeType}');
      }
    });
  }

  Future<void> _erase() async {
    await _storage.delete(key: storageKey);
    final folder = await _folder();
    if (folder != null && await folder.exists()) {
      await folder.delete(recursive: true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
