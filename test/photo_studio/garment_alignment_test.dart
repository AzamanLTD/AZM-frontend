import 'dart:typed_data';
import 'dart:ui';
import 'package:azaman/photo_studio/garment_alignment.dart';
import 'package:azaman/photo_studio/studio_models.dart';
import 'package:azaman/photo_studio/studio_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Image> shirt(double angle) async {
  final rec = PictureRecorder();
  final canvas = Canvas(rec)
    ..translate(160, 160)
    ..rotate(angle);
  final outline = Path()
    ..moveTo(-34, -110)
    ..quadraticBezierTo(0, -72, 34, -110)
    ..lineTo(79, -96)
    ..lineTo(120, -38)
    ..lineTo(84, -10)
    ..lineTo(62, -38)
    ..lineTo(62, 110)
    ..lineTo(-62, 110)
    ..lineTo(-62, -38)
    ..lineTo(-84, -10)
    ..lineTo(-120, -38)
    ..lineTo(-79, -96)
    ..close();
  canvas.drawPath(outline, Paint()..color = const Color(0xff994426));
  canvas.drawRect(
    const Rect.fromLTWH(16, -51, 32, 34),
    Paint()..color = const Color(0xffedaa72),
  );
  final picture = rec.endRecording();
  final image = await picture.toImage(320, 320);
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final angle in [-.19, 0.0, .24]) {
    test(
      'aligns a shirt tilted by $angle without stretching its pocket',
      () async {
        final image = await shirt(angle);
        addTearDown(image.dispose);
        const doc = StudioDocument();
        final bounds = await measureSubject(image, image, doc);
        final scene = StudioScene(
          photo: image,
          mask: image,
          subjectBounds: bounds.bounds,
          doc: doc,
        );
        final result = await alignShirt(scene);
        expect(result, isNotNull);
        expect(result!.rotation, closeTo(-angle, .018));
        expect(result.scale, inInclusiveRange(.6, 1.01));
        expect(result.offset, Offset.zero);
        expect(await alignShirt(scene.copyWith(cover: true)), isNull);
      },
    );
  }
  test('refuses clipped, split and empty masks', () {
    final pixels = Uint8List(100 * 100 * 4);
    expect(shirtAngle(pixels, 100, 100), isNull);
    for (var y = 10; y < 90; y++) {
      for (var x = 0; x < 70; x++) {
        pixels[(100 * y + x) * 4 + 3] = 255;
      }
    }
    expect(shirtAngle(pixels, 100, 100), isNull);
    for (var y = 10; y < 90; y++) {
      for (var x = 0; x < 70; x++) {
        if (x < 5 || (x > 20 && x < 45)) pixels[(100 * y + x) * 4 + 3] = 0;
      }
    }
    expect(shirtAngle(pixels, 100, 100), isNull);
  });
}
