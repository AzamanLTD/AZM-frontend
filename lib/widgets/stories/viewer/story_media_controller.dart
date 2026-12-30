// =============================================================================
// AZAMAN — STORY VIEWER: MEDIA CONTROLLER
//
// Loads ONE story's media. The feed does not send `mediaType` or
// `durationSeconds` (backend services/storyService.js), so the controller
// does not trust the model's defaults for kind decisions: it sniffs the URL
// extension. Videos play muted (existing viewer behaviour) and report their
// real duration and buffering state to the caller via onVideoReady /
// onBuffering.
// =============================================================================

import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider;
import 'package:video_player/video_player.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;

/// Kind sniffing for a feed that does not send `mediaType`.
enum StoryMediaKind { image, video }

abstract final class StoryMediaKindSniffer {
  static const _videoExtensions = {'.mp4', '.mov', '.webm', '.m4v', '.mkv'};

  static StoryMediaKind sniff(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    return _videoExtensions.any(path.endsWith)
        ? StoryMediaKind.video
        : StoryMediaKind.image;
  }
}

class StoryMediaController extends ChangeNotifier {
  StoryMediaController(
    this.item, {
    this.onVideoReady,
    this.onBuffering,
    this.less = false,
  });

  /// Fetch a smaller copy of the picture where there is one.
  final bool less;

  final StoryItem item;

  /// Called once a video's real [Duration] is known (never for images).
  final ValueChanged<Duration>? onVideoReady;

  /// Called on every buffering transition (true = stalling).
  final ValueChanged<bool>? onBuffering;

  VideoPlayerController? video;
  bool ready = false;
  bool _error = false;
  bool _disposed = false;
  bool get hasError => _error;

  /// Media-kind truth: the model's `mediaType` only when the feed actually
  /// sent one, else the sniffed extension. The backend feed sends NEITHER
  /// today, so the sniff decides in practice; the model default ('IMAGE')
  /// is never trusted on its own.
  bool get isVideo {
    if (isArtUrl(item.mediaUrl)) return false;
    return item.mediaType == 'VIDEO' ||
        StoryMediaKindSniffer.sniff(item.mediaUrl) == StoryMediaKind.video;
  }

  bool get isBuffering => video?.value.isBuffering ?? false;

  /// Never plays audio from the viewer (existing behaviour; a story should
  /// not blast sound the moment it appears).
  Future<void> prepare() async {
    if (ready || _error || _disposed) return;
    try {
      if (isVideo) {
        // A story still on its way is played from this phone. In a browser
        // that copy is an address too.
        final local = item.pending?.path;
        final controller = item.pending != null && !kIsWeb
            ? VideoPlayerController.file(File(local!))
            : VideoPlayerController.networkUrl(
                Uri.parse(local ?? item.mediaUrl),
              );
        video = controller;
        await controller.initialize();
        // The viewer can be dismissed while initialize() is in flight; the
        // controller is already disposed and this notifier must never be
        // touched again.
        if (_disposed) return;
        await controller.setLooping(false);
        await controller.setVolume(0.0);
        controller.addListener(_onVideoTick);
        onVideoReady?.call(controller.value.duration);
      }
      ready = true;
    } catch (_) {
      if (_disposed) return;
      _error = true;
      video?.dispose();
      video = null;
    }
    notifyListeners();
  }

  bool _wasBuffering = false;
  void _onVideoTick() {
    final buffering = isBuffering;
    if (buffering != _wasBuffering) {
      _wasBuffering = buffering;
      onBuffering?.call(buffering);
    }
  }

  Future<void> play() async {
    if (ready && isVideo && video != null) await video!.play();
  }

  Future<void> pause() async {
    if (isVideo && video != null) await video!.pause();
  }

  /// Image provider handed to the cache widget; a single construction point
  /// so tests can observe what the page will paint.
  /// [pixelWidth] is the width the page asks for, so the one kept ready is the
  /// one it shows.
  ImageProvider? imageProvider(num pixelWidth) {
    // Local artwork is painted by AzamanNetworkImage without a cache request.
    if (item.pending != null ||
        isArtUrl(item.mediaUrl) ||
        item.mediaUrl.isEmpty ||
        isVideo) {
      return null;
    }
    return sizedPictureProvider(item.mediaUrl, pixelWidth, less: less);
  }

  @override
  void dispose() {
    _disposed = true;
    video?.removeListener(_onVideoTick);
    video?.dispose();
    video = null;
    super.dispose();
  }
}
