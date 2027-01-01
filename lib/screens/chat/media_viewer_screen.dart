// =============================================================================
// MEDIA VIEWER SCREEN — Phase 11.1
//
// Full-screen pinch-zoom gallery for chat media (WhatsApp/Telegram parity).
// Supports: images with InteractiveViewer, videos with VideoPlayer,
// swipe between items via PageView, Hero transitions, save/share/forward.
// =============================================================================

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:azaman/services/chat_media_export.dart';
import 'package:share_plus/share_plus.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/config.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_photo_layout.dart' show kChatPhotoMaxWidth;
import 'package:azaman/services/screen_turning.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class MediaViewerScreen extends StatefulWidget {
  final List<MediaViewerItem> items;
  final int initialIndex;
  final String heroTag;
  final ValueChanged<int>? onPageChanged;
  final bool Function(MediaViewerItem)? canExport;

  const MediaViewerScreen({
    super.key,
    required this.items,
    this.initialIndex = 0,
    required this.heroTag,
    this.onPageChanged,
    this.canExport,
  });

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

/// A single media item for the viewer.
class MediaViewerItem {
  final String url;
  final String type; // IMAGE | VIDEO
  final String? caption;
  final Size? pixels;

  /// The phone's own copy, used instead of the address while it is there.
  final String? file;

  const MediaViewerItem({
    required this.url,
    required this.type,
    this.caption,
    this.pixels,
    this.file,
  });
}

class _MediaViewerScreenState extends State<MediaViewerScreen>
    with ScreenMayTurn {
  late PageController _pageController;
  late int _currentIndex;
  bool _showUI = true;
  bool _isSaving = false;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  }

  @override
  void dispose() {
    _pageController.dispose();
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
    super.dispose();
  }

  String _resolveUrl(String url) {
    if (url.startsWith('http')) return url;
    return '${AppConfig.baseUrl}$url';
  }

  void _toggleUI() {
    setState(() => _showUI = !_showUI);
  }

  Future<ChatExport?> _copy(MediaViewerItem item) => readChatExport(
    url: _resolveUrl(item.url),
    localPath: item.file,
    video: item.type == 'VIDEO',
    allowed: () => _canExport(item),
  );

  bool _canExport(MediaViewerItem item) =>
      mounted &&
      _currentIndex < widget.items.length &&
      identical(widget.items[_currentIndex], item) &&
      ModalRoute.isCurrentOf(context) == true &&
      (widget.canExport?.call(item) ?? true);

  Future<void> _saveMedia() async {
    if (_isSaving || _isSharing) return;
    setState(() => _isSaving = true);
    HapticFeedback.lightImpact();
    try {
      final item = widget.items[_currentIndex];
      if (!_canExport(item)) return;
      final file = await _copy(item);
      if (file == null || !_canExport(item)) return;
      // The phone asks where to keep it. A copy in the app's own temporary
      // folder is one nobody can find again.
      final kept = await FilePicker.platform.saveFile(
        fileName: file.name,
        bytes: file.bytes,
      );
      if (kept != null && mounted && _canExport(item)) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage('Saved to this phone.', kind: AzMessageKind.done),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage('Not saved. ${plainError(e)}'));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _shareMedia() async {
    if (_isSharing || _isSaving) return;
    setState(() => _isSharing = true);
    HapticFeedback.lightImpact();
    try {
      final item = widget.items[_currentIndex];
      if (!_canExport(item)) return;
      final file = await _copy(item);
      if (file == null || !_canExport(item)) return;
      if (!mounted) return;
      final box = context.findRenderObject();
      await SharePlus.instance.share(
        ShareParams(
          text: item.caption,
          files: [
            XFile.fromData(file.bytes, name: file.name, mimeType: file.mime),
          ],
          fileNameOverrides: [file.name],
          sharePositionOrigin: box is RenderBox
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage('Not shared. ${plainError(e)}'));
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ── PageView for swiping between media items ──────────────────────
          GestureDetector(
            onTap: _toggleUI,
            child: PageView.builder(
              controller: _pageController,
              physics: widget.items.length == 1
                  ? const NeverScrollableScrollPhysics()
                  : const ClampingScrollPhysics(),
              itemCount: widget.items.length,
              onPageChanged: (i) {
                setState(() => _currentIndex = i);
                widget.onPageChanged?.call(i);
              },
              itemBuilder: (context, i) {
                final item = widget.items[i];
                final isCurrent = i == _currentIndex;
                if (item.type == 'VIDEO') {
                  return _VideoViewer(
                    key: ObjectKey(item),
                    active: visible && isCurrent,
                    url: _resolveUrl(item.url),
                    file: item.file,
                    heroTag: isCurrent ? widget.heroTag : null,
                  );
                }
                return _ImageViewer(
                  pixels: item.pixels,
                  url: _resolveUrl(item.url),
                  file: item.file,
                  heroTag: isCurrent ? '${widget.heroTag}_$i' : null,
                );
              },
            ),
          ),

          // ── Top bar (close, counter, save, share) ─────────────────────────
          if (_showUI) ...[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.7),
                      Colors.transparent,
                    ],
                  ),
                ),
                padding: EdgeInsets.only(
                  top: MediaQuery.of(context).padding.top + 8,
                  left: 8,
                  right: 8,
                  bottom: 12,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(
                        HugeIconsStroke.cancel01,
                        color: Colors.white,
                        size: 26,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    if (widget.items.length > 1) ...[
                      const Spacer(),
                      Text(
                        '${_currentIndex + 1} / ${widget.items.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const Spacer(),
                    IconButton(
                      tooltip: _isSaving ? 'Saving' : 'Save to this phone',
                      icon: _isSaving
                          ? const AzTurning(color: Colors.white)
                          : const Icon(
                              HugeIconsStroke.download04,
                              color: Colors.white,
                              size: 24,
                            ),
                      onPressed: _isSharing || _isSaving ? null : _saveMedia,
                    ),
                    IconButton(
                      tooltip: _isSharing ? 'Sharing' : 'Share',
                      icon: _isSharing
                          ? const AzTurning(color: Colors.white)
                          : const Icon(
                              HugeIconsStroke.share01,
                              color: Colors.white,
                              size: 24,
                            ),
                      onPressed: _isSharing || _isSaving ? null : _shareMedia,
                    ),
                  ],
                ),
              ),
            ),

            // ── Caption at bottom ──────────────────────────────────────────
            if (widget.items[_currentIndex].caption != null &&
                widget.items[_currentIndex].caption!.isNotEmpty)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.8),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    bottom: MediaQuery.of(context).padding.bottom + 16,
                    top: 24,
                  ),
                  child: Text(
                    widget.items[_currentIndex].caption!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.4,
                    ),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// IMAGE VIEWER — pinch-zoom with InteractiveViewer + Hero transition
