/// A line of a found message with the searched words standing out.
library;

import 'package:flutter/material.dart';

import 'package:azaman/providers/found_messages_provider.dart';

class FoundTextLine extends StatelessWidget {
  const FoundTextLine({
    super.key,
    required this.found,
    required this.words,
    required this.ink,
    required this.strongInk,
    this.before = '',
    this.maxLines = 2,
  });

  final FoundText found;
  final String words;
  final Color ink;
  final Color strongInk;

  /// Who wrote it, where that is not said elsewhere.
  final String before;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final line = found.around(words);
    final low = line.toLowerCase();
    final look = words.trim().toLowerCase();
    final parts = <TextSpan>[if (before.isNotEmpty) TextSpan(text: before)];
    var from = 0;
    // Lower-casing can change the length of a few letters; then the line is
    // shown plain instead of marking the wrong part.
    if (look.isNotEmpty && low.length == line.length) {
      for (var at = low.indexOf(look); at >= 0; at = low.indexOf(look, from)) {
        parts
          ..add(TextSpan(text: line.substring(from, at)))
          ..add(
            TextSpan(
              text: line.substring(at, at + look.length),
              style: TextStyle(color: strongInk, fontWeight: FontWeight.w700),
            ),
          );
        from = at + look.length;
      }
    }
    parts.add(TextSpan(text: line.substring(from)));
    return Text.rich(
      TextSpan(children: parts),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: ink, fontSize: 13.5, height: 1.3),
    );
  }
}
