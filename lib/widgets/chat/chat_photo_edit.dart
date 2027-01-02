import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:azaman/widgets/az_loading.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

typedef _Stroke = ({List<Offset> points, Color color, double width});

/// Preview and export use the same source coordinates. A crop never stretches
/// the ink or the photo, and undo restores the previous framing.
class ChatPhotoEdit extends StatefulWidget {
  const ChatPhotoEdit({super.key, required this.file, required this.onEdited});

  final XFile file;
  final ValueChanged<XFile> onEdited;

  @override
  State<ChatPhotoEdit> createState() => _ChatPhotoEditState();
}

class _ChatPhotoEditState extends State<ChatPhotoEdit> {
  ui.Image? image;
  Rect frame = Rect.zero;
  final strokes = <_Stroke>[];
  final changes = <({Rect frame, int count})>[];
  bool drawing = false;
  bool cropping = false;
  bool sending = false;
  String? error;
  Rect? selection;
  Offset? start;
  Color ink = Colors.white;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await widget.file.readAsBytes(),
      );
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (w, h) => w >= h
            ? ui.TargetImageSize(width: math.min(2160, w))
            : ui.TargetImageSize(height: math.min(2160, h)),
      );
      try {
        final first = await codec.getNextFrame();
        if (!mounted) {
          first.image.dispose();
          return;
        }
        setState(() {
          image = first.image;
          frame = Rect.fromLTWH(
            0,
            0,
            first.image.width.toDouble(),
            first.image.height.toDouble(),
          );
          animated = codec.frameCount > 1;
        });
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Cannot open this photo.');
    }
  }

  bool animated = false;

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  void _undo() {
    setState(() {
      final last = changes.removeLast();
      frame = last.frame;
      strokes.length = last.count;
      error = null;
    });
  }

  Future<void> _send() async {
    if (sending || image == null) return;
    if (changes.isEmpty) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final bytes = await _render(image!, frame, strokes);
      if (bytes.length > 10 * 1024 * 1024) throw const FormatException();
      if (!mounted) return;
      const mime = 'image/png';
      final name = 'chat-${const Uuid().v4()}.png';
      final XFile edited;
      if (kIsWeb) {
        edited = XFile.fromData(bytes, name: name, mimeType: mime);
      } else {
        final folder = await getTemporaryDirectory();
        if (!mounted) return;
        final temporary = File('${folder.path}/$name');
        await temporary.writeAsBytes(bytes, flush: true);
        if (!mounted) {
          await temporary.delete();
          return;
        }
        edited = XFile(temporary.path, mimeType: mime);
      }
      if (!mounted) return;
      if (ModalRoute.isCurrentOf(context) != true) {
        setState(() => sending = false);
        if (!kIsWeb) await File(edited.path).delete();
        return;
      }
      widget.onEdited(edited);
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          sending = false;
          error = 'Could not save your edits. Undo or try again.';
        });
      }
    }
  }

  Widget _preview(ui.Image photo) => LayoutBuilder(
    builder: (context, box) {
      final size = applyBoxFit(
        BoxFit.contain,
        frame.size,
        box.biggest,
      ).destination;
      if (size.isEmpty) return const SizedBox.shrink();
      final scale = frame.width / size.width;
      Offset point(Offset at) =>
          frame.topLeft +
          Offset(
                at.dx.clamp(0.0, size.width).toDouble(),
                at.dy.clamp(0.0, size.height).toDouble(),
              ) *
              scale;
      final active = (drawing || cropping) && !sending;
      return Center(
        child: GestureDetector(
          key: const ValueKey('chat-photo-surface'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: !active
              ? null
              : (event) => setState(() {
                  start = point(event.localPosition);
                  if (drawing) {
                    changes.add((frame: frame, count: strokes.length));
                    strokes.add((
                      points: [start!],
                      color: ink,
                      width: 4 * scale,
                    ));
                  }
                }),
          onPanUpdate: !active
              ? null
              : (event) => setState(() {
                  final next = point(event.localPosition);
                  if (drawing) {
                    strokes.last.points.add(next);
                  } else {
                    selection = Rect.fromPoints(start!, next);
                  }
                }),
          onPanEnd: !active
              ? null
              : (_) => setState(() {
                  final crop = selection;
                  if (crop != null && crop.shortestSide >= 24 * scale) {
                    changes.add((frame: frame, count: strokes.length));
                    frame = crop;
                    cropping = false;
                  }
                  selection = null;
                  start = null;
                }),
          onPanCancel: !active
              ? null
              : () => setState(() {
                  start = null;
                  selection = null;
                }),
          child: CustomPaint(
            size: size,
            painter: _PhotoPainter(photo, frame, strokes, selection),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final photo = image;
    final canEdit = photo != null && !animated && !sending && start == null;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: Colors.black,
                child: SizedBox.expand(
                  child: photo != null
                      ? _preview(photo)
                      : error == null
                      ? const Center(child: AzTurning(size: 28))
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            if (error != null || cropping || drawing)
              Text(
                error ??
                    (cropping
                        ? 'Drag across the part to keep'
                        : 'Draw on the photo'),
                textAlign: TextAlign.center,
              ),
            if (!animated)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    IconButton(
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      tooltip: 'Crop photo',
                      isSelected: cropping,
                      icon: const Icon(HugeIconsStroke.crop),
                      onPressed: !canEdit
                          ? null
                          : () => setState(() {
                              drawing = false;
                              cropping = !cropping;
                            }),
                    ),
                    IconButton(
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      tooltip: 'Draw on photo',
                      isSelected: drawing,
                      icon: const Icon(HugeIconsStroke.paintBrush01),
                      onPressed: !canEdit
                          ? null
                          : () => setState(() {
                              cropping = false;
                              drawing = !drawing;
                            }),
                    ),
                    IconButton(
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      tooltip: 'Undo edit',
                      icon: const Icon(HugeIconsStroke.undo),
                      onPressed: !canEdit || changes.isEmpty ? null : _undo,
                    ),
                    if (drawing)
                      for (final color in const {
                        'White': Colors.white,
                        'Red': Colors.redAccent,
                        'Black': Colors.black,
                      }.entries)
                        IconButton(
                          tooltip: '${color.key} ink',
                          isSelected: ink == color.value,
                          icon: Icon(
                            HugeIconsStroke.pencilEdit01,
                            color: color.value,
                          ),
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(48),
                            backgroundColor: Colors.grey.shade600,
                          ),
                          onPressed: !canEdit
                              ? null
                              : () => setState(() => ink = color.value),
                        ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: sending
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: photo == null || sending || start != null
                        ? null
                        : _send,
                    child: const Text('Send photo'),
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

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.photo, this.frame, this.strokes, this.selection);

  final ui.Image photo;
  final Rect frame;
  final List<_Stroke> strokes;
  final Rect? selection;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / frame.width, size.height / frame.height);
    canvas.translate(-frame.left, -frame.top);
    canvas.drawImage(
      photo,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.medium,
    );
    for (final stroke in strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round;
      canvas.drawPoints(
        stroke.points.length == 1 ? ui.PointMode.points : ui.PointMode.polygon,
        stroke.points,
        paint,
      );
    }
    if (selection case final box?) {
      final outside = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(frame)
        ..addRect(box);
      canvas.drawPath(outside, Paint()..color = Colors.black54);
      canvas.drawRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white
          ..strokeWidth = 2 * frame.width / size.width,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter oldDelegate) => true;
}

Future<Uint8List> _render(
  ui.Image image,
  Rect frame,
  List<_Stroke> strokes,
) async {
  final recorder = ui.PictureRecorder();
  final scale = math.min(1.0, 1500 / frame.longestSide);
  final width = math.max(1, (frame.width * scale).round());
  final height = math.max(1, (frame.height * scale).round());
  _PhotoPainter(
    image,
    frame,
    strokes,
    null,
  ).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
  final picture = recorder.endRecording();
  try {
    final rendered = await picture.toImage(width, height);
    try {
      final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException();
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      rendered.dispose();
    }
  } finally {
    picture.dispose();
  }
}
