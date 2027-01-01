import 'package:flutter/material.dart';

/// Presentation only. Link ranges, copy, reactions and storage use the source.
final _picture = RegExp(
  r'\p{Extended_Pictographic}|\p{Emoji_Presentation}|\u20E3',
  unicode: true,
);
final _eligible = RegExp(
  r'\p{Emoji_Presentation}|\uFE0F|\u20E3|\u2764',
  unicode: true,
);

bool _colour(String cluster) =>
    !cluster.contains('\uFE0E') &&
    _picture.hasMatch(cluster) &&
    _eligible.hasMatch(cluster);

double? standaloneEmojiSize(String source) {
  var count = 0;
  for (final cluster in source.trim().characters) {
    if (cluster == ' ') continue;
    if (++count > 3 || !_colour(cluster)) return null;
  }
  return switch (count) {
    1 => 54,
    2 => 44,
    3 => 36,
    _ => null,
  };
}

/// Shared by single-glyph controls and mixed text in stories and chats.
const nativeEmojiStyle = TextStyle(
  fontFamily: 'Apple Color Emoji',
  fontFamilyFallback: ['Noto Color Emoji', 'Segoe UI Emoji'],
  fontWeight: FontWeight.normal,
);

/// Keep the plain Text path for ordinary prose. Segment only grapheme clusters,
/// never the individual parts of a joined family, flag, or skin tone.
TextSpan chatGlyphs(String source) {
  if (!_picture.hasMatch(source)) return TextSpan(text: source);
  final spans = <InlineSpan>[];
  var start = 0;
  var offset = 0;
  for (final cluster in source.characters) {
    if (_colour(cluster)) {
      if (offset > start) {
        spans.add(TextSpan(text: source.substring(start, offset)));
      }
      spans.add(
        TextSpan(
          text: cluster == '❤' ? '❤️' : cluster,
          style: nativeEmojiStyle,
        ),
      );
      start = offset + cluster.length;
    }
    offset += cluster.length;
  }
  if (spans.isEmpty) return TextSpan(text: source);
  if (start < source.length) spans.add(TextSpan(text: source.substring(start)));
  return TextSpan(children: spans);
}

/// Keep plain names as plain Text so copy and semantics stay unchanged.
Text personLabel(
  String name, {
  Key? key,
  required TextStyle style,
  int? maxLines,
  TextOverflow? overflow,
}) {
  final span = chatGlyphs(name);
  if (span.children == null) {
    return Text(
      name,
      key: key,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
  return Text.rich(
    span,
    key: key,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    semanticsLabel: name,
  );
}

/// Unlike static labels, editable text must preserve the exact UTF-16 offsets
/// reported by the keyboard. Never add presentation selectors while editing.
class PersonNameController extends TextEditingController {
  PersonNameController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!_picture.hasMatch(text) ||
        (withComposing &&
            value.isComposingRangeValid &&
            !value.composing.isCollapsed)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return TextSpan(
      style: style,
      children: [
        for (final cluster in text.characters)
          TextSpan(
            text: cluster,
            style: _colour(cluster) ? nativeEmojiStyle : null,
          ),
      ],
    );
  }
}
