// lib/business_news/news_step.dart
// =============================================================================
// Writing news, in two steps: what is new, then how it looks on a phone and
// who gets it. It goes out once and cannot be taken back, and the page says so
// before the last tap.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_news/news_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class WriteNewsStep extends ConsumerStatefulWidget {
  const WriteNewsStep({
    super.key,
    required this.businessId,
    required this.desk,
    required this.name,
  });

  final String businessId;
  final String name;
  final NewsDesk desk;

  @override
  ConsumerState<WriteNewsStep> createState() => _WriteNewsStepState();
}

class _WriteNewsStepState extends ConsumerState<WriteNewsStep> with SavesOnce {
  final _words = TextEditingController();
  final _title = TextEditingController();
  bool _look = false;
  int? _to;

  String get _said => _words.text.trim();
  String get _head => _title.text.trim();

  @override
  void dispose() {
    _words.dispose();
    _title.dispose();
    super.dispose();
  }

  void _back() => setState(() {
    _look = false;
    error = null;
  });

  Future<void> _send() => save(
    () async => _to = await ref
        .read(newsApiProvider(widget.businessId))
        .send(_said, _head),
    after: () => ref.invalidate(newsDeskProvider(widget.businessId)),
    words: () => _to == null ? 'It is out.' : 'Sent to ${people(_to!)}.',
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_look && !busy,
    onPopInvokedWithResult: (went, _) {
      if (!went && _look && !busy) _back();
    },
    child: SettingsPage(
      title: 'Write news',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _look ? _second(tone, look) : _first(tone, look),
      ),
    ),
  );

  List<Widget> _first(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'What is new?',
      look: look,
      under: 'Something people would want to know today.',
    ),
    StepField(
      key: const ValueKey('news-words'),
      tone: tone,
      look: look,
      controller: _words,
      label: 'Your news',
      lines: 8,
      only: [LengthLimitingTextInputFormatter(kNewsWords)],
      onChanged: () => setState(() {}),
    ),
    StepButtons(
      nextKey: const ValueKey('news-next'),
      look: look,
      label: 'See how it looks',
      onNext: _said.isEmpty ? null : () => setState(() => _look = true),
    ),
  ];

  List<Widget> _second(AzTwoTone tone, SettingsLook look) {
    final wanted = widget.desk.wanted ?? widget.desk.followers;
    return [
      StepQuestion(
        'Send it?',
        look: look,
        under: [
          if (wanted != null) 'It goes to ${people(wanted)} now.',
          'You cannot take it back.',
        ].join(' '),
        error: error,
        errorKey: const ValueKey('news-error'),
      ),
      MergeSemantics(
        child: DecoratedBox(
          key: const ValueKey('news-preview'),
          decoration: ShapeDecoration(
            color: tone.lowerCard,
            shape: settingsShape(24),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // The server puts the shop's own name in front, so nobody
                  // can write as somebody else.
                  _head.isEmpty
                      ? 'News from ${widget.name}'
                      : '${widget.name}: $_head',
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _said,
                  style: TextStyle(color: look.ink, fontSize: 15, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      StepField(
        key: const ValueKey('news-title'),
        tone: tone,
        look: look,
        controller: _title,
        label: 'A headline, if you want one',
        only: [LengthLimitingTextInputFormatter(kNewsTitle)],
        onChanged: () => setState(() => error = null),
      ),
      StepButtons(
        nextKey: const ValueKey('news-send'),
        look: look,
        label: 'Send it now',
        busy: busy,
        onBack: _back,
        onNext: _send,
      ),
    ];
  }
}