// ─────────────────────────────────────────────────────────────────────────────
class ChatPhotoViewport extends StatefulWidget {
  const ChatPhotoViewport({
    super.key,
    required this.viewport,
    required this.pixels,
    required this.child,
  });
  final Size viewport;
  final Size? pixels;
  final Widget child;

  @override
  State<ChatPhotoViewport> createState() => _ChatPhotoViewportState();
}

class _ChatPhotoViewportState extends State<ChatPhotoViewport> {
  late final _transform = _PhotoTransform(widget.viewport, widget.pixels);

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _transform,
    // Legacy attachments can lack dimensions. Use the already decoded photo
    // once per gesture so neither local nor cached images need a second fetch.
    onInteractionStart: (_) {
      if (widget.pixels != null && !widget.pixels!.isEmpty) return;
      Size? size;
      void visit(RenderObject node) {
        if (node is RenderImage && node.image != null) {
          final photo = node.image!;
          size = Size(photo.width.toDouble(), photo.height.toDouble());
        } else {
          node.visitChildren(visit);
        }
      }

      context.findRenderObject()?.visitChildren(visit);
      if (size != null) {
        _transform.fitted = applyBoxFit(
          BoxFit.contain,
          size!,
          widget.viewport,
        ).destination;
      }
    },
    minScale: 1,
    maxScale: 5,
    child: widget.child,
  );
}

// BoxFit.contain leaves empty bands for tall or wide images. Constrain the
// actual picture, including inertial motion, instead of panning those bands.
class _PhotoTransform extends TransformationController {
  _PhotoTransform(this.viewport, Size? pixels)
    : fitted = pixels == null || pixels.isEmpty
          ? viewport
          : applyBoxFit(BoxFit.contain, pixels, viewport).destination;

  final Size viewport;
  Size fitted;

  @override
  set value(Matrix4 next) {
    final scale = next.getMaxScaleOnAxis();
    double bound(double span, double image, double proposed) {
      final center = span * (1 - scale) / 2;
      final travel = (image * scale - span) / 2;
      return travel <= 0
          ? center
          : proposed.clamp(center - travel, center + travel);
    }

    final adjusted = next.clone();
    adjusted.storage[12] = bound(
      viewport.width,
      fitted.width,
      next.storage[12],
    );
    adjusted.storage[13] = bound(
      viewport.height,
      fitted.height,
      next.storage[13],
    );
    super.value = adjusted;
  }
}

class _ImageViewer extends StatelessWidget {
  final String url;
  final String? file;
  final String? heroTag;

  final Size? pixels;
  const _ImageViewer({required this.url, this.file, this.heroTag, this.pixels});

