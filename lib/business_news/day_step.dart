// lib/business_news/day_step.dart
// =============================================================================
// Showing a picture for a day, one question at a time: which picture, what it
// says, then how people see it. Nothing is up before the server says so.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_news/day_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Ask { picture, words, look }

class ShowDayStep extends ConsumerStatefulWidget {
  const ShowDayStep({
    super.key,
    required this.businessId,
    required this.name,
    this.choosePicture,
  });

  final String businessId;
  final String name;
  final PicturePicker? choosePicture;

  @override
  ConsumerState<ShowDayStep> createState() => _ShowDayStepState();
}

class _ShowDayStepState extends ConsumerState<ShowDayStep> with SavesOnce {
  final _title = TextEditingController();
  final _words = TextEditingController();
  _Ask _ask = _Ask.picture;
  File? _file;

  /// Where the picture went. Kept for a second try, so that it is sent once
  /// and the server knows the second try for the first.
  String? _address;

  String get _head => _title.text.trim();
  String get _said => _words.text.trim();

  @override
  void dispose() {
    _title.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    try {
      final file = await (widget.choosePicture ?? pickPicture)();
      if (file == null || !mounted) return;
      setState(() {
        _file = file;
        _address = null;
        error = null;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'We could not open your pictures.');
    }
  }

  void _back() => setState(() {
    _ask = _Ask.values[_ask.index - 1];
    error = null;
  });

  Future<void> _show() => save(
    () async {
      final api = ref.read(dayApiProvider(widget.businessId));
      final address = _address ??= await api.picture(_file!, folder: 'adverts');
      await api.show(title: _head, words: _said, picture: address);
    },
    after: () => ref.invalidate(dayPicturesProvider(widget.businessId)),
    done: 'It is up for 24 hours.',
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _ask == _Ask.picture && !busy,
    onPopInvokedWithResult: (went, _) {
      if (!went && !busy) _back();
    },
    child: SettingsPage(
      title: 'Picture for a day',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch (_ask) {
          _Ask.picture => _which(look),
          _Ask.words => _says(tone, look),
          _Ask.look => _seen(look),
        },
      ),
    ),
  );

  List<Widget> _which(SettingsLook look) => [
    StepQuestion(
      'Which picture?',
      look: look,
      under: 'It stands among the stories of the people who follow you.',
      error: error,
      errorKey: const ValueKey('day-error'),
    ),
    Center(
      child: Semantics(
        button: true,
        label: _file == null ? 'Choose a picture' : 'Choose another picture',
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey('day-choose'),
          customBorder: settingsShape(32),
          onTap: _choose,
          child: _file == null
              ? DecoratedBox(
                  decoration: ShapeDecoration(
                    color: look.iconTint,
                    shape: settingsShape(32),
                  ),
                  child: SizedBox(
                    width: 210,
                    height: 280,
                    child: Icon(
                      HugeIconsStroke.imageAdd01,
                      size: 44,
                      color: look.ink,
                    ),
                  ),
                )
              : _Seen(file: _file!, width: 210, height: 280),
        ),
      ),
    ),
    const SizedBox(height: 16),
    StepButtons(
      nextKey: const ValueKey('day-next'),
      look: look,
      label: _file == null ? 'Choose a picture' : 'Next',
      onNext: _file == null ? _choose : () => setState(() => _ask = _Ask.words),
    ),
  ];

  List<Widget> _says(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'What does it say?',
      look: look,
      under: 'Few words. People look at a story for some seconds.',
    ),
    StepField(
      key: const ValueKey('day-title'),
      tone: tone,
      look: look,
      controller: _title,
      label: 'Headline',
      autofocus: true,
      only: [LengthLimitingTextInputFormatter(kDayTitle)],
      onChanged: () => setState(() {}),
    ),
    const SizedBox(height: 10),
    StepField(
      key: const ValueKey('day-words'),
      tone: tone,
      look: look,
      controller: _words,
      label: 'One or two lines more',
      lines: 4,
      only: [LengthLimitingTextInputFormatter(kDayWords)],
      onChanged: () => setState(() {}),
    ),
    StepButtons(
      nextKey: const ValueKey('day-see'),
      look: look,
      label: 'See how it looks',
      onBack: _back,
      onNext: _head.isEmpty || _said.isEmpty
          ? null
          : () => setState(() => _ask = _Ask.look),
    ),
  ];

  List<Widget> _seen(SettingsLook look) => [
    StepQuestion(
      'Show it?',
      look: look,
      under: 'It goes by itself after 24 hours. You can take it down before.',
      error: error,
      errorKey: const ValueKey('day-error'),
    ),
    Center(
      child: MergeSemantics(
        child: _Seen(
          key: const ValueKey('day-preview'),
          file: _file!,
          width: 236,
          height: 380,
          name: widget.name,
          title: _head,
          words: _said,
        ),
      ),
    ),
    const SizedBox(height: 16),
    StepButtons(
      nextKey: const ValueKey('day-show'),
      look: look,
      label: 'Show it now',
      busy: busy,
      onBack: _back,
      onNext: _show,
    ),
  ];
}

/// The picture as a story shows it, with its words when there are some.
class _Seen extends StatelessWidget {
  const _Seen({
    super.key,
    required this.file,
    required this.width,
    required this.height,
    this.name,
    this.title,
    this.words,
  });

  final File file;
  final double width;
  final double height;
  final String? name;
  final String? title;
  final String? words;

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: ShapeBorderClipper(shape: settingsShape(32)),
    child: SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xff17181c)),
          Image.file(
            file,
            fit: BoxFit.cover,
            cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
            errorBuilder: (_, _, _) => const Icon(
              HugeIconsStroke.image01,
              color: Colors.white70,
              size: 40,
            ),
          ),
          if (title != null) ...[
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.25, 0.45, 1],
                  colors: [
                    Color(0x80000000),
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0xd9000000),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 14,
              child: Text(
                name!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Text(
                // As the server writes it under the story.
                '$title — $words',
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
