// Reporting a store, and reporting a review of one.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';

/// Opens the report sheet for a store page.
Future<void> reportStore(BuildContext context, BusinessProfile business) =>
    showReportSheet(
      context,
      target: ReportTarget(ReportTargetType.business, business.id),
      reportWhat: business.businessName,
    );

/// A quiet "Report" under what a shop or a restaurant sells.
class ReportGoodLink extends StatelessWidget {
  const ReportGoodLink({
    super.key,
    required this.product,
    required this.color,
    this.what = 'product',
  });

  final BusinessProduct product;
  final Color color;

  /// "product" or "dish".
  final String what;

  @override
  Widget build(BuildContext context) => product.id.isEmpty
      ? const SizedBox.shrink()
      : TextButton.icon(
          key: ValueKey('report-good-${product.id}'),
          onPressed: () => showReportSheet(
            context,
            target: ReportTarget(ReportTargetType.product, product.id),
            reportWhat: product.name,
          ),
          style: TextButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          icon: const Icon(HugeIconsStroke.flag01, size: 18),
          label: Text('Report this $what'),
        );
}

/// The small "more" button on a review: report it, or block who wrote it.
/// Not shown on the member's own review.
class ReviewSafetyButton extends ConsumerWidget {
  const ReviewSafetyButton({
    super.key,
    required this.review,
    required this.color,
  });

  final BusinessReview review;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider.select((a) => a.user?.id))?.toString();
    if (me == '${review.reviewerId}') return const SizedBox.shrink();
    return IconButton(
      key: ValueKey('review-more-${review.id}'),
      tooltip: 'Report or block',
      visualDensity: VisualDensity.compact,
      icon: Icon(HugeIconsStroke.moreVertical, size: 18, color: color),
      onPressed: () => showSafetyMenu(
        context,
        target: ReportTarget(ReportTargetType.review, review.id),
        reportWhat: 'this review',
        person: review.reviewerId <= 0
            ? null
            : SafetyPerson(
                id: review.reviewerId,
                name: review.reviewerUsername,
                avatarUrl: review.reviewerProfilePictureUrl,
              ),
      ),
    );
  }
}
