// A long Home heading message steps down to fit one line instead of ending in
// "...". The size is chosen from the whole message, never the characters shown
// so far, so it cannot change while the message types.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/home/az_typewriter_heading.dart';

const _style = TextStyle(fontSize: 22, fontWeight: FontWeight.w800);

void main() {
  // The tests run in the test font, where every glyph is as wide as it is
  // tall, so the width is chosen to make the message overflow by a little
  // (about 810 wide at 22) without needing the floor.
  const width = 700.0;

  test('a message that fits keeps the heading size', () {
    expect(
      fittedHeadingFontSize(
        text: 'Send money.',
        style: _style,
        maxWidth: width,
      ),
      22,
    );
  });

  test('a long message steps down in proportion to fit', () {
    const text = 'Waiting on your mobile-money approval';
    final size = fittedHeadingFontSize(
      text: text,
      style: _style,
      maxWidth: width,
    );
    expect(size, lessThan(22));
    expect(size, greaterThanOrEqualTo(kHeadingMinFontSize));
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: _style.copyWith(fontSize: size),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    expect(painter.width, lessThanOrEqualTo(width + 0.5));
    painter.dispose();
  });

  test('it never goes below the readable floor', () {
    final size = fittedHeadingFontSize(
      text: 'A very long message that no reasonable size could ever fit here',
      style: _style,
      maxWidth: 284,
    );
    expect(size, kHeadingMinFontSize);
  });

  test('empty text and an unusable width leave the size alone', () {
    expect(fittedHeadingFontSize(text: '', style: _style, maxWidth: width), 22);
    expect(
      fittedHeadingFontSize(text: 'Hello', style: _style, maxWidth: 0),
      22,
    );
  });
}
