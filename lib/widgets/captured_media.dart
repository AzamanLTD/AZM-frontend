import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:http_parser/http_parser.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';

MediaType? captureType(XFile file) {
  final mime = file.mimeType?.split(';').first.trim().toLowerCase();
  if (mime != null &&
      const {
        'image/jpeg',
        'image/png',
        'image/webp',
        'image/heic',
        'image/gif',
        'video/mp4',
        'video/quicktime',
        'video/webm',
      }.contains(mime)) {
    return MediaType.parse(mime);
  }
  return switch (file.name.toLowerCase().split('.').last) {
    'jpg' || 'jpeg' => MediaType('image', 'jpeg'),
    'png' ||
    'webp' ||
    'gif' ||
    'heic' => MediaType('image', file.name.toLowerCase().split('.').last),
    'mov' => MediaType('video', 'quicktime'),
    'mp4' || 'm4v' => MediaType('video', 'mp4'),
    'webm' => MediaType('video', 'webm'),
    _ => null,
  };
}

/// A camera file can be a browser blob URL or a native path. Neither is
/// uploaded until the person has seen the preview and explicitly continued.
class CapturedMedia extends StatefulWidget {
  const CapturedMedia({
    super.key,
    required this.file,
    required this.video,
    required this.onReady,
    this.fit = BoxFit.contain,
  });
  final XFile file;
  final bool video;
  final VoidCallback onReady;

  /// How a photo fills its place. A video keeps its own shape.
  final BoxFit fit;
  @override
  State<CapturedMedia> createState() => _CapturedMediaState();
}

class _CapturedMediaState extends State<CapturedMedia> {
  VideoPlayerController? _player;
  Uint8List? _bytes;
  bool _failed = false;
  bool _ready = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (widget.video) {
        final player = _player = kIsWeb
            ? VideoPlayerController.networkUrl(Uri.parse(widget.file.path))
            : VideoPlayerController.file(File(widget.file.path));
        await player.initialize();
        if (!mounted) return;
        if (player.value.duration > const Duration(minutes: 2)) {
          throw const FormatException();
        }
        _notify();
      } else {
        _bytes = await widget.file.readAsBytes();
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _notify() {
    if (_ready) return;
    _ready = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onReady();
    });
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const error = Center(
      child: Text(
        'Cannot preview this file. Choose a photo or a video under two minutes.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white),
      ),
    );
    if (_failed) return error;
    final player = _player;
    if (player != null && player.value.isInitialized) {
      return Center(
        child: AspectRatio(
          aspectRatio: player.value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(player),
              Center(
                child: ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: player,
                  builder: (_, v, child) => IconButton.filled(
                    tooltip: v.isPlaying ? 'Pause' : 'Play',
                    onPressed: () async {
                      if (v.isPlaying) {
                        await player.pause();
                      } else {
                        if (v.position >= v.duration) {
                          await player.seekTo(Duration.zero);
                        }
                        if (mounted) await player.play();
                      }
                    },
                    icon: Icon(v.isPlaying ? HugeIconsStroke.pause : HugeIconsStroke.play),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_bytes == null) return const Center(child: AzTurning(size: 28));
    return Image.memory(
      _bytes!,
      fit: widget.fit,
      cacheWidth: 1600,
      errorBuilder: (_, __, ___) => error,
      frameBuilder: (_, child, frame, sync) {
        if (frame != null) _notify();
        return child;
      },
    );
  }
}

Future<bool?> confirmChatCapture(BuildContext context, XFile file, bool clip) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) {
        var ready = false;
        return StatefulBuilder(
          builder: (_, update) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheet).height * .7,
              child: Column(
                children: [
                  Expanded(
                    child: ColoredBox(
                      color: Colors.black,
                      child: SizedBox.expand(
                        child: CapturedMedia(
                          file: file,
                          video: clip,
                          onReady: () => update(() => ready = true),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(sheet, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: ready
                              ? () => Navigator.pop(sheet, true)
                              : null,
                          child: Text(clip ? 'Send video' : 'Send photo'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
