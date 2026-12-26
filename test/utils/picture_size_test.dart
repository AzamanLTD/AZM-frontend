import 'package:azaman/utils/picture_size.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const base = 'https://res.cloudinary.com/shop/image/upload';

  test('a Cloudinary picture is asked for at the width it needs', () {
    expect(
      sizedPictureUrl('$base/v17/azaman/products/p.jpg', 300),
      '$base/c_limit,f_auto,q_auto,w_320/v17/azaman/products/p.jpg',
    );
    // No version in the address.
    expect(
      sizedPictureUrl('$base/azaman/p.png', 96),
      '$base/c_limit,f_auto,q_auto,w_96/azaman/p.png',
    );
  });

  test('nearby widths share one copy, and the largest is capped', () {
    expect(pictureStep(97), 160);
    expect(pictureStep(155.5), 160);
    expect(pictureStep(161), 240);
    expect(pictureStep(9000), 2048);
  });

  test('every other address is left exactly as it came', () {
    for (final url in [
      'https://example.com/a/image/upload/v1/p.jpg',
      'https://res.cloudinary.com/shop/video/upload/v1/clip.mp4',
      'https://res.cloudinary.com/shop/raw/upload/v1/a.pdf',
      // Already sized, or signed.
      '$base/c_fill,w_400/v1/p.jpg',
      '$base/w_400/v1/p.jpg',
      '$base/s--abc123--/v1/p.jpg',
      // Moving and drawn pictures.
      '$base/v1/wave.gif',
      '$base/v1/logo.svg',
      'art:eat:3',
      '',
    ]) {
      expect(sizedPictureUrl(url, 300), url);
    }
    expect(sizedPictureUrl('$base/v1/p.jpg', 0), '$base/v1/p.jpg');
    expect(
      sizedPictureUrl('$base/v1/p.jpg', double.infinity),
      '$base/v1/p.jpg',
    );
  });

  test('a provider decodes at the width it asks for', () {
    final provider = sizedPictureProvider('$base/v1/p.jpg', 500) as ResizeImage;
    expect(provider.width, 500);
    expect(provider.height, isNull);
  });

  test('a video on the picture service has a first picture', () {
    const base = 'https://res.cloudinary.com/azm/video/upload/';
    expect(
      videoStillUrl('${base}v12/chat/video/a.b.mp4'),
      '${base}so_0,c_limit,q_auto,w_800/v12/chat/video/a.b.jpg',
    );
    expect(
      videoStillUrl('${base}chat/a.mov', less: true),
      '${base}so_0,c_limit,q_auto:eco,w_320/chat/a.jpg',
    );
    expect(videoStillUrl('${base}s--abc--/v1/a.mp4'), isNull);
    expect(videoStillUrl('https://media.example.com/a.mp4'), isNull);
  });
}
