import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_place/place_data.dart' show dayWords;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/review_parts.dart';

/// What customers said about a business, with their pictures and what the
/// business answered. The older ones come when they are asked for.
class BusinessReviewsSection extends ConsumerStatefulWidget {
  final BusinessProfile business;
  final AzamanColors colors;

  const BusinessReviewsSection({
    super.key,
    required this.business,
    required this.colors,
  });

  @override
  ConsumerState<BusinessReviewsSection> createState() =>
      _BusinessReviewsSectionState();
}

class _BusinessReviewsSectionState
    extends ConsumerState<BusinessReviewsSection> {
  /// Where each part of the list begins. The first has no beginning to name.
  final _from = <String?>[null];

  @override
  Widget build(BuildContext context) {
    final business = widget.business;
    final colors = widget.colors;
    final parts = [
      for (final cursor in _from)
        ref.watch(
          businessReviewsProvider((bizId: business.bizId, cursor: cursor)),
        ),
    ];
    final came = [for (final p in parts) ?p.valueOrNull];
    final read = [for (final p in came) ...p.reviews];
    final reviews = read.isEmpty ? business.reviews : read;
    final last = parts.last;
    final failed = last.hasError && !last.isLoading;
    final next = came.length == parts.length && came.last.hasMore
        ? came.last.nextCursor
        : null;

    if (reviews.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AzSpace.lg),
        child: failed
            ? _again(last.error, colors)
            : last.isLoading
            ? const Center(child: AzTurning(size: 26))
            : Column(
                children: [
                  Icon(
                    HugeIconsStroke.star,
                    size: 40,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(height: AzSpace.xs),
                  Text(
                    'No reviews yet',
                    style: AzText.body.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'People who bought here can write one.',
                    textAlign: TextAlign.center,
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
      );
    }

    // Every review is here only when nothing follows the last one.
    final whole = came.isNotEmpty && next == null && !failed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (business.reviewCount > 0) _average(business, colors),
        if (whole && reviews.length > 1) _spread(reviews, colors),
        for (final r in reviews) _card(r, colors),
        if (failed)
          Padding(
            padding: const EdgeInsets.all(AzSpace.md),
            child: _again(last.error, colors),
          )
        else if (last.isLoading)
          const Padding(
            padding: EdgeInsets.all(AzSpace.md),
            child: Center(child: AzTurning(size: 22)),
          )
        else if (next != null)
          TextButton(
            key: const ValueKey('reviews-older'),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: colors.textPrimary,
            ),
            onPressed: () => setState(() => _from.add(next)),
            child: const Text('Show older reviews'),
          ),
      ],
    );
  }

  Widget _again(Object? error, AzamanColors colors) => Column(
    children: [
      Text(
        plainError(error),
        textAlign: TextAlign.center,
        style: AzText.body.copyWith(color: colors.textPrimary),
      ),
      TextButton(
        key: const ValueKey('reviews-again'),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: colors.textPrimary,
        ),
        onPressed: () => ref.invalidate(
          businessReviewsProvider((
            bizId: widget.business.bizId,
            cursor: _from.last,
          )),
        ),
        child: const Text('Try again'),
      ),
    ],
  );

  Widget _average(BusinessProfile business, AzamanColors colors) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: MergeSemantics(
      child: Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            business.averageRating.toStringAsFixed(1),
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          ExcludeSemantics(
            child: ReviewStars(
              stars: business.averageRating.round(),
              ink: colors.textPrimary,
              size: 16,
            ),
          ),
          Text(
            business.reviewCount == 1
                ? '1 review'
                : '${business.reviewCount} reviews',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    ),
  );

  Widget _spread(List<BusinessReview> reviews, AzamanColors colors) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      children: [
        for (var star = 5; star >= 1; star--)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Text(
                    '$star',
                    semanticsLabel: star == 1 ? '1 star' : '$star stars',
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(width: AzSpace.xs),
                  Expanded(
                    child: ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: _gave(reviews, star) / reviews.length,
                          backgroundColor: colors.divider,
                          valueColor: AlwaysStoppedAnimation(
                            colors.textPrimary,
                          ),
                          minHeight: 4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AzSpace.xs),
                  Text(
                    '${_gave(reviews, star)}',
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  int _gave(List<BusinessReview> reviews, int star) =>
      reviews.where((r) => r.rating == star).length;

  Widget _card(BusinessReview r, AzamanColors colors) {
    final words = r.comment?.trim() ?? '';
    final branch = r.locationLabel?.trim() ?? '';
    return Padding(
      key: ValueKey('review-${r.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(child: _face(r, colors)),
              const SizedBox(width: 10),
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.reviewerUsername,
                        style: AzText.body.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      ReviewStars(
                        stars: r.rating,
                        ink: colors.textPrimary,
                        size: 13,
                      ),
                      Text(
                        [
                          dayWords(r.createdAt),
                          if (branch.isNotEmpty) branch,
                        ].join(' · '),
                        style: AzText.bodyS.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ReviewSafetyButton(review: r, color: colors.textSecondary),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (words.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      words,
                      style: AzText.body.copyWith(
                        color: colors.textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (r.pictures.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ReviewPictures(pictures: r.pictures, id: r.id),
                  ),
                if (r.answer case final answer?)
                  Container(
                    key: ValueKey('review-answer-${r.id}'),
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    decoration: ShapeDecoration(
                      color: colors.softSurface,
                      shape: azSquircle(48),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${widget.business.businessName} answered',
                          style: AzText.bodyS.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          answer,
                          style: AzText.body.copyWith(
                            color: colors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _face(BusinessReview r, AzamanColors colors) {
    const side = 38.0;
    final letter = AzSquircle(
      side: side,
      color: colors.softSurface,
      child: Text(
        r.reviewerUsername.isEmpty ? '?' : r.reviewerUsername[0].toUpperCase(),
        style: AzText.bodyS.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final url = r.reviewerProfilePictureUrl ?? '';
    if (url.isEmpty) return letter;
    return ClipPath(
      clipper: ShapeBorderClipper(shape: azSquircle(side)),
      child: AzamanNetworkImage(
        imageUrl: url,
        width: side,
        height: side,
        errorWidget: (_, _, _) => letter,
      ),
    );
  }
}
