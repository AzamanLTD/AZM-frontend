// Photos and videos open in the shared media viewer. Documents use the
// account-scoped transfer service before opening in a system application.
// Voice notes support seeking and variable speed. Links use the shared
// preview and chat link handling.
//
// Wire format (MEDIA_PAYLOAD object on a message):
//   {
//     "messageType": "IMAGE | VIDEO | AUDIO | DOCUMENT | LINK",
//     "mediaUrl":      "/uploads/chat/123/image/chat-...png",
//     "mediaMimeType": "image/png",
//     "mediaSize":     45821,
//     "mediaDuration": 12,                       // audio/video only
//     "mediaWaveformPeaks": [12, 34, 18, ...],   // audio only, 50 buckets
//     "linkPreview":   { url, title, description, image, favicon, siteName, status }
//   }
// =============================================================================

import 'package:azaman/services/chat_sounds.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:open_filex/open_filex.dart';

import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/config.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/thread_media_viewer.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';

/// All metadata needed to render a media bubble. Wraps the wire format so
/// callers don't have to remember which message field maps to which UI bit.
class ChatMediaPayload {
  final ThreadMediaSource? viewerSource;
  final String? messageId;
  final String? uploadId;
  final String type; // IMAGE | VIDEO | AUDIO | DOCUMENT | LINK
  final String? url;
  final String? mimeType;
  final int? size;
  final int? duration;
  final List<int>? waveformPeaks;
  final LinkPreview? linkPreview;
  final String? caption; // optional text content sent alongside media

  /// Pixel size of a photo or video, when the message carries it.
  final int? width;
  final int? height;

  /// The phone's own copy, while it has one (see ChatMessage.localFile).
  final String? file;

  bool get isEmpty => url == null && file == null;

  const ChatMediaPayload({
    this.viewerSource,
    this.messageId,
    this.uploadId,
    this.file,
    required this.type,
    this.url,
    this.mimeType,
    this.size,
    this.duration,
    this.waveformPeaks,
    this.linkPreview,
    this.caption,
    this.width,
    this.height,
  });

  factory ChatMediaPayload.fromMessageJson(Map<String, dynamic> json) {
    final preview = json['linkPreview'];
    final waveform = json['mediaWaveformPeaks'];
    final meta = json['metadata'];
    final media = meta is Map ? meta['media'] : null;
    int? side(Object? v) => v is int && v > 0 ? v : null;
    return ChatMediaPayload(
      messageId: json['id']?.toString(),
      type: (json['mediaType'] ?? json['type'] ?? json['messageType'] ?? 'TEXT')
          .toString()
          .toUpperCase(),
      url: json['mediaUrl']?.toString(),
      mimeType: json['mediaMimeType']?.toString(),
      size: json['mediaSize'] is int ? json['mediaSize'] as int : null,
      duration: json['mediaDuration'] is int
          ? json['mediaDuration'] as int
          : null,
      waveformPeaks: waveform is List
          ? waveform.whereType<int>().toList()
          : null,
      linkPreview: preview is Map<String, dynamic>
          ? LinkPreview.fromJson(preview)
          : null,
      caption: json['content']?.toString(),
      width:
          side(json['mediaWidth']) ??
          (media is Map ? side(media['width']) : null),
      height:
          side(json['mediaHeight']) ??
          (media is Map ? side(media['height']) : null),
    );
  }

  bool get isMedia =>
      const {'IMAGE', 'VIDEO', 'AUDIO', 'DOCUMENT', 'LINK'}.contains(type);
}

typedef ChatRingBuilder =
    Widget Function({required Color ink, required Color fill, double size});

class ChatMediaBubble extends ConsumerWidget {
  final ChatMediaPayload payload;
  final bool isMe;

  /// The widest the media may be drawn (the bubble's own width cap).
  final double? maxWidth;

  /// A photo or video drawn edge to edge, its corners left to the bubble's own clip.
  final bool bare;

  /// Builds the ring that shows the file on its way up. Null once it is there.
  final ChatRingBuilder? sending;

  /// What reads well on the bubble around it, when there is one.
  final Color? ink;

  /// Revalidate a shared file before handoff, even between frames when
  /// its list tile may still be mounted after a permission change.
  final bool Function()? canOpenDocument;

