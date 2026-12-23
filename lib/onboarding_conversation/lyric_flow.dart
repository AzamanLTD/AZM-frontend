// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE LYRIC FLOW
//
// Lines of text that arrive one at a time, like lyrics. Full: each word fades
// in and rises 6 px (38 ms apart, a line never takes more than 1.2 s). Lite:
// the whole line fades in over 120 ms. Still (and reduced motion): the line is
// simply there. Tapping the thread finishes the lines that are still arriving.
//
// A screen reader gets one node per line with the full text, never a word at a
// time; the per-word animation is purely visual.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/visual/az_tier.dart';

/// Tell every arriving line to finish now (a tap on the thread).
class LyricSkip extends ChangeNotifier {
  void finishAll() => notifyListeners();
}

class LyricLine extends StatefulWidget {
  const LyricLine({
    super.key,
    required this.text,
    required this.style,
    required this.tier,
    required this.skip,
    this.arrivalIndex = 0,
    this.dimmed = false,
    this.leading,
    this.animate = true,
  });

  final String text;
  final TextStyle style;
  final AzTier tier;
  final LyricSkip skip;

  /// Position among the lines that arrived together; later lines wait a beat.
  final int arrivalIndex;

  /// An earlier line: 45% ink, a little smaller, drifting up.
  final bool dimmed;

  /// An icon or other widget drawn before the text.
  final Widget? leading;

  /// False for a line that is already part of the history.
  final bool animate;

  @override
  State<LyricLine> createState() => _LyricLineState();
}

class _LyricLineState extends State<LyricLine>
    with SingleTickerProviderStateMixin {
  static const _wordGap = 38; // ms between words
  static const _wordDur = 160; // ms for one word to land
  static const _lineGap = 320; // ms between lines of one step
  static const _lineCap = 1200;

  late final AnimationController _c;
  late final List<String> _words = widget.text
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  int get _delayMs => widget.tier == AzTier.full
      ? widget.arrivalIndex * _lineGap
      : (widget.tier == AzTier.lite ? widget.arrivalIndex * 80 : 0);

  int get _spanMs {
    switch (widget.tier) {
      case AzTier.full:
        final raw = (_words.length - 1).clamp(0, 1 << 20) * _wordGap + _wordDur;
        return raw > _lineCap ? _lineCap : raw;
      case AzTier.lite:
        return 120;
      case AzTier.still:
        return 0;
    }
  }

  @override
  void initState() {
    super.initState();
    final total = _delayMs + _spanMs;
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total == 0 ? 1 : total),
    );
    if (!widget.animate || widget.tier == AzTier.still) {
      _c.value = 1;
    } else {
      _c.forward();
      widget.skip.addListener(_finish);
    }
  }

  void _finish() {
    if (_c.value < 1) _c.value = 1;
  }

  @override
  void dispose() {
    widget.skip.removeListener(_finish);
    _c.dispose();
    super.dispose();
  }

  /// 0 to 1 for the word at [i].
  double _wordProgress(int i) {
    final totalMs = _delayMs + _spanMs;
    if (totalMs == 0) return 1;
    final nowMs = _c.value * totalMs;
    if (widget.tier == AzTier.lite) {
      return ((nowMs - _delayMs) / _spanMs).clamp(0.0, 1.0);
    }
    // Full: words share the capped span.
    final gap = _words.length <= 1
        ? 0.0
        : ((_spanMs - _wordDur) / (_words.length - 1)).clamp(0.0, 1e9);
    final start = _delayMs + i * gap;
    return ((nowMs - start) / _wordDur).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final dur = widget.tier == AzTier.still
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final textRow = AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        if (widget.tier == AzTier.full && _c.value < 1) {
          // Keep word spacing and line breaks identical to the final text.
          // A dim preview gives the next words a place before the voice catches up.
          final ink =
              widget.style.color ??
              DefaultTextStyle.of(context).style.color ??
              Colors.black;
          var index = 0;
          return Text.rich(
            TextSpan(
              style: widget.style,
              children: [
                for (final chunk in RegExp(r'\S+|\s+').allMatches(widget.text))
                  if (chunk[0]!.trim().isEmpty)
                    TextSpan(text: chunk[0])
                  else
                    TextSpan(
                      text: chunk[0],
                      style: TextStyle(
                        color: ink.withValues(
                          alpha: ink.a * (.25 + .75 * _wordProgress(index++)),
                        ),
                      ),
                    ),
              ],
            ),
          );
        }
        return Opacity(
          opacity: widget.tier == AzTier.lite ? _wordProgress(0) : 1,
          child: Text(widget.text, style: widget.style),
        );
      },
    );

    return Semantics(
      container: true,
      label: widget.text,
      excludeSemantics: true,
      child: AnimatedOpacity(
        opacity: widget.dimmed && !MediaQuery.highContrastOf(context)
            ? 0.58
            : 1,
        duration: dur,
        child: AnimatedScale(
          scale: widget.dimmed ? 0.96 : 1,
          alignment: Alignment.centerLeft,
          duration: dur,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 12),
                ],
                Expanded(child: textRow),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
