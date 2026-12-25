// lib/business_reviews/review_steps.dart
// =============================================================================
// Answering a review, and telling Azaman that one should not be there. Each is
// one question; everybody reads the answer.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_reviews/reviews_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';

const _kind = ['Thank you!', 'Thank you. See you again soon.'];
const _sorry = [
  'We are sorry. We will do better.',
  'We are sorry. Please write to us, so we can put it right.',
];

/// Leaves with the answer the server took.
class AnswerReviewStep extends ConsumerStatefulWidget {
  const AnswerReviewStep({
    super.key,
    required this.businessId,
    required this.review,
  });

  final String businessId;
  final CustomerReview review;

  @override
  ConsumerState<AnswerReviewStep> createState() => _AnswerReviewStepState();
}

class _AnswerReviewStepState extends ConsumerState<AnswerReviewStep> {
  late final _words = TextEditingController(text: widget.review.answer);
  bool _busy = false;
  String? _error;

  String get _said => _words.text.trim();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    final words = _said;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(reviewsApiProvider(widget.businessId))
          .answer(widget.review.id, words);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    say(context, 'Your answer is under the review.');
    Navigator.of(context).pop(words);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    return SettingsPage(
      title: 'Your answer',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'What do you say to ${r.from ?? 'this customer'}?',
            look: look,
            under: [
              if (r.words != null) '“${r.words}”',
              'Everybody can read your answer.',
            ].join('\n\n'),
            error: _error,
            errorKey: const ValueKey('review-error'),
          ),
          StepChips(
            tone: tone,
            all: r.stars >= 4 ? _kind : _sorry,
            keyName: 'review-say',
            chosen: (w) => _said == w,
            onTap: (w) => setState(() {
              _words.text = w;
              _error = null;
            }),
          ),
          const SizedBox(height: 12),
          StepField(
            key: const ValueKey('review-words'),
            tone: tone,
            look: look,
            controller: _words,
            label: 'Or say it yourself',
            lines: 6,
            only: [LengthLimitingTextInputFormatter(1000)],
            onChanged: () => setState(() => _error = null),
          ),
          StepButtons(
            nextKey: const ValueKey('review-send'),
            look: look,
            label: 'Put it under the review',
            busy: _busy,
            onNext: _said.isEmpty || _said == r.answer ? null : _send,
          ),
        ],
      ),
    );
  }
}

const _whys = [
  'They never bought here',
  'Insults or threats',
  'It is not about us',
  'It shows somebody’s private details',
];

class ReportReviewStep extends ConsumerStatefulWidget {
  const ReportReviewStep({
    super.key,
    required this.businessId,
    required this.review,
  });

  final String businessId;
  final CustomerReview review;

  @override
  ConsumerState<ReportReviewStep> createState() => _ReportReviewStepState();
}

class _ReportReviewStepState extends ConsumerState<ReportReviewStep>
    with SavesOnce {
  final _why = TextEditingController();

  String get _said => _why.text.trim();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Report the review',
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'What is wrong with it?',
          look: look,
          under:
              'Azaman reads the review. It stays where it is until they '
              'decide.',
          error: error,
          errorKey: const ValueKey('review-error'),
        ),
        StepChips(
          tone: tone,
          all: _whys,
          keyName: 'review-why',
          chosen: (w) => _said == w,
          onTap: (w) => setState(() {
            _why.text = w;
            error = null;
          }),
        ),
        const SizedBox(height: 12),
        StepField(
          key: const ValueKey('review-reason'),
          tone: tone,
          look: look,
          controller: _why,
          label: 'Or say it yourself',
          lines: 4,
          only: [LengthLimitingTextInputFormatter(300)],
          onChanged: () => setState(() => error = null),
        ),
        StepButtons(
          nextKey: const ValueKey('review-report-send'),
          look: look,
          label: 'Send it to Azaman',
          busy: busy,
          onNext: _said.isEmpty
              ? null
              : () => save(
                  () => ref
                      .read(reviewsApiProvider(widget.businessId))
                      .report(widget.review.id, _said),
                  done: 'Azaman has your report.',
                ),
        ),
      ],
    ),
  );
}
