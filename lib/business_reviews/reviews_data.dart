// lib/business_reviews/reviews_data.dart
// =============================================================================
// WHAT CUSTOMERS SAID ABOUT ONE BUSINESS, as the server keeps it.
//
//   GET  /business/reviews/stats                      how many, by stars
//   GET  /business-os/marketing/reviews               the newest first
//   POST /business-os/marketing/reviews/:id/respond   the answer, or a new one
//   POST /business-os/marketing/reviews/:id/flag      somebody should look at it
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show Hands;
import 'package:azaman/services/api_client.dart';

bool maySeeReviews(Hands? h) =>
    h != null &&
    (h.can('reviews.view') ||
        h.can('reviews.respond') ||
        h.can('marketing.view'));

bool mayAnswerReviews(Hands? h) =>
    h != null && (h.can('reviews.respond') || h.can('marketing.publish'));

@immutable
class CustomerReview {
  const CustomerReview({
    required this.id,
    required this.stars,
    this.words,
    this.pictures = const [],
    this.at,
    this.from,
    this.branch,
    this.answer,
    this.answeredAt,
  });

  final String id;

  /// 1 to 5, or 0 when the server did not say.
  final int stars;
  final String? words;
  final List<String> pictures;
  final DateTime? at;

  /// Who wrote it. Null when their name is not known.
  final String? from;
  final String? branch;
  final String? answer;
  final DateTime? answeredAt;

  factory CustomerReview.fromJson(Json j) => CustomerReview(
    id: readText(j['id']) ?? '',
    stars: (readInt(j['rating']) ?? 0).clamp(0, 5),
    words: readText(j['comment']),
    pictures: readTexts(j['photoUrls']),
    at: readTime(j['createdAt']),
    from: readText(j['customerName']),
    branch: readText(j['location']),
    answer: readText(j['ownerResponse']),
    answeredAt: readTime(j['ownerResponseAt']),
  );
}

@immutable
class ReviewsList {
  const ReviewsList({
    required this.reviews,
    this.next,
    this.moreFailed = false,
  });

  final List<CustomerReview> reviews;

  /// Where the older ones begin. Null when these are all.
  final String? next;
  final bool moreFailed;
}

/// How many reviews there are, and how many gave each number of stars.
@immutable
class ReviewCounts {
  const ReviewCounts({required this.all, this.average, this.by = const {}});

  final int all;

  /// "4.6". Null while nobody wrote one.
  final String? average;
  final Map<int, int> by;
}

class ReviewsApi extends BusinessApi {
  ReviewsApi(super.client, super.businessId);

  static const _root = '/business-os/marketing/reviews';

  Future<ReviewsList> reviews({int? stars, String? after}) async {
    final query = Uri(
      queryParameters: {
        'limit': '20',
        'rating': ?stars?.toString(),
        'cursor': ?after,
      },
    ).query;
    final body = await read('$_root?$query');
    if (body['reviews'] is! List) {
      throw const FormatException('The reviews did not come.');
    }
    return ReviewsList(
      reviews: readList(body['reviews'], CustomerReview.fromJson),
      next: body['hasMore'] == true ? readText(body['nextCursor']) : null,
    );
  }

  Future<ReviewCounts> counts() async {
    final res = await client.get('/business/reviews/stats', headers: headers);
    final body = readMap(jsonDecode(res.body));
    final all = readInt(body['total']);
    if (all == null) throw const FormatException('The counts did not come.');
    final by = readMap(body['distribution']);
    final average = num.tryParse('${body['average'] ?? ''}');
    return ReviewCounts(
      all: all,
      average: all == 0 || average == null ? null : average.toStringAsFixed(1),
      by: {for (var s = 5; s >= 1; s--) s: readInt(by['$s']) ?? 0},
    );
  }

  Future<void> answer(String id, String words) =>
      post('$_root/${inPath(id)}/respond', {'response': words});

  Future<void> report(String id, String why) =>
      post('$_root/${inPath(id)}/flag', {'reason': why});
}

final reviewsApiProvider = Provider.autoDispose.family<ReviewsApi, String>(
  (ref, businessId) => ReviewsApi(ref.watch(apiClientProvider), businessId),
);

final reviewCountsProvider = FutureProvider.autoDispose
    .family<ReviewCounts, String>(
      (ref, id) => ref.watch(reviewsApiProvider(id)).counts(),
    );

/// The reviews of one business, all of them or those with so many stars; the
/// older ones come as the person goes down.
class ReviewsNotifier
    extends AutoDisposeFamilyAsyncNotifier<ReviewsList, (String, int?)> {
  bool _reading = false;

  @override
  Future<ReviewsList> build((String, int?) arg) =>
      ref.watch(reviewsApiProvider(arg.$1)).reviews(stars: arg.$2);

  Future<void> more() async {
    final now = state.valueOrNull;
    if (_reading || now?.next == null || state.isLoading) return;
    _reading = true;
    try {
      final older = await ref
          .read(reviewsApiProvider(arg.$1))
          .reviews(stars: arg.$2, after: now!.next);
      // The list may have been read again meanwhile.
      if (!identical(state.valueOrNull, now)) return;
      final had = {for (final r in now.reviews) r.id};
      state = AsyncData(
        ReviewsList(
          reviews: [
            ...now.reviews,
            for (final r in older.reviews)
              if (!had.contains(r.id)) r,
          ],
          next: older.next,
        ),
      );
    } catch (_) {
      if (identical(state.valueOrNull, now)) {
        state = AsyncData(
          ReviewsList(reviews: now!.reviews, next: now.next, moreFailed: true),
        );
      }
    } finally {
      _reading = false;
    }
  }

  /// Puts an answer the server took under its review.
  void answered(String id, String words) {
    final now = state.valueOrNull;
    if (now == null) return;
    state = AsyncData(
      ReviewsList(
        reviews: [
          for (final r in now.reviews)
            r.id != id
                ? r
                : CustomerReview(
                    id: r.id,
                    stars: r.stars,
                    words: r.words,
                    pictures: r.pictures,
                    at: r.at,
                    from: r.from,
                    branch: r.branch,
                    answer: words,
                    answeredAt: DateTime.now(),
                  ),
        ],
        next: now.next,
      ),
    );
  }
}

final reviewsProvider = AsyncNotifierProvider.autoDispose
    .family<ReviewsNotifier, ReviewsList, (String, int?)>(ReviewsNotifier.new);
