// A product shared to a personal story carries its reference as a canonical
// azaman.me product link in the caption. The viewer reads that link to show an
// "open product" action and shows the author's words with the link removed —
// never a raw URL, and never an arbitrary (non-azaman) link.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/story_model.dart';

StoryItem _item(String? caption) => StoryItem(
  id: 's1',
  mediaUrl: 'https://cdn.azaman.me/p/one.jpg',
  mediaType: 'IMAGE',
  caption: caption,
  durationSeconds: 5,
  boosted: false,
  seen: false,
  createdAt: DateTime(2026, 12, 21),
);

const _link = 'https://azaman.me/business/BIZ-SHOP01?product=p1';

void main() {
  group('StoryProductLink', () {
    test(
      'a bare product link becomes the open-product route, no caption text',
      () {
        final item = _item(_link);
        expect(item.productRoute, '/business/BIZ-SHOP01?product=p1');
        expect(item.captionText, isNull);
      },
    );

    test(
      'a note above the link is kept; the link is taken out of the text',
      () {
        final item = _item('Fresh drop\n$_link');
        expect(item.productRoute, '/business/BIZ-SHOP01?product=p1');
        expect(item.captionText, 'Fresh drop');
      },
    );

    test(
      'the final listing appended by the store wins over a link in the note',
      () {
        final item = _item(
          'Also https://azaman.me/business/BIZ-SHOP02?product=p2\n$_link',
        );
        expect(item.productRoute, '/business/BIZ-SHOP01?product=p1');
      },
    );
    test('an ordinary caption has no product route and shows as-is', () {
      final item = _item('Just a normal story');
      expect(item.productRoute, isNull);
      expect(item.captionText, 'Just a normal story');
    });

    test('an empty or absent caption yields nothing', () {
      expect(_item(null).productRoute, isNull);
      expect(_item(null).captionText, isNull);
      expect(_item('').productRoute, isNull);
      expect(_item('').captionText, isNull);
    });

    test('a non-azaman link is never treated as a product link', () {
      final item = _item(
        'See https://evil.example.com/business/BIZ-X?product=p1',
      );
      expect(item.productRoute, isNull);
      expect(
        item.captionText,
        'See https://evil.example.com/business/BIZ-X?product=p1',
      );
    });

    test('a store link without a product is not an open-product route', () {
      final item = _item('https://azaman.me/business/BIZ-SHOP01');
      expect(item.productRoute, isNull);
    });
  });
}