  @override
  Widget build(BuildContext context) {
    final fromServer = AzamanNetworkImage(
      imageUrl: url,
      fit: BoxFit.contain,
      fullSize: true,
      semanticLabel: 'Photo',
      // The copy the thread already holds shows while the original loads.
      requestWidth: kChatPhotoMaxWidth,
      placeholder: (_, __) => const AzLoadingRows(ink: Colors.white54),
      errorWidget: (_, __, ___) => const Center(
        child: Icon(
          HugeIconsStroke.imageNotFound01,
          color: Colors.white38,
          size: 48,
        ),
      ),
    );
    final own = file;
    Widget image = own == null
        ? fromServer
        : Image.file(
            File(own),
            fit: BoxFit.contain,
            semanticLabel: 'Photo',
            errorBuilder: (_, __, ___) => fromServer,
          );

    final picture = image;
    image = LayoutBuilder(
      builder: (_, constraints) {
        final viewport = constraints.biggest;
        return ChatPhotoViewport(
          key: ValueKey((url, file, viewport, pixels)),
          viewport: viewport,
          pixels: pixels,
          child: picture,
        );
      },
    );

    // Hero transition for smooth enter/exit
    if (heroTag != null) {
      return Hero(tag: heroTag!, child: image);
    }
    return image;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// VIDEO VIEWER — VideoPlayer with controls
// ─────────────────────────────────────────────────────────────────────────────
class _VideoViewer extends StatefulWidget {
  final String url;
  final String? file;
  final String? heroTag;

  final bool active;
  const _VideoViewer({
    super.key,
    required this.active,
    required this.url,
    this.file,
    this.heroTag,
  });

  @override
  State<_VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends State<_VideoViewer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _isPlaying = false;
  bool _failed = false;
  bool _interrupted = false;
  final bool _showControls = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(_VideoViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      _interrupt();
    } else if (_controller == null && !_failed) {
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _interrupt();
  }

  // A neighbouring page may be built during a drag. It must not start a
  // second soundtrack, even if its player finishes loading after a swipe.
  void _interrupt() {
    _interrupted = true;
    final player = _controller;
    if (player != null && player.value.isPlaying) _setPlaying(player, false);
  }

  Future<void> _start() async {
    _interrupted = false;
    try {
      final own = widget.file;
      final player = _controller = own != null && File(own).existsSync()
          ? VideoPlayerController.file(File(own))
          : VideoPlayerController.networkUrl(Uri.parse(widget.url));
      await player.initialize();
      if (!mounted || player != _controller) return;
      await player.setLooping(true);
      if (!mounted || player != _controller) return;
      player.addListener(_listener);
      setState(() => _isInitialized = true);
      if (!_interrupted &&
          widget.active &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _setPlaying(player, true);
      }
    } catch (_) {
      if (mounted) _fail();
    }
  }

  Future<void> _setPlaying(VideoPlayerController player, bool play) async {
    try {
      if (play) {
        await player.play();
      } else {
        await player.pause();
      }
    } catch (_) {
      if (mounted && player == _controller) _fail();
    }
  }

  void _fail() {
    final player = _controller;
    _controller = null;
    player?.removeListener(_listener);
    player?.dispose();
    setState(() {
      _failed = true;
      _isPlaying = false;
      _isInitialized = false;
    });
  }

  void _listener() {
    if (!mounted || _controller == null) return;
    final value = _controller!.value;
    if (value.hasError) {
      _fail();
    } else if (value.isPlaying != _isPlaying) {
      setState(() => _isPlaying = value.isPlaying);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_listener);
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    if (_controller == null || !_isInitialized || !widget.active) return;
    _setPlaying(_controller!, !_controller!.value.isPlaying);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 48),
          ),
          onPressed: widget.active
              ? () {
                  setState(() => _failed = false);
                  _start();
                }
              : null,
          child: const Text('Video unavailable. Try again'),
        ),
      );
    }
    if (!_isInitialized) {
      return const AzLoadingRows(rows: 3, ink: Colors.white54);
    }

    final aspectRatio = _controller!.value.aspectRatio;

    Widget content = Stack(
      alignment: Alignment.center,
      children: [
        // Video
        Center(
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: VideoPlayer(_controller!),
          ),
        ),

        // Tap to play/pause
        if (_showControls)
          GestureDetector(
            onTap: _togglePlayPause,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _isPlaying ? HugeIconsStroke.pause : HugeIconsStroke.play,
                color: Colors.white,
                size: 36,
              ),
            ),
          ),

        // Progress bar at bottom
        if (_showControls)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: VideoProgressIndicator(
              _controller!,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: Colors.white,
                bufferedColor: Colors.white24,
                backgroundColor: Colors.white12,
              ),
              padding: const EdgeInsets.only(
                top: 24,
                left: 8,
                right: 8,
                bottom: 8,
              ),
            ),
          ),
      ],
    );

    if (widget.heroTag != null) {
      content = Hero(tag: widget.heroTag!, child: content);
    }
    return content;
  }
}
