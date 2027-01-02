import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:http_parser/http_parser.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat/chat_photo_edit.dart';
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
    this.onPlayer,
    this.playRange,
  });
  final XFile file;
  final ValueChanged<VideoPlayerController>? onPlayer;
  final RangeValues? playRange;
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
        widget.onPlayer?.call(player);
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
                        final range = widget.playRange;
                        final start = range?.start.round() ?? 0;
                        final end =
                            range?.end.round() ?? v.duration.inMilliseconds;
                        if (v.position.inMilliseconds < start ||
                            v.position.inMilliseconds >= end) {
                          await player.seekTo(Duration(milliseconds: start));
                        }
                        if (mounted) await player.play();
                      }
                    },
                    icon: Icon(
                      v.isPlaying
                          ? HugeIconsStroke.pause
                          : HugeIconsStroke.play,
                    ),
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

Future<bool?> confirmChatCapture(
  BuildContext context,
  XFile file,
  bool clip, {
  ValueChanged<XFile>? onEdited,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  enableDrag: clip || onEdited == null || captureType(file)?.subtype == 'gif',
  useSafeArea: true,
  builder: (sheet) {
    if (clip && onEdited != null && !kIsWeb && Platform.isAndroid) {
      return _ClipSheet(file: file, onEdited: onEdited);
    }
    if (!clip && onEdited != null && captureType(file)?.subtype != 'gif') {
      return ChatPhotoEdit(file: file, onEdited: onEdited);
    }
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

/// The Android exporter only receives local picker files and explicit bounds.
Future<XFile> editChatClip(
  XFile file,
  int start,
  int end,
  int duration,
  bool mute,
) async {
  if (start < 0 || end <= start || end > duration || duration > 120000) {
    throw const FormatException();
  }
  if (!mute && start == 0 && end == duration) return file;
  final path = await const MethodChannel('azaman/chat_clip')
      .invokeMethod<String>('edit', {
        'path': file.path,
        'start': start,
        'end': end,
        'mute': mute,
      });
  if (path == null || path.isEmpty || path == file.path) {
    throw const FormatException();
  }
  return XFile(path, mimeType: 'video/mp4');
}

class _ClipSheet extends StatefulWidget {
  const _ClipSheet({required this.file, required this.onEdited});
  final XFile file;
  final ValueChanged<XFile> onEdited;
  @override
  State<_ClipSheet> createState() => _ClipSheetState();
}

class _ClipSheetState extends State<_ClipSheet> {
  VideoPlayerController? player;
  RangeValues range = const RangeValues(0, 1);
  bool mute = false, busy = false, failed = false, resetting = false;

  void ready(VideoPlayerController controller) {
    if (!mounted || controller.value.duration.inMilliseconds <= 0) return;
    setState(() {
      player = controller;
      range = RangeValues(
        0,
        controller.value.duration.inMilliseconds.toDouble(),
      );
    });
    controller.addListener(checkEnd);
  }

  Future<void> checkEnd() async {
    final p = player;
    if (resetting ||
        p == null ||
        !p.value.isPlaying ||
        p.value.position.inMilliseconds < range.end.round()) {
      return;
    }
    resetting = true;
    try {
      await p.pause();
      if (mounted) await p.seekTo(Duration(milliseconds: range.start.round()));
    } finally {
      resetting = false;
    }
  }

  @override
  void dispose() {
    player?.removeListener(checkEnd);
    super.dispose();
  }

  Future<void> send() async {
    final p = player;
    if (p == null || busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await p.pause();
      if (!mounted) return;
      final original = widget.file;
      final result = await editChatClip(
        original,
        range.start.round(),
        range.end.round(),
        p.value.duration.inMilliseconds,
        mute,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        if (result.path != original.path) await File(result.path).delete();
        if (mounted) setState(() => busy = false);
        return;
      }
      widget.onEdited(result);
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = player;
    String stamp(double ms) => (ms / 1000).toStringAsFixed(1);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: Column(
          children: [
            Expanded(
              child: AbsorbPointer(
                absorbing: busy,
                child: CapturedMedia(
                  file: widget.file,
                  video: true,
                  onReady: () {},
                  onPlayer: ready,
                  playRange: range,
                ),
              ),
            ),
            if (p != null) ...[
              Text('${stamp(range.start)}s – ${stamp(range.end)}s'),
              RangeSlider(
                values: range,
                max: p.value.duration.inMilliseconds.toDouble(),
                semanticFormatterCallback: (v) => '${stamp(v)} seconds',
                onChangeStart: (_) => p.pause(),
                onChanged: busy
                    ? null
                    : (r) {
                        if (r.end - r.start >= 250) setState(() => range = r);
                      },
                onChangeEnd: (_) =>
                    p.seekTo(Duration(milliseconds: range.start.round())),
              ),
            ],
            if (failed)
              const Text('Could not save this edit. Nothing was sent.'),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  IconButton(
                    tooltip: mute ? 'Restore sound' : 'Mute video',
                    icon: Icon(
                      mute
                          ? HugeIconsStroke.volumeOff
                          : HugeIconsStroke.volumeHigh,
                    ),
                    onPressed: p == null || busy
                        ? null
                        : () {
                            setState(() => mute = !mute);
                            p.setVolume(mute ? 0 : 1);
                          },
                  ),
                  FilledButton(
                    onPressed: p == null || busy ? null : send,
                    child: busy ? const AzTurning() : const Text('Send video'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
