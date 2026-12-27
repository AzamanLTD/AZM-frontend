import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

enum PhotoShape { logo, banner, gallery }

Future<File?> frameFile(
  BuildContext context,
  File file,
  PhotoShape shape,
) async {
  try {
    if (await file.length() > 20 * 1024 * 1024) {
      throw const FormatException();
    }
    final bytes = await file.readAsBytes();
    if (!context.mounted) return null;
    final result = await framePhoto(context, bytes, shape);
    if (result == null) return null;
    final dir = await getTemporaryDirectory();
    return await File(
      '${dir.path}/frame-${DateTime.now().microsecondsSinceEpoch}.png',
    ).writeAsBytes(result);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          'Could not open the image. Try another photo.',
          kind: AzMessageKind.problem,
        ),
      );
    }
    return null;
  }
}

Future<void> discardFrame(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // The operating system may already have cleared the temporary directory.
  }
}

Future<Uint8List?> framePhoto(
  BuildContext context,
  Uint8List data,
  PhotoShape shape,
) async {
  if (data.length > 20 * 1024 * 1024) {
    throw const FormatException('Choose a smaller image.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(data);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) {
      final scale = math.min(1, 2048 / math.max(w, h));
      return ui.TargetImageSize(
        width: math.max(1, (w * scale).round()),
        height: math.max(1, (h * scale).round()),
      );
    },
  );
  late final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  if (!context.mounted) {
    image.dispose();
    return null;
  }
  final route = MaterialPageRoute<Uint8List>(
    builder: (_) => _Frame(image, shape),
  );
  final answer = await Navigator.of(context).push(route);
  route.completed.whenComplete(image.dispose);
  return answer;
}

class _Frame extends StatefulWidget {
  const _Frame(this.image, this.shape);
  final ui.Image image;
  final PhotoShape shape;
  @override
  State<_Frame> createState() => _FrameState();
}

class _FrameState extends State<_Frame> {
  int turn = 0;
  double zoom = 1;
  Offset shift = Offset.zero;
  bool busy = false;
  String? error;
  double get ratio => switch (widget.shape) {
    PhotoShape.logo => 1,
    PhotoShape.banner => 2.5,
    PhotoShape.gallery => 4 / 3,
  };
  FramePainter get painter =>
      FramePainter(widget.image, ratio, turn, zoom, shift);
  void update(double z, Offset offset) {
    if (busy) return;
    setState(() {
      zoom = z;
      shift = FramePainter(widget.image, ratio, turn, z, offset).position;
    });
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final width = widget.shape == PhotoShape.logo ? 960 : 1280;
      final height = (width / ratio).round();
      final rec = ui.PictureRecorder();
      painter.paint(Canvas(rec), Size(width.toDouble(), height.toDouble()));
      final picture = rec.endRecording();
      final result = await picture.toImage(width, height);
      picture.dispose();
      final bytes = await result.toByteData(format: ui.ImageByteFormat.png);
      result.dispose();
      if (bytes == null || bytes.lengthInBytes > 5 * 1024 * 1024) {
        throw const FormatException();
      }
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.pop(context, bytes.buffer.asUint8List());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not prepare this picture. Try a smaller photo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = widget.shape == PhotoShape.logo;
    final preview = AspectRatio(
      aspectRatio: ratio,
      child: CustomPaint(painter: painter),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Position your photo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Drag to position the photo. Zoom to refine the crop.'),
            const SizedBox(height: 16),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    onPanUpdate: (event) =>
                        update(zoom, shift + event.delta / box.maxWidth),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(
                        children: [
                          preview,
                          Positioned.fill(
                            child: IgnorePointer(
                              child: FractionallySizedBox(
                                widthFactor: 1 / 3,
                                heightFactor: 1 / 3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                const Text('Zoom'),
                Expanded(
                  child: Slider(
                    value: zoom,
                    min: 1,
                    max: 4,
                    onChanged: busy ? null : (z) => update(z, shift),
                  ),
                ),
                Text('${(zoom * 100).round()}%'),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          turn = (turn + 1) % 4;
                          update(1, Offset.zero);
                        },
                  child: const Text('Rotate 90 degrees'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          turn = 0;
                          update(1, Offset.zero);
                        },
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Preview'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: avatar ? 88 : 240,
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(avatar ? 24 : 14),
                  child: preview,
                ),
              ),
            ),
            if (error != null) Text(error!),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
              onPressed: busy ? null : save,
              child: Text(busy ? 'Preparing photo...' : 'Use this crop'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Positions are fractions of the frame width, shared by preview and export.
class FramePainter extends CustomPainter {
  FramePainter(this.image, this.ratio, this.turn, this.zoom, this.shift);
  final ui.Image image;
  final double ratio, zoom;
  final int turn;
  final Offset shift;
  int get w => turn.isEven ? image.width : image.height;
  int get h => turn.isEven ? image.height : image.width;
  double get scale => math.max(1 / w, 1 / (ratio * h)) * zoom;
  Offset get position {
    final dx = math.max(0.0, (w * scale - 1) / 2);
    final dy = math.max(0.0, (h * scale - 1 / ratio) / 2);
    return Offset(shift.dx.clamp(-dx, dx), shift.dy.clamp(-dy, dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      size.width / 2 + position.dx * size.width,
      size.height / 2 + position.dy * size.width,
    );
    canvas.rotate(turn * math.pi / 2);
    canvas.scale(scale * size.width);
    canvas.drawImage(
      image,
      Offset(-image.width / 2, -image.height / 2),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(FramePainter old) =>
      old.turn != turn ||
      old.zoom != zoom ||
      old.shift != shift ||
      old.image != image ||
      old.ratio != ratio;
}