  const ChatMediaBubble({
    this.canOpenDocument,
    this.ink,
    this.sending,
    super.key,
    required this.payload,
    required this.isMe,
    this.maxWidth,
    this.bare = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    switch (payload.type) {
      case 'IMAGE':
        final photo = _ImageBubble(
          payload: payload,
          colors: colors,
          maxWidth: maxWidth,
          bare: bare,
        );
        return Stack(
          alignment: Alignment.center,
          children: [
            photo,
            ?sending?.call(
              ink: Colors.white,
              fill: Colors.black.withValues(alpha: 0.55),
            ),
          ],
        );
      case 'VIDEO':
        return _VideoBubble(
          bare: bare,
          payload: payload,
          colors: colors,
          sending: sending,
          maxWidth: maxWidth,
        );
      case 'AUDIO':
        final positions = ref.watch(_voicePositionsProvider);
        return _AudioBubble(
          // Changing accounts also retires audio that is still preparing.
          key: ValueKey((
            positions,
            payload.messageId,
            payload.file,
            payload.url,
          )),
          positions: positions,
          payload: payload,
          colors: colors,
          sending: sending,
          // Drawn straight on a page, it has to be read against that.
          ink:
              ink ??
              (isMe
                  ? (colors.isDark ? Colors.white : Colors.black87)
                  : colors.accent),
        );
      case 'DOCUMENT':
        final downloads = sending == null
            ? ref.watch(chatDocumentDownloadsProvider)
            : null;
        return _DocumentBubble(
          key: ObjectKey(downloads),
          downloads: downloads,
          canOpen: canOpenDocument,
          payload: payload,
          ink: ink ?? colors.textPrimary,
          sending: sending,
        );
      case 'LINK':
        return _LinkBubble(payload: payload, colors: colors);
      default:
        return const SizedBox.shrink();
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────

String _resolveMediaUrl(String url) {
  if (url.startsWith('http://') ||
      url.startsWith('https://') ||
      isArtUrl(url)) {
    return url;
  }
  // Server returns paths like "/uploads/chat/12/image/chat-x.png".
  // The backend's apiUrl ends in /api; strip it for static asset access.
  final apiBase = AppConfig.apiUrl;
  final origin = apiBase.endsWith('/api')
      ? apiBase.substring(0, apiBase.length - 4)
      : apiBase;
  return '$origin$url';
}

String _formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  double size = bytes.toDouble();
  int unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

String _formatDuration(int? seconds) {
  if (seconds == null || seconds < 0) return '';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

Future<void> _openMediaViewer(BuildContext ctx, ChatMediaPayload p) async {
  if (p.isEmpty) return;
  final url = p.url ?? '';
  final hero = 'media_${(p.file ?? url).hashCode}';
  final item = MediaViewerItem(
    url: url,
    file: p.file,
    type: p.type,
    caption: p.caption,
    pixels: (p.width ?? 0) > 0 && (p.height ?? 0) > 0
        ? Size(p.width!.toDouble(), p.height!.toDouble())
        : null,
  );
  final source = p.viewerSource;
  Navigator.of(ctx).push(
    MaterialPageRoute(
      builder: (_) => source == null
          ? MediaViewerScreen(heroTag: hero, items: [item])
          : ThreadMediaViewer(source: source, item: item, heroTag: hero),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// IMAGE
// ─────────────────────────────────────────────────────────────────────────────

class _ImageBubble extends ConsumerStatefulWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  final double? maxWidth;
  final bool bare;
  const _ImageBubble({
    required this.payload,
    required this.colors,
    this.maxWidth,
    this.bare = false,
  });

  @override
  ConsumerState<_ImageBubble> createState() => _ImageBubbleState();
}

class _ImageBubbleState extends ConsumerState<_ImageBubble> {
  /// Tapped while pictures wait for a tap.
  bool _asked = false;
  int? _w;
  int? _h;
  ChatPhotoSizeProbe? _probe;

  @override
  void initState() {
    super.initState();
    _w = widget.payload.width;
    _h = widget.payload.height;
  }

  @override
  void didUpdateWidget(covariant _ImageBubble old) {
    super.didUpdateWidget(old);
    final p = widget.payload;
    if (p.width != null && p.height != null) {
      _probe?.cancel();
      _w = p.width;
      _h = p.height;
    } else if (p.url != old.payload.url && p.file == null) {
      _w = null;
      _h = null;
      _probe?.cancel();
      _probe = null;
    }
    if (p.url != old.payload.url || p.messageId != old.payload.messageId) {
      _asked = false;
    }
  }

  // An older message names no size: read it from the picture once it
  // loads (the same cached download the bubble draws).
  void _probeIfUnknown(
    ChatMediaPayload expected,
    ImageProvider? local,
    int width,
  ) {
    if (!mounted || _probe != null || expected != widget.payload) return;
    final url = expected.url;
    if (_w != null && _h != null || url == null || isArtUrl(url)) return;
    if (local == null && !_asked && !ref.read(chatPicturesLoadProvider)) return;
    _probe = ChatPhotoSizeProbe(
      local ??
          sizedPictureProvider(
            _resolveMediaUrl(url),
            width,
            less: ref.read(fetchLessProvider),
          ),
      (w, h) {
        if (!mounted) return;
        setState(() {
          _w = w;
          _h = h;
        });
      },
    );
  }

  @override
  void dispose() {
    _probe?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payload = widget.payload;
    if (payload.isEmpty) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final box = chatPreviewBox(
      screen: screen,
      maxWidth: widget.maxWidth,
      width: _w,
      height: _h,
    );
    final own = payload.file;
    final url = payload.url == null ? '' : _resolveMediaUrl(payload.url!);
    final allowNetwork =
        _asked || isArtUrl(url) || ref.watch(chatPicturesLoadProvider);
    final width = (kChatPhotoMaxWidth * MediaQuery.devicePixelRatioOf(context))
        .round();
    final cached = allowNetwork || own != null
        ? null
        : ref.watch(cachedChatPictureProvider(url)).asData?.value;
    final local = cached == null
        ? null
        : ResizeImage.resizeIfNeeded(width, null, cached);

    Widget waiting() => _WaitingPhoto(
      colors: widget.colors,
      box: box,
      size: _formatBytes(payload.size),
      rounded: !widget.bare,
      onTap: () => setState(() => _asked = true),
    );

    if (!allowNetwork && own == null && local == null) return waiting();
    if ((_w == null || _h == null) && _probe == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _probeIfUnknown(payload, local, width),
      );
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    final missing = _ErrorTile(
      colors: widget.colors,
      icon: HugeIconsStroke.image01,
      label: 'Image unavailable',
    );
    final label = payload.caption == null
        ? 'Photo'
        : 'Photo: ${payload.caption}';
    Widget fromServer() => AzamanNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      // One width whatever shape the box settles at, so measuring the photo
      // and drawing it share one download.
      requestWidth: kChatPhotoMaxWidth,
      width: box.width,
      height: box.height,
      semanticLabel: label,
      errorWidget: (_, __, ___) => missing,
      placeholder: (_, url) =>
          _LoadingTile(colors: widget.colors, height: box.height),
    );
    // The phone's own copy is drawn while it has one, so the picture does not
    // blink when the upload ends.
    final image = local != null
        ? Image(
            key: const ValueKey('chat_photo_saved'),
            image: local,
            fit: BoxFit.cover,
            width: box.width,
            height: box.height,
            semanticLabel: label,
            errorBuilder: (_, __, ___) => waiting(),
          )
        : own == null
        ? fromServer()
        : ColoredBox(
            color: widget.colors.card,
            child: Image.file(
              File(own),
              key: const ValueKey('chat_photo_own'),
              fit: BoxFit.cover,
              width: box.width,
              height: box.height,
              cacheWidth: width,
              gaplessPlayback: true,
              semanticLabel: label,
              errorBuilder: (_, __, ___) => url.isEmpty
                  // A kind of picture this phone cannot draw. It is still sent.
                  ? Center(
                      child: Icon(
                        HugeIconsStroke.image01,
                        size: 32,
                        color: widget.colors.textTertiary,
                      ),
                    )
                  : allowNetwork
                  ? fromServer()
                  : waiting(),
            ),
          );
    return Semantics(
      button: true,
      child: GestureDetector(
        key: const ValueKey('chat_photo'),
        onTap: () {
          HapticFeedback.lightImpact();
          _openMediaViewer(context, payload);
        },
        child: AnimatedSize(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: box.width,
            height: box.height,
            child: widget.bare
                ? image
                : ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: image,
                  ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// VIDEO
// ─────────────────────────────────────────────────────────────────────────────

class _VideoBubble extends ConsumerWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  final ChatRingBuilder? sending;
  final double? maxWidth;
  final bool bare;
  const _VideoBubble({
    required this.bare,
    this.maxWidth,
    required this.payload,
    required this.colors,
    this.sending,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ring = sending?.call(
      ink: Colors.white,
      fill: Colors.black.withValues(alpha: 0.55),
    );
    if (payload.isEmpty) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final box = chatPreviewBox(
      screen: screen,
      maxWidth: maxWidth,
      video: true,
      width: payload.width,
      height: payload.height,
    );
    // The video's first picture. Until there is one: a strip of film.
    final still = payload.url == null || !ref.watch(chatPicturesLoadProvider)
        ? null
        : videoStillUrl(payload.url!, less: ref.watch(fetchLessProvider));
    final film = Container(
      width: box.width,
      height: box.height,
      color: colors.card,
      child: const Icon(
        HugeIconsStroke.film01,
        size: 40,
        color: Colors.white24,
      ),
    );
    return Semantics(
      button: true,
      label: 'Video',
      child: GestureDetector(
        key: const ValueKey('chat_video'),
        onTap: () {
          HapticFeedback.lightImpact();
          _openMediaViewer(context, payload);
        },
        child: ClipRRect(
          borderRadius: bare ? BorderRadius.zero : BorderRadius.circular(12),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (still == null)
                film
              else
                AzamanNetworkImage(
                  imageUrl: still,
                  fit: BoxFit.cover,
                  requestWidth: kChatPhotoMaxWidth,
                  width: box.width,
                  height: box.height,
                  placeholder: (_, __) => film,
                  errorWidget: (_, __, ___) => film,
                ),
              ring ??
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      HugeIconsStroke.playCircle,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
              if (payload.duration != null)
                Positioned(
                  right: 8,
                  top: bare ? 8 : null,
                  bottom: bare ? null : 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _formatDuration(payload.duration),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// AUDIO  (Phase UI-POLISH 2026-05-26 — in-bubble inline playback)
//
// Stateful bubble that plays audio inline using `audioplayers`. Tap the
// circle to play/pause; the waveform bars colour-fill in proportion to
// the playback position; the duration label flips between elapsed and
// total time during playback. Globally, only one audio bubble plays at a
// time — opening another bubble (or a new screen with another bubble)
// pauses the previous one, including a note still preparing its source.
// ─────────────────────────────────────────────────────────────────────────────

final voiceNotePlayerFactory = Provider<AudioPlayer Function()>(
  (ref) =>
      () => AudioPlayer(),
);

// A long chat can recycle the playing row. Keep a small set of positions
// in this session only, without retaining a player or starting a download.
final _voicePositionsProvider = Provider<_VoicePositions>((ref) {
  final member = ref.watch(authProvider.select((auth) => auth.user?.id));
  final positions = _VoicePositions(member);
  ref.onDispose(positions.close);
  return positions;
});

class _VoicePositions {
  _VoicePositions(this.member);
  final String? member;
  bool get signedIn => member?.trim().isNotEmpty == true;
  final _saved = <(String?, String?, String?), Duration>{};
  final _heard = <(String?, String?, String?)>{};
  final rows = <_AudioBubbleState>{};
  bool closed = false;

  Duration read(ChatMediaPayload note) =>
      _saved[(note.messageId, note.file, note.url)] ?? Duration.zero;

  void save(ChatMediaPayload note, Duration position) {
    if (closed || !signedIn || (note.messageId?.trim().isEmpty ?? true)) {
      return;
    }
    final key = (note.messageId, note.file, note.url);
    _saved.remove(key);
    if (position <= Duration.zero) return;
    _saved[key] = position;
    if (_saved.length > 50) _saved.remove(_saved.keys.first);
  }

  // A local replay affordance, never a receipt sent to the other person.
  bool heard(ChatMediaPayload note) =>
      _heard.contains((note.messageId, note.file, note.url));

  void finish(ChatMediaPayload note) {
    if (closed || !signedIn || (note.messageId?.trim().isEmpty ?? true)) {
      return;
    }
    final key = (note.messageId, note.file, note.url);
    _saved.remove(key);
    _heard.remove(key);
    _heard.add(key);
    if (_heard.length > 100) _heard.remove(_heard.first);
  }

  void close() {
    closed = true;
    _saved.clear();
    _heard.clear();
    rows.clear();
  }
}

bool _canContinueVoice(ChatMessage note) {
  if (note.kind != MessageKind.audio ||
      note.isMe ||
      note.isDeleted ||
      note.isExpired ||
      note.isEncrypted ||
      note.id.trim().isEmpty ||
      note.senderId.trim().isEmpty ||
      note.localFile != null ||
      !const {
        MessageStatus.sent,
        MessageStatus.delivered,
        MessageStatus.read,
      }.contains(note.status)) {
    return false;
  }
  // Automatic playback must never make a request to an arbitrary host.
  final uri = Uri.tryParse(note.mediaUrl ?? '');
  if (uri == null || uri.userInfo.isNotEmpty || uri.hasFragment) return false;
  if (uri.path.startsWith('/uploads/chat/')) {
    return note.mediaUrl!.startsWith('/uploads/chat/') ||
        (uri.scheme == 'https' &&
            uri.hasAuthority &&
            uri.host.isNotEmpty &&
            uri.origin == Uri.parse(AppConfig.apiUrl).origin);
  }
  return uri.scheme == 'https' &&
      uri.host == 'res.cloudinary.com' &&
      uri.port == 443 &&
      RegExp(
        r'^/[\w-]+/video/upload/(?:v\d+/)?azaman/chat/audio/[\w.-]+$',
      ).hasMatch(uri.path);
}

class _AudioBubble extends ConsumerStatefulWidget {
  final ChatMediaPayload payload;
  final _VoicePositions positions;
  final AzamanColors colors;
  final ChatRingBuilder? sending;

  /// Readable on the bubble it is drawn in.
  final Color ink;
  const _AudioBubble({
    super.key,
    required this.positions,
    required this.ink,
    this.sending,
    required this.payload,
    required this.colors,
  });

  @override
  ConsumerState<_AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends ConsumerState<_AudioBubble>
    with WidgetsBindingObserver {
  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;

  Duration _position = Duration.zero;
  Duration? _duration;
  bool _playing = false;
  bool _loading = false;
  double _speed = 1.0;
  static _AudioBubbleState? _active;

  // A third tap may supersede the second while the first player still owns
  // the speaker. Serialize native playback changes across all mounted chats.
  static Future<void>? _pending;
  static final _unreleased = <AudioPlayer>{};

  static Future<void> _serialize(Future<void> Function() operation) async {
    final prior = _pending;
    final done = Completer<void>();
    _pending = done.future;
    try {
      if (prior != null) await prior;
      await operation();
    } finally {
      if (identical(_pending, done.future)) _pending = null;
      done.complete();
    }
  }

  static Future<void> _retire(AudioPlayer player) async {
    try {
      await player.dispose();
      _unreleased.remove(player);
    } catch (_) {
      // The native player can be released before listener cleanup fails.
      // Stopping an already disposed instance would fail on every retry.
      try {
        if (player.state != PlayerState.disposed) await player.stop();
        _unreleased.remove(player);
      } catch (_) {
        _unreleased.add(player);
      }
    }
  }

  bool _prepared = false;
  Duration? _scrub;
  bool _seeking = false;
  bool _changingRate = false;
  _AudioBubbleState? _next;
  _AudioBubbleState? _continuingFrom;
  bool get _canStart =>
      mounted &&
      !widget.positions.closed &&
      identical(_active, this) &&
      TickerMode.valuesOf(context).enabled &&
      ModalRoute.isCurrentOf(context) != false &&
      (_continuingFrom == null ||
          identical(_continuingFrom!._visibleNext(), this));

  // Snapshot only the immediate neighbour at Play. Recheck the live order
  // before handoff so incoming messages cannot join an existing pair.
  _AudioBubbleState? _visibleNext() {
    if (!mounted ||
        !widget.positions.rows.contains(this) ||
        !widget.positions.signedIn ||
        ref.read(fetchLessProvider)) {
      return null;
    }
    final chat = ChatMessageList.visibleVoiceThread(context);
    if (chat == null) return null;
    final notes = chat.messages;
    final i = notes.indexWhere((m) => m.id == widget.payload.messageId);
    if (i <= 0) return null;
    final current = notes[i];
    final newer = notes[i - 1];
    if (current.mediaUrl != widget.payload.url ||
        current.senderId == widget.positions.member ||
        newer.id == current.id ||
        newer.timestamp.isBefore(current.timestamp) ||
        !ChatRun.joins(current, newer) ||
        !_canContinueVoice(current) ||
        !_canContinueVoice(newer)) {
      return null;
    }
    for (final row in widget.positions.rows) {
      final note = row.widget.payload;
      if (note.messageId == newer.id &&
          note.url == newer.mediaUrl &&
          note.file == null &&
          row.widget.sending == null &&
          !widget.positions.heard(note) &&
          identical(ChatMessageList.visibleVoiceThread(row.context), chat)) {
        return row;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.positions.rows.add(this);
    WidgetsBinding.instance.addObserver(this);
    final declaredSec = widget.payload.duration;
    if (declaredSec != null && declaredSec > 0) {
      _duration = Duration(seconds: declaredSec);
    }
    _position = widget.positions.read(widget.payload);
  }

  @override
  void activate() {
    super.activate();
    widget.positions.rows.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The shell keeps inactive tabs mounted even on the current route.
    final visible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!visible && identical(_active, this)) {
      unawaited(_pause());
    }
  }

  @override
  void deactivate() {
    widget.positions.rows.remove(this);
    if (identical(_active, this)) unawaited(_pause());
    super.deactivate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && identical(_active, this)) {
      unawaited(_pause());
    }
  }

  Future<void> _pause() async {
    _next = null;
    if (identical(_active, this)) _active = null;
    final player = _player;
    if (player == null) return;
    await _serialize(() async {
      if (!identical(_player, player)) return;
      try {
        await player.pause();
      } catch (_) {
        if (!identical(_player, player)) return;
        _detach();
        if (mounted) setState(() {});
        await _retire(player);
      }
    });
  }

  void _detach() {
    _positionSub?.cancel();
    _stateSub?.cancel();
    _player = null;
    _prepared = false;
    _playing = false;
    ChatSounds.setBusy(this, false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_active, this)) _active = null;
    final player = _player;
    _detach();
    if (player != null) unawaited(_serialize(() => _retire(player)));
    super.dispose();
  }

  AudioPlayer _createPlayer() {
    final p = ref.read(voiceNotePlayerFactory)();
    _player = p;
    _positionSub = p.onPositionChanged.listen((pos) {
      if (!mounted || !identical(_player, p) || !_prepared || _seeking) return;
      setState(() => _position = pos);
      widget.positions.save(widget.payload, pos);
    });
    _stateSub = p.onPlayerStateChanged.listen((state) {
      if (!mounted || !identical(_player, p)) return;
      final finished =
          state == PlayerState.completed &&
          identical(_active, this) &&
          _playing &&
          _prepared &&
          !_seeking;
      final next = finished && _next != null ? _visibleNext() : null;
      setState(() {
        _playing = state == PlayerState.playing;
        ChatSounds.setBusy(this, _playing);
        if (state == PlayerState.completed) {
          _prepared = false;
          if (identical(_active, this)) _active = null;
          _position = Duration.zero;
          if (finished) widget.positions.finish(widget.payload);
          _playing = false;
        }
      });
      if (next != null && identical(next, _next)) {
        unawaited(next._toggle(from: this));
      }
      if (state == PlayerState.completed) _next = null;
    });

    return p;
  }

  Future<void> _toggle({_AudioBubbleState? from}) async {
    if (widget.payload.isEmpty || _loading || _seeking) return;
    if (from == null) HapticFeedback.lightImpact();
    if (_playing) {
      await _pause();
      return;
    }

    final previous = _active;
    _active = this;
    _continuingFrom = from;
    var started = false;
    setState(() => _loading = true);
    try {
      _next = _visibleNext();
      if (previous != null && previous != this) await previous._pause();
      await _pending;
      if (!_canStart) return;
      final p = _player ?? _createPlayer();
      if (!_prepared) {
        final own = widget.payload.file;
        final here = own != null && await File(own).exists();
        if (!_canStart) return;
        if (!here && (widget.payload.url?.trim().isEmpty ?? true)) {
          throw StateError('Voice note has no available source.');
        }
        await p.setSource(
          here
              ? DeviceFileSource(own)
              : UrlSource(_resolveMediaUrl(widget.payload.url ?? '')),
        );
        if (!_canStart) return;
        final dur = await p.getDuration().catchError((_) => null);
        if (!_canStart) return;
        if (dur != null && dur > Duration.zero) {
          _duration = dur;
          if (_position >= dur) {
            _position = Duration.zero;
            widget.positions.save(widget.payload, Duration.zero);
          }
        }
        if (_position > Duration.zero) {
          try {
            await p.seek(_position);
          } catch (_) {
            // A source can be playable but unable to seek. Let the next
            // explicit retry start at the beginning instead of looping.
            if (mounted) {
              _position = Duration.zero;
              widget.positions.save(widget.payload, Duration.zero);
            }
            rethrow;
          }
        }
        if (!_canStart) return;
        _prepared = true;
      }
      await _serialize(() async {
        for (final old in _unreleased.toList()) {
          await _retire(old);
        }
        if (_unreleased.isNotEmpty) throw StateError('Audio still in use.');
        if (!_canStart || !identical(_player, p)) return;
        await p.resume();
        started = _canStart;
      });
      if (!started || !_canStart) {
        // A continuation can lose its neighbour during native resume even
        // when the route and the active player have not changed.
        if (identical(_active, this)) await _pause();
        return;
      }
      await _setSpeed(from?._speed ?? _speed);
    } catch (_) {
      _prepared = false;
      if (mounted && _canStart) {
        unawaited(_pause());
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          azMessage(
            'Could not play this voice note. Tap play to retry.',
            kind: AzMessageKind.problem,
          ),
        );
      }
    } finally {
      if (!started) {
        _next = null;
        if (identical(_active, this)) _active = null;
      }
      _continuingFrom = null;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _seek(Duration target) async {
    final duration = _duration;
    if (duration == null || _loading || _seeking) return;
    HapticFeedback.selectionClick();
    final previous = _position;
    setState(() {
      _scrub = null;
      _position = target < Duration.zero
          ? Duration.zero
          : target > duration
          ? duration
          : target;
    });
    // Keep an explicit cue through list recycling without loading the file.
    if (!_prepared) {
      widget.positions.save(widget.payload, _position);
      return;
    }
    _seeking = true;
    try {
      await _player!.seek(_position);
      if (mounted && _prepared) {
        widget.positions.save(widget.payload, _position);
      }
    } catch (_) {
      if (mounted) setState(() => _position = previous);
    } finally {
      if (mounted) setState(() => _seeking = false);
    }
  }

  Future<void> _setSpeed(double rate) async {
    if (_changingRate) return;
    _changingRate = true;
    try {
      if (_playing || _loading) await _player?.setPlaybackRate(rate);
      if (mounted) setState(() => _speed = rate);
    } catch (_) {
      if (mounted && _loading) setState(() => _speed = 1);
    } finally {
      _changingRate = false;
    }
  }

  void _cycleSpeed() {
    HapticFeedback.selectionClick();
    const speeds = [1.0, 1.5, 2.0];
    unawaited(_setSpeed(speeds[(speeds.indexOf(_speed) + 1) % speeds.length]));
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.ink;
    final replay =
        !_playing &&
        _position == Duration.zero &&
        widget.positions.heard(widget.payload);
    final dur = _duration;
    final position = _scrub ?? _position;
    final progress = dur != null && dur.inMilliseconds > 0
        ? (position.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final label = _playing || position > Duration.zero || _scrub != null
        ? _formatDurationFromMs(position.inSeconds)
        : dur == null
        ? '\u2014'
        : _formatDurationFromMs(dur.inSeconds);
    final canSeek =
        dur != null && !_loading && !_seeking && widget.sending == null;
    const step = Duration(seconds: 5);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      child: Row(
        children: [
          widget.sending?.call(
                ink: accent,
                fill: accent.withValues(alpha: 0.15),
                size: 48,
              ) ??
              IconButton(
                tooltip: _playing
                    ? 'Pause voice note'
                    : replay
                    ? 'Replay voice note'
                    : 'Play voice note',
                onPressed: _loading ? null : _toggle,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: const EdgeInsets.all(6),
                icon: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: _loading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: accent,
                            ),
                          )
                        : Icon(
                            _playing
                                ? HugeIconsStroke.pauseCircle
                                : replay
                                ? HugeIconsStroke.repeat
                                : HugeIconsStroke.playCircle,
                            color: accent,
                            size: 22,
                          ),
                  ),
                ),
              ),
          const SizedBox(width: 4),
          Expanded(
            child: LayoutBuilder(
              builder: (_, constraints) {
                Duration cue(double x) => Duration(
                  milliseconds:
                      (dur!.inMilliseconds *
                              (x / constraints.maxWidth).clamp(0.0, 1.0))
                          .round(),
                );
                return Semantics(
                  label: 'Voice note position',
                  value: _formatDurationFromMs(position.inSeconds),
                  increasedValue: canSeek
                      ? _formatDurationFromMs(
                          (position + step).inSeconds.clamp(0, dur.inSeconds),
                        )
                      : null,
                  decreasedValue: canSeek
                      ? _formatDurationFromMs(
                          (position - step).inSeconds.clamp(0, dur.inSeconds),
                        )
                      : null,
                  onIncrease: canSeek ? () => _seek(position + step) : null,
                  onDecrease: canSeek ? () => _seek(position - step) : null,
                  child: Listener(
                    onPointerCancel: (_) {
                      if (_scrub != null) setState(() => _scrub = null);
                    },
                    child: GestureDetector(
                      key: const ValueKey('voice_note_waveform'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: canSeek
                          ? (d) => _seek(cue(d.localPosition.dx))
                          : null,
                      onHorizontalDragStart: canSeek
                          ? (d) =>
                                setState(() => _scrub = cue(d.localPosition.dx))
                          : null,
                      onHorizontalDragUpdate: canSeek
                          ? (d) =>
                                setState(() => _scrub = cue(d.localPosition.dx))
                          : null,
                      onHorizontalDragEnd: canSeek
                          ? (_) {
                              if (_scrub != null) _seek(_scrub!);
                            }
                          : null,
                      onHorizontalDragCancel: () =>
                          setState(() => _scrub = null),
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: SizedBox(
                            height: 28,
                            child: _Waveform(
                              peaks: widget.payload.waveformPeaks,
                              color: accent,
                              progress: progress,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 48,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: accent.withValues(alpha: 0.85),
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (widget.sending == null)
            IconButton(
              tooltip: 'Playback speed',
              onPressed: _loading ? null : _cycleSpeed,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: const EdgeInsets.all(2),
              icon: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: accent.withValues(alpha: 0.12),
                  ),
                  child: Text(
                    '${_speed}x',
                    style: TextStyle(
                      fontSize: 11,
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _formatDurationFromMs(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class _Waveform extends StatelessWidget {
  final List<int>? peaks;
  final Color color;

  /// 0.0..1.0 fill progress used by inline playback to colour-fill the
  /// portion of bars the head has crossed. Default 0 = no fill (plain
  /// idle waveform).
  final double progress;
  const _Waveform({
    required this.peaks,
    required this.color,
    this.progress = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final samples = peaks?.isNotEmpty == true
        ? peaks!
        : List<int>.filled(40, 6);
    return LayoutBuilder(
      builder: (_, c) {
        final count = c.maxWidth.floor().clamp(0, samples.length);
        if (count == 0) return const SizedBox.shrink();
        final barWidth = (c.maxWidth / count).clamp(1.0, 4.0);
        final filledIndex = (count * progress).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(count, (i) {
            final v = samples[i * samples.length ~/ count];
            final filled = i < filledIndex;
            return Container(
              width: barWidth,
              height: (v.clamp(2, 100) / 100.0) * c.maxHeight,
              decoration: BoxDecoration(
                color: filled ? color : color.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(barWidth / 2),
              ),
            );
          }),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DOCUMENT
// ─────────────────────────────────────────────────────────────────────────────

/// The file name a document message carries as its caption, or null when the
/// caption is ordinary text ("Menu: example.com/menu").
String? documentName(String? caption) {
  final text = caption?.trim() ?? '';
  if (!chatDocumentTypes.containsKey(text.split('.').last.toLowerCase())) {
    return null;
  }
  return RegExp(r'^[^\n/\\:]{1,200}\.[A-Za-z0-9]{1,8}$').hasMatch(text)
      ? text
      : null;
}

class _DocumentBubble extends ConsumerStatefulWidget {
  const _DocumentBubble({
    super.key,
    required this.downloads,
    required this.canOpen,
    required this.payload,
    required this.ink,
    this.sending,
  });
  final ChatDocumentDownloads? downloads;
  final bool Function()? canOpen;
  final ChatMediaPayload payload;
  final Color ink;
  final ChatRingBuilder? sending;

  @override
  ConsumerState<_DocumentBubble> createState() => _DocumentBubbleState();
}

class _DocumentBubbleState extends ConsumerState<_DocumentBubble> {
  Object? opening;
  ChatDocumentTransfer? attached;

  Future<void> _open(ChatDocumentTransfer? transfer) async {
    if (!mounted) return;
    final session = widget.downloads;
    if (opening != null ||
        session == null ||
        !session.active ||
        widget.canOpen?.call() == false) {
      return;
    }
    final token = opening = Object();
    final item = widget.payload;
    bool current() =>
        mounted &&
        session.active &&
        widget.canOpen?.call() != false &&
        identical(opening, token) &&
        identical(transfer, attached) &&
        widget.payload.messageId == item.messageId &&
        widget.payload.url == item.url &&
        widget.payload.file == item.file;
    try {
      String? path = item.file;
      if (path == null ||
          !await usableChatDocument(path, expectedBytes: item.size)) {
        if (!current()) return;
        if (transfer == null) {
          _notice('This file is no longer on this device.');
          return;
        }
        path = await transfer.download();
        if (path == null || !current() || transfer.value.path != path) return;
      }
      if (!current()) return;
      final result = await OpenFilex.open(path);
      if (!current() || result.type == ResultType.done) return;
      _notice(
        result.type == ResultType.noAppToOpen
            ? 'No app on this device can open this file.'
            : 'Could not open the file. Try again.',
      );
    } catch (_) {
      if (current()) _notice('Could not open the file. Try again.');
    } finally {
      if (identical(opening, token)) opening = null;
    }
  }

  void _attach(ChatDocumentTransfer? next) {
    if (!identical(attached, next)) {
      attached = next;
      opening = null;
    }
  }

  void _notice(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(azMessage(text, kind: AzMessageKind.problem));

  @override
  Widget build(BuildContext context) {
    final item = widget.payload;
    final raw = item.url?.trim() ?? '';
    final segments = Uri.tryParse(raw)?.pathSegments;
    final mime = item.mimeType?.split(';').first.trim().toLowerCase();
    final ext = chatDocumentTypes.entries
        .where((e) => e.value == mime)
        .firstOrNull
        ?.key;
    final name =
        documentName(item.caption) ??
        documentName(
          segments == null || segments.isEmpty ? null : segments.last,
        ) ??
        (ext == null ? 'Document' : 'Document.$ext');
    final upload = item.uploadId;
    if (widget.sending != null && upload != null) {
      _attach(null);
      return ValueListenableBuilder<double?>(
        valueListenable: ref.watch(chatFilesProvider).progressOf(upload),
        builder: (_, part, _) => _tile(name, uploadProgress: part),
      );
    }
    final downloads = widget.downloads;
    if (raw.isEmpty || downloads == null) {
      _attach(null);
      return _tile(name);
    }
    final transfer = downloads.forDocument(
      url: _resolveMediaUrl(raw),
      filename: name,
      messageId: item.messageId,
      expectedBytes: item.size,
    );
    _attach(transfer);
    return ValueListenableBuilder<ChatDownloadState>(
      valueListenable: transfer,
      builder: (_, state, _) => _tile(name, transfer: transfer, state: state),
    );
  }

  Widget _tile(
    String name, {
    ChatDocumentTransfer? transfer,
    ChatDownloadState? state,
    double? uploadProgress,
  }) {
    final ink = widget.ink;
    final sending = widget.sending;
    final downloading = state?.phase == ChatDownloadPhase.downloading;
    final failed = state?.phase == ChatDownloadPhase.failed;
    final ready =
        state?.phase == ChatDownloadPhase.ready || widget.payload.file != null;
    final action = downloading
        ? 'Cancel download'
        : failed
        ? 'Retry'
        : ready
        ? 'Open'
        : 'Download';
    final size = _formatBytes(state?.total ?? widget.payload.size);
    final part = sending != null ? uploadProgress : state?.progress;
    final busy = sending != null || downloading;
    final received = _formatBytes(state?.received);
    final subtitle = sending != null
        ? (part == null ? 'Sending' : 'Sending · ${(100 * part).floor()}%')
        : downloading
        ? (received.isEmpty
              ? 'Downloading'
              : state?.total == null
              ? received
              : '$received of $size')
        : failed
        ? 'Retry · ${state?.error ?? 'Download failed'}'
        : [if (size.isNotEmpty) size, action].join(' · ');
    final fill = ink.withValues(alpha: .11);
    void tap() {
      if (downloading) {
        transfer?.cancel();
      } else {
        unawaited(_open(transfer));
      }
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 298),
      child: GestureDetector(
        onTap: sending == null ? tap : null,
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        child: Row(
          children: [
            if (state != null &&
                state.phase == ChatDownloadPhase.ready &&
                transfer != null &&
                widget.downloads?.active == true &&
                widget.payload.messageId != null &&
                name.toLowerCase().endsWith('.pdf') &&
                widget.canOpen?.call() != false)
              _PdfPaper(
                key: ObjectKey(state),
                session: widget.downloads!,
                transfer: transfer,
                state: state,
                messageId: widget.payload.messageId!,
                canOpen: widget.canOpen,
                name: name,
              )
            else
              _PaperIcon(name, widget.payload.mimeType),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: failed ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink.withValues(alpha: .86),
                      fontSize: 12,
                    ),
                  ),
                  SizedBox(
                    height: 10,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: busy && part != null
                          ? LinearProgressIndicator(
                              value: part.clamp(0.0, 1.0),
                              minHeight: 4,
                              color: ink,
                              backgroundColor: fill,
                              borderRadius: BorderRadius.circular(4),
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            if (sending != null)
              sending(ink: ink, fill: fill, size: 48)
            else
              IconButton(
                key: const ValueKey('document_action'),
                tooltip: action,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: EdgeInsets.zero,
                onPressed: tap,
                icon: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    downloading
                        ? HugeIconsStroke.cancel01
                        : failed
                        ? HugeIconsStroke.refresh
                        : ready
                        ? HugeIconsStroke.arrowUpRight01
                        : HugeIconsStroke.download04,
                    color: ink,
                    size: 21,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The thumbnail belongs to this mounted transfer alone. Decode the fixed
/// RGBA buffer directly so no file or Flutter image cache retains the page.
class _PdfPaper extends StatefulWidget {
  const _PdfPaper({
    super.key,
    required this.session,
    required this.transfer,
    required this.state,
    required this.messageId,
    required this.canOpen,
    required this.name,
  });
  final ChatDocumentDownloads session;
  final ChatDocumentTransfer transfer;
  final ChatDownloadState state;
  final String messageId;
  final bool Function()? canOpen;
  final String name;

  @override
  State<_PdfPaper> createState() => _PdfPaperState();
}

class _PdfPaperState extends State<_PdfPaper> {
  ui.Image? _page;

  bool _allowed() =>
      mounted &&
      widget.session.active &&
      identical(widget.transfer.value, widget.state) &&
      widget.canOpen?.call() != false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final pixels = await ChatDocumentPreview.firstPage(
      session: widget.session,
      transfer: widget.transfer,
      state: widget.state,
      messageId: widget.messageId,
      allowed: _allowed,
    );
    if (pixels == null || !_allowed()) return;
    ui.decodeImageFromPixels(
      pixels,
      ChatDocumentPreview.width,
      ChatDocumentPreview.height,
      ui.PixelFormat.rgba8888,
      (image) {
        if (!_allowed()) {
          image.dispose();
          return;
        }
        setState(() => _page = image);
      },
    );
  }

  @override
  void dispose() {
    _page?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PaperIcon(
    widget.name,
    'application/pdf',
    image: _allowed() ? _page : null,
  );
}

class _PaperIcon extends StatelessWidget {
  const _PaperIcon(this.name, this.mime, {this.image});
  final ui.Image? image;
  final String name;
  final String? mime;

  @override
  Widget build(BuildContext context) {
    final ext = name.split('.').last.toLowerCase();
    final type = mime?.toLowerCase() ?? '';
    final (label, color) = switch (ext) {
      'pdf' => ('PDF', const Color(0xffc32d45)),
      'csv' => ('CSV', const Color(0xff10775a)),
      'xlsx' || 'xls' => ('XLS', const Color(0xff10775a)),
      'doc' || 'docx' => ('DOC', const Color(0xff2b5cd7)),
      'ppt' || 'pptx' => ('PPT', const Color(0xffaf470d)),
      'zip' || '7z' || 'rar' => ('ZIP', const Color(0xff7052ae)),
      'txt' => ('TXT', const Color(0xff455369)),
      _ => (type.contains('pdf') ? 'PDF' : 'FILE', const Color(0xff455369)),
    };
    return ExcludeSemantics(
      child: SizedBox(
        width: 42,
        height: 54,
        child: CustomPaint(
          key: image == null ? null : const ValueKey('chat-pdf-preview'),
          painter: _PaperPainter(color, image),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 30, 4, 5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.color, this.image);
  final Color color;
  final ui.Image? image;
  @override
  void paint(Canvas canvas, Size size) {
    final paper = Path()
      ..moveTo(6, 0)
      ..lineTo(29, 0)
      ..lineTo(42, 13)
      ..lineTo(42, 48)
      ..quadraticBezierTo(42, 54, 36, 54)
      ..lineTo(6, 54)
      ..quadraticBezierTo(0, 54, 0, 48)
      ..lineTo(0, 6)
      ..quadraticBezierTo(0, 0, 6, 0)
      ..close();
    canvas.drawPath(paper, Paint()..color = color);
    final page = image;
    if (page != null) {
      canvas.save();
      canvas.clipPath(paper);
      canvas.drawImageRect(
        page,
        Rect.fromLTWH(0, 0, page.width.toDouble(), page.height.toDouble()),
        const Rect.fromLTWH(7, 2, 28, 36),
        Paint()..filterQuality = FilterQuality.low,
      );
      canvas.restore();
    }
    final light = Paint()..color = const Color(0x99ffffff);
    canvas.drawPath(
      Path()
        ..moveTo(29, 0)
        ..lineTo(42, 13)
        ..lineTo(33, 13)
        ..quadraticBezierTo(29, 13, 29, 9)
        ..close(),
      light,
    );
    if (page == null) {
      canvas.drawRect(const Rect.fromLTWH(8, 18, 23, 2), light);
      canvas.drawRect(const Rect.fromLTWH(8, 23, 15, 2), light);
    }
  }

  @override
  bool shouldRepaint(_PaperPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.image != image;
}

// ─────────────────────────────────────────────────────────────────────────────
// LINK
// ─────────────────────────────────────────────────────────────────────────────

class _LinkBubble extends ConsumerWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  const _LinkBubble({required this.payload, required this.colors});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = payload.linkPreview;
    final url = [payload.url, payload.caption, preview?.url]
        .whereType<String>()
        .map((v) => v.trim())
        .firstWhere((value) {
          final uri = Uri.tryParse(value);
          return uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http') &&
              uri.host.isNotEmpty &&
              uri.userInfo.isEmpty;
        }, orElse: () => '');

    Future<void> open() async {
      if (url.isEmpty) return;
      final uri = Uri.tryParse(url);
      if (uri == null) return;
      HapticFeedback.lightImpact();
      final link = firstWebLink(url);
      if (link != null) await openChatLink(context, link);
    }

    final store = MarketplaceShare.storeTarget(
      mediaUrl: payload.url,
      content: payload.caption,
      previewUrl: preview?.url,
    );
    if (store == null && (preview == null || !preview.hasUsefulMetadata)) {
      return GestureDetector(
        onTap: open,
        child: Container(
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxWidth: 280),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(HugeIconsStroke.link01, color: colors.accent, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  url,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final photo = preview?.image;
    final autoLoad = photo != null && ref.watch(chatPicturesLoadProvider);
    final saved = photo == null || autoLoad
        ? null
        : ref
              .watch(cachedChatPictureProvider(_resolveMediaUrl(photo)))
              .asData
              ?.value;
    return GestureDetector(
      onTap: open,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photo != null && (autoLoad || saved != null))
              AspectRatio(
                aspectRatio: 16 / 9,
                child: saved != null
                    ? Image(
                        key: const ValueKey('chat_link_saved'),
                        image: ResizeImage.resizeIfNeeded(
                          (280 * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                          null,
                          saved,
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      )
                    : AzamanNetworkImage(
                        imageUrl: photo,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) =>
                            Container(color: colors.surface),
                      ),
              ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (url.isNotEmpty)
                    Text(
                      // The exact host, whole: the sender wrote the title.
                      store ?? firstWebLink(url)?.host ?? url,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (preview?.title != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview!.title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (preview?.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview!.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ],
                  if (store != null)
                    _StoreActions(key: ValueKey(store), store: store),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoreActions extends ConsumerStatefulWidget {
  const _StoreActions({required super.key, required this.store});
  final String store;

  @override
  ConsumerState<_StoreActions> createState() => _StoreActionsState();
}

class _StoreActionsState extends ConsumerState<_StoreActions> {
  bool busy = false;

  Future<void> chat() async {
    if (busy) return;
    final auth = ref.read(authProvider);
    final owner = auth.user?.id;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        route?.isCurrent != false &&
        ref.read(authProvider).user?.id == owner &&
        !ref.read(authProvider).sessionUnconfirmed;
    void notice(String text) =>
        ScaffoldMessenger.of(context).showSnackBar(azMessage(text));
    if (owner == null || auth.sessionUnconfirmed || AppConfig.demoMode) {
      notice('Sign in to chat with this store.');
      return;
    }
    setState(() => busy = true);
    try {
      final store = await ref
          .read(businessServiceProvider)
          .getBusinessByBizId(widget.store);
      if (!current()) return;
      if (store == null ||
          store.isSuspended ||
          store.bizId != widget.store ||
          store.id.trim().isEmpty ||
          store.businessName.trim().isEmpty) {
        notice('This store is unavailable.');
        return;
      }
      // The customer reply endpoint only permits established conversations.
      // Look up this one thread on demand, without sending a first message.
      final res = await ref
          .read(apiClientProvider)
          .get(
            '/direct-messages/my-thread?businessId=${Uri.encodeQueryComponent(store.id)}',
          );
      if (!current()) return;
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (res.statusCode != 200 ||
          body is! Map ||
          body['success'] != true ||
          body['messages'] is! List) {
        throw const FormatException();
      }
      if ((body['messages'] as List).isEmpty) {
        if (!mounted) return;
        final code = store.bizId;
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            store.category == 'RETAIL'
                ? 'To start a chat, ask about an item in this store.'
                : 'No conversation yet. Browse this business to see its options.',
            action: SnackBarAction(
              label: 'Browse',
              onPressed: () {
                if (current() && widget.store == code) {
                  context.push('/business/$code');
                }
              },
            ),
          ),
        );
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProductQuestionScreen.support(
            businessId: store.id,
            name: store.businessName,
            canReply: true,
          ),
        ),
      );
    } catch (_) {
      if (current()) notice('Could not open this store chat. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => context.push('/business/${widget.store}'),
        child: const Text('Open store'),
      ),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: busy ? null : chat,
        child: Text(busy ? 'Opening…' : 'Chat'),
      ),
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared placeholders
// ─────────────────────────────────────────────────────────────────────────────

/// A photo that has not been fetched: what it is, how big, and a tap to get it.
class _WaitingPhoto extends StatelessWidget {
  const _WaitingPhoto({
    required this.colors,
    required this.box,
    required this.size,
    required this.rounded,
    required this.onTap,
  });

  final AzamanColors colors;
  final Size box;
  final String size;
  final bool rounded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: size.isEmpty
        ? 'Photo, not loaded. Tap to load'
        : 'Photo, $size, not loaded. Tap to load',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      key: const ValueKey('chat_photo_waiting'),
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        width: box.width,
        constraints: BoxConstraints(minHeight: box.height),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: rounded ? BorderRadius.circular(14) : null,
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              HugeIconsStroke.imageDownload02,
              color: colors.textPrimary,
              size: 28,
            ),
            const SizedBox(height: 8),
            Text(
              size.isEmpty ? 'Tap to load' : 'Tap to load, $size',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LoadingTile extends StatelessWidget {
  final AzamanColors colors;
  final double height;
  const _LoadingTile({required this.colors, required this.height});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      height: height,
      color: colors.card,
      alignment: Alignment.center,
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
      ),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  final AzamanColors colors;
  final IconData icon;
  final String label;
  const _ErrorTile({
    required this.colors,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      height: 160,
      color: colors.card,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.textTertiary, size: 28),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(color: colors.textTertiary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
