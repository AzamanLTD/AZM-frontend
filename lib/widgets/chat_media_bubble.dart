// =============================================================================
// CHAT MEDIA BUBBLE — Phase UI-3 (2026-05-26)
//
// Stateless renderer that knows how to draw any of the five media kinds
// shipped with Phase UI-3:
//
//   • IMAGE     — full-width thumbnail, tap to open with `open_filex`.
//   • VIDEO     — 16:9 thumbnail with a play overlay; tap opens system player.
//   • DOCUMENT  — file row with icon, filename, size; tap opens system viewer.
//   • AUDIO     — playback row with play button + duration label + waveform
//                 (placeholder bars until a future PR wires `record` playback).
//   • LINK      — Open Graph preview card with title, description, hero image.
//
// Used by:
//   • Direct chat (personal_chat_interface.dart, friend_chat_screen.dart)
//   • Trade chat (chat_interface.dart) — same widget, same wire format.
//   • Ticket workspace (Phase UI-4) — drop-in.
//   • Media & Ledger Vault grids (Phase UI-5) — same models.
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

import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/config.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';

/// All metadata needed to render a media bubble. Wraps the wire format so
/// callers don't have to remember which message field maps to which UI bit.
class ChatMediaPayload {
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

  const ChatMediaPayload({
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

class ChatMediaBubble extends ConsumerWidget {
  final ChatMediaPayload payload;
  final bool isMe;

  /// The widest the media may be drawn (the bubble's own width cap).
  final double? maxWidth;

  /// A photo drawn edge to edge, its corners left to the bubble's own clip.
  final bool bare;

  const ChatMediaBubble({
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
        return _ImageBubble(
          payload: payload,
          colors: colors,
          maxWidth: maxWidth,
          bare: bare,
        );
      case 'VIDEO':
        return _VideoBubble(payload: payload, colors: colors);
      case 'AUDIO':
        return _AudioBubble(payload: payload, colors: colors, isMe: isMe);
      case 'DOCUMENT':
        return _DocumentBubble(payload: payload, colors: colors);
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
  final url = p.url;
  if (url == null) return;
  Navigator.of(ctx).push(
    MaterialPageRoute(
      builder: (_) => MediaViewerScreen(
        heroTag: 'media_${url.hashCode}',
        items: [MediaViewerItem(url: url, type: p.type, caption: p.caption)],
        initialIndex: 0,
      ),
    ),
  );
}

Future<void> _openInSystemViewer(BuildContext ctx, ChatMediaPayload p) async {
  final url = p.url;
  if (url == null) return;
  final resolved = _resolveMediaUrl(url);
  try {
    // Download to tmp then open with system viewer for documents/videos. For
    // images we keep it simple and just open the URL; iOS/Android's default
    // browser handles inline preview cleanly.
    if (p.type == 'IMAGE') {
      await launchUrl(
        Uri.parse(resolved),
        mode: LaunchMode.externalApplication,
      );
      return;
    }
    final res = await http.get(Uri.parse(resolved));
    if (res.statusCode != 200) {
      throw Exception('Download failed: ${res.statusCode}');
    }
    final dir = await getTemporaryDirectory();
    final filename = url.split('/').last;
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(res.bodyBytes);
    await OpenFilex.open(file.path);
  } catch (e) {
    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(content: Text('Could not open it. ${plainError(e)}')),
      );
    }
  }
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
    } else if (p.url != old.payload.url) {
      _w = null;
      _h = null;
      _probe?.cancel();
      _probe = null;
    }
    if (p.url != old.payload.url) _asked = false;
  }

  // An older message names no size: read it from the picture once it
  // loads (the same cached download the bubble draws).
  void _probeIfUnknown() {
    if (!mounted || _probe != null) return;
    final url = widget.payload.url;
    if (_w != null && _h != null || url == null || isArtUrl(url)) return;
    _probe = ChatPhotoSizeProbe(
      sizedPictureProvider(
        _resolveMediaUrl(url),
        kChatPhotoMaxWidth *
            WidgetsBinding
                .instance
                .platformDispatcher
                .views
                .first
                .devicePixelRatio,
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
    if (payload.url == null) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final box = chatPhotoBox(
      maxWidth: widget.maxWidth ?? screen.width * 0.74,
      maxHeight: screen.height * 0.62,
      width: _w,
      height: _h,
    );
    final url = _resolveMediaUrl(payload.url!);
    // Pictures may wait for a tap (Settings, Storage and data). One that is
    // on the phone already costs nothing and is shown.
    final waits =
        !_asked &&
        !isArtUrl(url) &&
        !ref.watch(chatPicturesLoadProvider) &&
        ref.watch(pictureSavedProvider(url)).valueOrNull != true;
    if (waits) {
      return _WaitingPhoto(
        colors: widget.colors,
        box: box,
        size: _formatBytes(payload.size),
        rounded: !widget.bare,
        onTap: () => setState(() => _asked = true),
      );
    }
    if ((_w == null || _h == null) && _probe == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _probeIfUnknown());
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    final image = AzamanNetworkImage(
      imageUrl: _resolveMediaUrl(payload.url!),
      fit: BoxFit.cover,
      // One width whatever shape the box settles at, so measuring the photo
      // and drawing it share one download.
      requestWidth: kChatPhotoMaxWidth,
      width: box.width,
      height: box.height,
      semanticLabel: payload.caption == null
          ? 'Photo'
          : 'Photo: ${payload.caption}',
      errorWidget: (_, __, ___) => _ErrorTile(
        colors: widget.colors,
        icon: HugeIconsStroke.image01,
        label: 'Image unavailable',
      ),
      placeholder: (_, url) =>
          _LoadingTile(colors: widget.colors, height: box.height),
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

class _VideoBubble extends StatelessWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  const _VideoBubble({required this.payload, required this.colors});

  @override
  Widget build(BuildContext context) {
    if (payload.url == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        _openMediaViewer(context, payload);
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 260,
              height: 160,
              color: colors.card,
              child: const Icon(
                HugeIconsStroke.film01,
                size: 40,
                color: Colors.white24,
              ),
            ),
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
                bottom: 6,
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
// stops the previous one via the shared `_AudioBubblePlayer` singleton.
// ─────────────────────────────────────────────────────────────────────────────

class _AudioBubble extends StatefulWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  final bool isMe;
  const _AudioBubble({
    required this.payload,
    required this.colors,
    required this.isMe,
  });

  @override
  State<_AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends State<_AudioBubble>
    with WidgetsBindingObserver {
  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;

  Duration _position = Duration.zero;
  Duration? _duration;
  bool _playing = false;
  bool _loading = false;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final declaredSec = widget.payload.duration;
    if (declaredSec != null && declaredSec > 0) {
      _duration = Duration(seconds: declaredSec);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _playing && _player != null) {
      _player!.pause();
      setState(() => _playing = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _positionSub?.cancel();
    _stateSub?.cancel();
    final p = _player;
    if (p != null) {
      _AudioBubblePlayerRegistry.instance.unregister(p);
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _ensurePlayer() async {
    if (_player != null) return;
    final p = AudioPlayer();
    _player = p;
    _AudioBubblePlayerRegistry.instance.register(p);

    _positionSub = p.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _stateSub = p.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state == PlayerState.playing;
        if (state == PlayerState.completed) {
          _position = Duration.zero;
          _playing = false;
        }
      });
    });

    final dur = await p.getDuration().catchError((_) => null);
    if (mounted && dur != null && dur != Duration.zero) {
      setState(() => _duration = dur);
    }
  }

  Future<void> _toggle() async {
    final url = widget.payload.url;
    if (url == null) return;
    HapticFeedback.lightImpact();
    await _ensurePlayer();
    final p = _player!;

    if (_playing) {
      await p.pause();
      return;
    }
    // Stop any other active audio bubbles before starting this one.
    _AudioBubblePlayerRegistry.instance.stopOthers(p);

    setState(() => _loading = true);
    try {
      // If we've already loaded once, the source is set; just resume.
      // Otherwise set it and play. audioplayers handles seeking after
      // setSourceUrl; we use UrlSource for remote audio.
      if (_position == Duration.zero) {
        await p.play(UrlSource(_resolveMediaUrl(url)));
      } else {
        await p.resume();
      }
      // Pull final duration if we still don't have it.
      if (_duration == null || _duration == Duration.zero) {
        final dur = await p.getDuration().catchError((_) => null);
        if (mounted && dur != null && dur != Duration.zero) {
          setState(() => _duration = dur);
        }
      }
    } catch (_) {
      // Fall back to the system viewer for codecs the package can't
      // handle (e.g. some HEIC-style audio variants).
      if (mounted) await _openInSystemViewer(context, widget.payload);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _seek(double fraction) async {
    if (_duration == null || _duration == Duration.zero) return;
    HapticFeedback.selectionClick();
    final target = Duration(
      milliseconds: (_duration!.inMilliseconds * fraction).round(),
    );
    setState(() => _position = target);
    await _ensurePlayer();
    await _player!.seek(target);
  }

  void _cycleSpeed() {
    HapticFeedback.selectionClick();
    const speeds = [1.0, 1.5, 2.0];
    final next = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    setState(() => _speed = next);
    if (_player != null) _player!.setPlaybackRate(next);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.isMe
        ? (widget.colors.isDark ? Colors.white : Colors.black87)
        : widget.colors.accent;
    final dur = _duration;
    final progress = (dur != null && dur.inMilliseconds > 0)
        ? (_position.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final label = _playing || _position > Duration.zero
        ? _formatDurationFromMs(_position.inSeconds)
        : (widget.payload.duration != null
              ? _formatDurationFromMs(widget.payload.duration!)
              : '0:00');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      child: Row(
        children: [
          GestureDetector(
            onTap: _toggle,
            child: Container(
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
                            : HugeIconsStroke.playCircle,
                        color: accent,
                        size: 22,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                final box = context.findRenderObject() as RenderBox?;
                if (box == null) return;
                final local = box.globalToLocal(d.globalPosition);
                final width = box.size.width;
                if (width <= 0) return;
                _seek((local.dx / width).clamp(0.0, 1.0));
              },
              onHorizontalDragUpdate: (d) {
                final box = context.findRenderObject() as RenderBox?;
                if (box == null) return;
                final local = box.globalToLocal(d.globalPosition);
                final width = box.size.width;
                if (width <= 0) return;
                _seek((local.dx / width).clamp(0.0, 1.0));
              },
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
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: accent.withValues(alpha: 0.85),
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (_playing || _position > Duration.zero) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: _cycleSpeed,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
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
          ],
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

/// Tracks every active `AudioPlayer` from a chat audio bubble so that
/// when the user starts a new bubble, every other one pauses. Mirrors
/// the WhatsApp / iMessage behaviour where only one voice note plays
/// at a time.
class _AudioBubblePlayerRegistry {
  _AudioBubblePlayerRegistry._();
  static final _AudioBubblePlayerRegistry instance =
      _AudioBubblePlayerRegistry._();

  final Set<AudioPlayer> _players = <AudioPlayer>{};

  void register(AudioPlayer p) => _players.add(p);
  void unregister(AudioPlayer p) => _players.remove(p);

  void stopOthers(AudioPlayer me) {
    for (final p in _players) {
      if (identical(p, me)) continue;
      // Best-effort — we don't await so the new playback isn't blocked
      // by a stale reference's pause latency.
      // ignore: discarded_futures
      p.pause();
    }
  }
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
    final samples = peaks ?? List<int>.filled(40, 6);
    return LayoutBuilder(
      builder: (_, c) {
        final barWidth = (c.maxWidth / samples.length).clamp(1.0, 4.0);
        final filledIndex = (samples.length * progress).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(samples.length, (i) {
            final v = samples[i];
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
  return RegExp(r'^[^\n/\\:]{1,200}\.[A-Za-z0-9]{1,8}$').hasMatch(text)
      ? text
      : null;
}

class _DocumentBubble extends StatelessWidget {
  final ChatMediaPayload payload;
  final AzamanColors colors;
  const _DocumentBubble({required this.payload, required this.colors});

  @override
  Widget build(BuildContext context) {
    final filename =
        documentName(payload.caption) ??
        payload.url?.split('/').last ??
        'Document';
    final size = _formatBytes(payload.size);
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        _openInSystemViewer(context, payload);
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _iconForMime(payload.mimeType),
                color: colors.accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    filename,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (size.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        size,
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              HugeIconsStroke.download04,
              color: colors.textTertiary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForMime(String? mime) {
    if (mime == null) return HugeIconsStroke.file01;
    if (mime.contains('pdf')) return HugeIconsStroke.pdf01;
    if (mime.contains('word') || mime.contains('msword')) {
      return HugeIconsStroke.note01;
    }
    if (mime.contains('excel') || mime.contains('spreadsheet')) {
      return HugeIconsStroke.grid;
    }
    if (mime.contains('presentation')) return HugeIconsStroke.film01;
    if (mime.startsWith('text')) return HugeIconsStroke.note01;
    return HugeIconsStroke.file01;
  }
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

    if (preview == null || !preview.hasUsefulMetadata) {
      return GestureDetector(
        onTap: open,
        child: Container(
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxWidth: 280),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.divider),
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

    return GestureDetector(
      onTap: open,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview.image != null &&
                (ref.watch(chatPicturesLoadProvider) ||
                    ref
                            .watch(
                              pictureSavedProvider(
                                _resolveMediaUrl(preview.image!),
                              ),
                            )
                            .valueOrNull ==
                        true))
              AspectRatio(
                aspectRatio: 16 / 9,
                child: AzamanNetworkImage(
                  imageUrl: preview.image!,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(color: colors.surface),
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
                      firstWebLink(url)?.host ?? url,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (preview.title != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview.title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (preview.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
