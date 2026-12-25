// lib/business_reviews/reviews_screen.dart
// =============================================================================
// REVIEWS OF ONE BUSINESS: what customers said, their pictures and what the
// business answered. Those nobody answered stand first. A tap on a number of
// stars shows only those.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_place/place_data.dart' show dayWords;
import 'package:azaman/business_reviews/review_steps.dart';
import 'package:azaman/business_reviews/reviews_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/review_parts.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ReviewsScreen extends ConsumerStatefulWidget {
  const ReviewsScreen({super.key, required this.businessId, this.reviewId});

  final String businessId;

  /// The review a notice is about: it stands first.
  final String? reviewId;

  @override
  ConsumerState<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends ConsumerState<ReviewsScreen> {
  int? _stars;

  String get _id => widget.businessId;
  (String, int?) get _key => (_id, _stars);

  Future<void> _refresh() async {
    ref.invalidate(reviewsProvider(_key));
    ref.invalidate(reviewCountsProvider(_id));
    ref.invalidate(handsProvider(_id));
    try {
      await ref.read(reviewsProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _answer(CustomerReview r) async {
    final words = await pushWithVerticalTransition<String>(
      context,
      AnswerReviewStep(businessId: _id, review: r),
    );
    if (words != null && mounted) {
      ref.read(reviewsProvider(_key).notifier).answered(r.id, words);
    }
  }

  void _report(CustomerReview r) => pushWithVerticalTransition<bool>(
    context,
    ReportReviewStep(businessId: _id, review: r),
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(handsProvider(_id));
    final hands = access.valueOrNull;
    if (hands != null && !maySeeReviews(hands)) {
      return SettingsPage(
        title: 'Reviews',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsNote(
            'You do not look after the reviews here. Ask the owner.',
            look: look,
          ),
        ),
      );
    }
    final read = ref.watch(reviewsProvider(_key));
    final counts = ref.watch(reviewCountsProvider(_id)).valueOrNull;
    final may = mayAnswerReviews(hands);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) {
          ref.read(reviewsProvider(_key).notifier).more();
        }
        return false;
      },
      child: SettingsPage(
        title: 'Reviews',
        scrollKey: const PageStorageKey('business-reviews'),
        onRefresh: _refresh,
        upper: counts?.average == null
            ? null
            : (context, tone, look) => _Average(tone: tone, counts: counts!),
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            if (counts != null && counts.all > 0) ...[
              _chips(tone, look, counts),
              const SizedBox(height: 14),
            ],
            ...read.when(
              skipLoadingOnRefresh: true,
              skipError: true,
              loading: () => const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: AzTurning(size: 26)),
                ),
              ],
              error: (e, _) => [
                SettingsProblem(
                  tone: tone,
                  text: plainError(e),
                  onRetry: _refresh,
                ),
              ],
              data: (list) => _rows(tone, look, list, may),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _chips(AzTwoTone tone, SettingsLook look, ReviewCounts counts) {
    final all = <(int?, String, String)>[
      (null, 'All ${counts.all}', 'All ${counts.all} reviews'),
      for (var s = 5; s >= 1; s--)
        if ((counts.by[s] ?? 0) > 0 || _stars == s)
          (
            s,
            '$s ${s == 1 ? 'star' : 'stars'} · ${counts.by[s] ?? 0}',
            '$s ${s == 1 ? 'star' : 'stars'}, ${counts.by[s] ?? 0} reviews',
          ),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (stars, label, spoken) in all)
          Semantics(
            button: true,
            selected: stars == _stars,
            label: spoken,
            excludeSemantics: true,
            onTap: () => _show(stars),
            child: Material(
              color: stars == _stars ? look.solid : tone.lowerCard,
              shape: settingsShape(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('reviews-chip-${stars ?? 'all'}'),
                onTap: () => _show(stars),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: stars == _stars ? look.onSolid : look.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _show(int? stars) {
    if (stars == _stars) return;
    AzamanHaptics.selection();
    setState(() => _stars = stars);
  }

  List<Widget> _rows(
    AzTwoTone tone,
    SettingsLook look,
    ReviewsList list,
    bool may,
  ) {
    if (list.reviews.isEmpty) {
      return [
        SettingsNote(
          _stars == null
              ? 'No reviews yet. When a customer writes one, you read it here '
                    'and answer it.'
              : 'Nobody gave $_stars ${_stars == 1 ? 'star' : 'stars'} yet.',
          look: look,
        ),
      ];
    }
    final asked = [
      for (final r in list.reviews)
        if (r.id == widget.reviewId) r,
    ];
    final waiting = [
      for (final r in list.reviews)
        if (r.answer == null && r.id != widget.reviewId) r,
    ];
    final answered = [
      for (final r in list.reviews)
        if (r.answer != null && r.id != widget.reviewId) r,
    ];
    Widget card(CustomerReview r) => _ReviewCard(
      key: ValueKey('review-${r.id}'),
      tone: tone,
      look: look,
      review: r,
      onAnswer: may ? () => _answer(r) : null,
      onReport: may ? () => _report(r) : null,
    );
    return [
      ...asked.map(card),
      if (waiting.isNotEmpty) ...[
        SettingsGroupTitle('Not answered yet', look: look),
        ...waiting.map(card),
      ],
      if (answered.isNotEmpty) ...[
        SettingsGroupTitle('Answered', look: look),
        ...answered.map(card),
      ],
      if (list.moreFailed)
        SettingsButton(
          key: const ValueKey('reviews-more-again'),
          look: look,
          label: 'The rest did not come. Try again',
          onTap: () => ref.read(reviewsProvider(_key).notifier).more(),
        )
      else if (list.next != null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: AzTurning(size: 22)),
        ),
    ];
  }
}

class _Average extends StatelessWidget {
  const _Average({required this.tone, required this.counts});

  final AzTwoTone tone;
  final ReviewCounts counts;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          counts.average!,
          key: const ValueKey('reviews-average'),
          semanticsLabel: '${counts.average} of 5',
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        ExcludeSemantics(
          child: ReviewStars(
            stars: double.parse(counts.average!).round(),
            ink: tone.upper.textPrimary,
            size: 18,
          ),
        ),
        Text(
          counts.all == 1 ? 'from 1 review' : 'from ${counts.all} reviews',
          style: TextStyle(color: tone.upper.textSecondary, fontSize: 14.5),
        ),
      ],
    ),
  );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    super.key,
    required this.tone,
    required this.look,
    required this.review,
    required this.onAnswer,
    required this.onReport,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final CustomerReview review;
  final VoidCallback? onAnswer;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final r = review;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: tone.lowerCard,
        shape: settingsShape(26),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ReviewStars(stars: r.stars, ink: look.ink),
                    const SizedBox(height: 6),
                    Text(
                      r.from ?? 'A customer',
                      style: TextStyle(
                        color: look.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        ?r.branch,
                        if (r.at case final at?) dayWords(at),
                      ].join(' · '),
                      style: TextStyle(color: look.quietInk, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (r.words != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    r.words!,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ),
              if (r.pictures.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ReviewPictures(pictures: r.pictures, id: r.id),
                ),
              if (r.answer != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'You answered: ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: r.answer),
                      ],
                    ),
                    key: ValueKey('review-answer-${r.id}'),
                    style: TextStyle(
                      color: look.quietInk,
                      fontSize: 14.5,
                      height: 1.4,
                    ),
                  ),
                ),
              if (onAnswer != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SettingsButton(
                        key: ValueKey('review-do-${r.id}'),
                        look: look,
                        solid: r.answer == null,
                        icon: HugeIconsStroke.messageEdit01,
                        label: r.answer == null ? 'Answer' : 'Change it',
                        onTap: onAnswer,
                      ),
                      SettingsButton(
                        key: ValueKey('review-report-${r.id}'),
                        look: look,
                        label: 'Report',
                        onTap: onReport,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
