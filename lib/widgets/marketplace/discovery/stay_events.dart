import 'dart:async';
import 'package:intl/intl.dart';

import 'package:azaman/marketplace/mix/mix_models.dart'
    show MixDialCategoryBoundary;
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// Only live stories explicitly published as events belong on this surface.
final _tag = RegExp(r'(^|\s)#event(?=\s|$)', caseSensitive: false);

String? stayEventTitle(BusinessStory story, String hotelId, DateTime now) {
  if (story.businessProfileId != hotelId ||
      story.id.isEmpty ||
      story.mediaUrl.isEmpty ||
      !story.expiresAt.isAfter(now) ||
      !_tag.hasMatch(story.caption)) {
    return null;
  }
  final title = story.caption.replaceAll(_tag, ' ').trim();
  return title.isEmpty ? 'Hotel event' : title;
}

String stayEventDetails(BusinessStory story, String venue) {
  final start = story.eventStartsAt;
  if (start == null) return venue;
  final format = DateFormat('d MMM yyyy, HH:mm', 'en_US');
  final from = format.format(start.toUtc());
  final to = format.format(story.expiresAt.toUtc());
  return '$venue\n$from to $to GMT';
}

final stayEventStories = FutureProvider.autoDispose
    .family<List<BusinessStory>, String>((ref, id) {
      ref.watch(authProvider.select((s) => s.user?.id));
      return ref
          .watch(marketplaceBookingServiceProvider)
          .getBusinessStories(id);
    });

class StayEvents extends ConsumerStatefulWidget {
  const StayEvents({
    super.key,
    required this.query,
    required this.bottomPadding,
  });
  final String query;
  final double bottomPadding;
  @override
  ConsumerState<StayEvents> createState() => _StayEventsState();
}

class _StayEventsState extends ConsumerState<StayEvents> {
  int limit = 4;
  Timer? expiry;

  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final search = ref.watch(businessSearchProvider);
    final hotels = {
      for (final h in search.results)
        if (MixDialCategoryBoundary.dialToMix(h.category) == 'HOSPITALITY' &&
            h.id.isNotEmpty &&
            h.storyState?.hasActiveStory != false)
          h.id: h,
    };
    final rows = <({DateTime time, Widget tile})>[];
    final failed = <String>[];
    var loading = search.isLoading || search.isLoadingMore;
    final now = DateTime.now();
    DateTime? next;
    for (final hotel in hotels.values.take(limit)) {
      final result = ref.watch(stayEventStories(hotel.id));
      if (result.isLoading) loading = true;
      if (result.hasError) failed.add(hotel.id);
      for (final story in result.asData?.value ?? const <BusinessStory>[]) {
        final title = stayEventTitle(story, hotel.id, now);
        if (title == null ||
            !'$title ${hotel.businessName}'.toLowerCase().contains(
              widget.query.trim().toLowerCase(),
            )) {
          continue;
        }
        if (next == null || story.expiresAt.isBefore(next)) {
          next = story.expiresAt;
        }
        rows.add((
          time: story.eventStartsAt ?? story.expiresAt,
          tile: ListTile(
            key: ValueKey('stay-event-${story.id}'),
            leading: const Icon(HugeIconsStroke.calendar03),
            title: Text(title, maxLines: 3, overflow: TextOverflow.ellipsis),
            subtitle: Text(stayEventDetails(story, hotel.businessName)),
            trailing: IconButton(
              tooltip: 'Open ${hotel.businessName}',
              icon: const Icon(HugeIconsStroke.arrowRight01),
              onPressed: () => context.push(
                Uri(pathSegments: ['', 'business', hotel.bizId]).toString(),
              ),
            ),
            onTap: () {
              if (story.expiresAt.isAfter(DateTime.now())) {
                StoryViewerScreen.open(
                  context,
                  groups: [
                    storyGroupFromBusinessStories([story]),
                  ],
                );
              } else {
                setState(() {});
              }
            },
          ),
        ));
      }
    }
    rows.sort((a, b) => a.time.compareTo(b.time));
    expiry?.cancel();
    if (next != null) {
      expiry = Timer(next.difference(now), () {
        if (mounted) setState(() {});
      });
    }
    final more = hotels.length > limit || search.hasMore;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(12, 8, 12, widget.bottomPadding),
      children: [
        for (final row in rows) row.tile,
        if (loading) const LinearProgressIndicator(),
        if (search.error != null)
          TextButton(
            onPressed: () => ref
                .read(businessSearchProvider.notifier)
                .search('', category: 'HOSPITALITY'),
            child: const Text('Hotels could not load. Retry'),
          ),
        if (failed.isNotEmpty)
          TextButton(
            onPressed: () {
              for (final id in failed) {
                ref.invalidate(stayEventStories(id));
              }
            },
            child: const Text('Some events could not load. Retry'),
          ),
        if (!loading && rows.isEmpty && failed.isEmpty && search.error == null)
          Center(
            child: Text(
              more
                  ? 'No matching events at these hotels.'
                  : 'No matching events.',
            ),
          ),
        if (!loading && more)
          TextButton(
            onPressed: () {
              // A single tap should reveal the next batch even when the
              // previous batch ended exactly on the server page boundary.
              if (hotels.length <= limit) {
                ref.read(businessSearchProvider.notifier).loadMore();
              }
              setState(
                () =>
                    limit = (hotels.length < limit ? hotels.length : limit) + 4,
              );
            },
            child: Text(
              search.loadMoreError == null
                  ? 'More hotels'
                  : 'More hotels could not load. Retry',
            ),
          ),
      ],
    );
  }
}
