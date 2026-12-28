import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/widgets/photo_frame.dart';

void main() {
  testWidgets(
    'the actual exported banner preserves a dragged crop and rotation',
    (tester) async {
      await tester.runAsync(() async {
        final source = ui.PictureRecorder();
        final canvas = ui.Canvas(source);
        canvas.drawPaint(ui.Paint()..color = const ui.Color(0xffff0000));
        canvas.drawRect(
          const ui.Rect.fromLTWH(0, 50, 100, 50),
          ui.Paint()..color = const ui.Color(0xff0000ff),
        );
        final image = await source.endRecording().toImage(100, 100);
        for (final turn in [0, 2]) {
          final rec = ui.PictureRecorder();
          FramePainter(
            image,
            2.5,
            turn,
            1,
            const ui.Offset(0, -10),
          ).paint(ui.Canvas(rec), const ui.Size(100, 40));
          final output = await rec.endRecording().toImage(100, 40);
          final data = await output.toByteData();
          expect(
            data!.getUint32(4 * 2050),
            turn == 0 ? 0x0000ffff : 0xff0000ff,
          );
          output.dispose();
        }
        image.dispose();
      });
    },
  );

  testWidgets('drag bounds keep the whole crop covered at all quarter turns', (
    tester,
  ) async {
    final image = await tester.runAsync(() async {
      final r = ui.PictureRecorder();
      ui.Canvas(r).drawPaint(ui.Paint());
      return r.endRecording().toImage(360, 820);
    });
    for (final ratio in [1.0, 2.5, 4 / 3]) {
      for (int turn = 0; turn < 4; turn++) {
        for (final zoom in [1.0, 4.0]) {
          final p = FramePainter(
            image!,
            ratio,
            turn,
            zoom,
            const ui.Offset(20, -10),
          );
          expect(
            p.w * p.scale / 2 - p.position.dx.abs(),
            greaterThanOrEqualTo(.5 - 1e-8),
          );
          expect(
            p.h * p.scale / 2 - p.position.dy.abs(),
            greaterThanOrEqualTo(.5 / ratio - 1e-8),
          );
        }
      }
    }
    image!.dispose();
  });
}
