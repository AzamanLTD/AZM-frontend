import 'dart:async';
import 'package:intl/intl.dart';

import 'package:azaman/marketplace/mix/mix_models.dart'
    show MixDialCategoryBoundary;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// Only live stories explicitly published as events belong on this surface.
final _tag = RegExp(r'(^|\s)#event(?=\s|$)', caseSensitive: false);

String? stayEventTitle(BusinessStory story, String hotelId, DateTime now) {
  if (story.businessProfileId != hotelId ||
      story.id.trim().isEmpty ||
      story.mediaUrl.trim().isEmpty ||
      (story.eventStartsAt != null &&
          !story.eventStartsAt!.isBefore(story.expiresAt)) ||
      !story.expiresAt.isAfter(now) ||
      !_tag.hasMatch(story.caption)) {
    return null;
  }
  final title = story.caption.replaceAll(_tag, ' ').trim();
  return title.isEmpty ? 'Hotel event' : title;
}

String _eventVenue(BusinessStory story, String hotel, {String address = ''}) {
  final location = story.eventLocation?.trim() ?? '';
  final place = location.isEmpty ? address : location;
  if (place.isEmpty || place.toLowerCase() == hotel.trim().toLowerCase()) {
    return hotel;
  }
  return '$hotel · $place';
}

String stayEventDetails(BusinessStory story, String hotel) {
  final venue = _eventVenue(story, hotel);
  final start = story.eventStartsAt;
  if (start == null) return venue;
  final format = DateFormat('d MMM yyyy, HH:mm', 'en_US');
  final from = format.format(start.toUtc());
  final to = format.format(story.expiresAt.toUtc());
  return '$venue\n$from to $to GMT';
}

/// Keep the poster identity and linked business when opening the viewer.
/// Only the displayed caption changes. The publisher's original tag is intact.
StoryGroup stayEventGroup(BusinessStory story, String title, String venue) =>
    storyGroupFromBusinessStories([
      story,
    ], displayCaption: (item) => '$title\n${stayEventDetails(item, venue)}');

// A short detour into a venue, poster or Saved should not collapse the rail.
// Keep successful reads briefly. Account changes still invalidate the provider.
Future<T> _brieflyRetain<T>(Ref ref, Future<T> request) async {
  var disposed = false;
  Timer? expiry;
  ref.onDispose(() {
    disposed = true;
    expiry?.cancel();
  });
  final value = await request;
  if (!disposed) {
    final link = ref.keepAlive();
    expiry = Timer(const Duration(seconds: 30), link.close);
  }
  return value;
}

// The personal hub does not run a catalogue search. Read one small hotel
// page independently so the rail cannot replace a shopper's search results.
final upcomingEventHotels = FutureProvider.autoDispose<List<BusinessProfile>>((
  ref,
) async {
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  if (userId == null) return const [];
  final page = await _brieflyRetain(
    ref,
    ref
        .watch(businessServiceProvider)
        .searchBusinesses(category: 'HOSPITALITY', limit: 20),
  );
  return page.businesses.where(isEventHotel).toList();
});

final stayEventStories = FutureProvider.autoDispose
    .family<List<BusinessStory>, String>((ref, id) {
      final userId = ref.watch(authProvider.select((s) => s.user?.id));
      if (userId == null) return const <BusinessStory>[];
      return _brieflyRetain(
        ref,
        ref.watch(marketplaceBookingServiceProvider).getEventStories(id),
      );
    });

bool isEventHotel(BusinessProfile h) =>
    MixDialCategoryBoundary.dialToMix(h.category) == 'HOSPITALITY' &&
    h.id.isNotEmpty &&
    h.storyState?.hasActiveStory != false;

typedef _Event = ({BusinessProfile hotel, BusinessStory story, String title});

class StayEvents extends ConsumerStatefulWidget {
  const StayEvents({
    super.key,
    required this.query,
    required this.bottomPadding,
  }) : hotels = null;

  const StayEvents.rail({super.key, required this.hotels})
    : assert(hotels != null),
      query = '',
      bottomPadding = 0;

  final List<BusinessProfile>? hotels;
  final String query;
  final double bottomPadding;
  @override
  ConsumerState<StayEvents> createState() => _StayEventsState();
}

class _StayEventsState extends ConsumerState<StayEvents>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.hotels != null;

  String? area;
  DateTime? scheduled;

  int limit = 4;
  Timer? expiry;
  String? _checking;

  // A hotel can withdraw a poster while the catalogue stays mounted. Re-read
  // just its venue. Never substitute another poster from the same hotel.
  Future<void> _open(_Event event) async {
    if (_checking != null) return;
    final (:hotel, :story, :title) = event;
    final userId = ref.read(authProvider).user?.id;
    final query = widget.query;
    final filter = area;
    final provider = stayEventStories(hotel.id);
    setState(() => _checking = story.id);

    bool current() =>
        mounted &&
        _checking == story.id &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.valuesOf(context).enabled &&
        query == widget.query &&
        filter == area &&
        ref.read(authProvider).user?.id == userId;
    void notice(String text) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(azMessage(text));
    }

    try {
      try {
        ref.invalidate(provider);
        await ref.read(provider.future);
      } catch (_) {
        if (current()) notice('Could not check this event. Please refresh.');
        return;
      }
      if (!mounted || !current()) return;
      final hotels = widget.hotels ?? ref.read(businessSearchProvider).results;
      final venue = hotels
          .where(
            (h) =>
                h.id == hotel.id && h.bizId == hotel.bizId && isEventHotel(h),
          )
          .firstOrNull;
      if (venue == null) return;
      final matches = ref
          .read(provider)
          .asData
          ?.value
          .where(
            (item) => item.id == story.id && item.businessProfileId == venue.id,
          )
          .toList();
      final fresh = matches?.length == 1 ? matches!.single : null;
      final now = DateTime.now();
      final latest = fresh == null
          ? null
          : stayEventTitle(fresh, venue.id, now);
      if (fresh == null || latest == null) {
        notice('This event is no longer listed.');
        return;
      }
      if (fresh.eventStartsAt != story.eventStartsAt ||
          fresh.eventLocation != story.eventLocation ||
          fresh.expiresAt != story.expiresAt ||
          latest != title ||
          fresh.mediaUrl != story.mediaUrl ||
          (widget.hotels != null &&
              !(fresh.eventStartsAt?.isAfter(now) ?? false))) {
        notice('This event changed. Check the latest details.');
        return;
      }
      await StoryViewerScreen.open(
        context,
        groups: [stayEventGroup(fresh, latest, venue.businessName)],
        eventVenue: fresh.eventStartsAt != null
            ? ScheduledEventVenue(
                id: venue.id,
                bizId: venue.bizId,
                name: venue.businessName,
                storyId: fresh.id,
                title: latest,
                startsAt: fresh.eventStartsAt!,
              )
            : StoryShopBrand(
                id: venue.id,
                bizId: venue.bizId,
                name: venue.businessName,
              ),
      );
    } finally {
      if (mounted && _checking == story.id) setState(() => _checking = null);
    }
  }

  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rail = widget.hotels != null;
    ref.listen(authProvider.select((a) => a.user?.id), (_, __) {
      setState(() {
        _checking = null;
        limit = 4;
        area = null;
      });
    });
    final search = rail
        ? const BusinessSearchState()
        : ref.watch(businessSearchProvider);
    final hotels = {
      for (final h in widget.hotels ?? search.results)
        if (isEventHotel(h)) h.id: h,
    };
    final rows = <_Event>[];
    final seen = <String>{};
    final failed = <String>[];
    var loading = search.isLoading || search.isLoadingMore;
    final now = DateTime.now();
    DateTime? next;
    for (final hotel in hotels.values.take(limit)) {
      final result = ref.watch(stayEventStories(hotel.id));
      final checking = _checking != null && result.isRefreshing;
      if (result.isLoading && !checking) loading = true;
      if (result.hasError) failed.add(hotel.id);
      if ((result.isLoading && !checking) || result.hasError) continue;
      for (final story in result.valueOrNull ?? const <BusinessStory>[]) {
        final title = stayEventTitle(story, hotel.id, now);
        final start = story.eventStartsAt;
        if (title == null ||
            (rail && (start == null || !start.isAfter(now))) ||
            !seen.add(story.id)) {
          continue;
        }
        final boundary = rail ? start! : story.expiresAt;
        if (next == null || boundary.isBefore(next)) next = boundary;
        rows.add((hotel: hotel, story: story, title: title));
      }
    }
    rows.sort((a, b) {
      final x = a.story.eventStartsAt;
      final y = b.story.eventStartsAt;
      if (x == null && y != null) return 1;
      if (y == null && x != null) return -1;
      final order = (x ?? a.story.expiresAt).compareTo(y ?? b.story.expiresAt);
      return order == 0 ? a.story.id.compareTo(b.story.id) : order;
    });
    if (scheduled != next) {
      scheduled = next;
      expiry?.cancel();
      if (next != null) {
        // Web timer delays are bounded. Re-arm distant dates rather than
        // allowing an early callback to leave an expired poster on screen.
        final delay = next.difference(now);
        const segment = Duration(days: 20);
        expiry = Timer(delay > segment ? segment : delay, () {
          if (mounted) setState(() => scheduled = null);
        });
      }
    }
    if (rail) {
      if (rows.isEmpty) return const SizedBox.shrink();
      return _UpcomingRail(
        events: rows.take(4).toList(),
        open: _open,
        checking: _checking,
      );
    }
    final areas = {
      for (final row in rows)
        if ((row.hotel.address ?? '').trim().isNotEmpty)
          row.hotel.address!.trim(),
    }.toList()..sort();
    final selected = areas.length > 1 && areas.contains(area) ? area : null;
    final query = widget.query.trim().toLowerCase();
    rows.removeWhere((r) {
      final address = r.hotel.address?.trim() ?? '';
      final label =
          '${r.title} ${r.hotel.businessName} $address ${r.story.eventLocation ?? ''}';
      return (selected != null && address != selected) ||
          !label.toLowerCase().contains(query);
    });
    final more = hotels.length > limit || search.hasMore;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const _Heading('Coming up'),
            if (areas.length > 1)
              PopupMenuButton<String>(
                tooltip: 'Filter by hotel area',
                onSelected: (value) => setState(() {
                  area = value.isEmpty ? null : value;
                }),
                itemBuilder: (_) => [
                  for (final name in ['', ...areas])
                    PopupMenuItem(
                      value: name,
                      child: Text(name.isEmpty ? 'All areas' : name),
                    ),
                ],
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    maxWidth: 160,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          selected ?? 'All areas',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(HugeIconsStroke.arrowDown01, size: 18),
                    ],
                  ),
                ),
              ),
          ],
        ),
        for (var offset = 0; offset < rows.length; offset += 4)
          _EventGrid(
            events: rows.skip(offset).take(4).toList(),
            open: _open,
            checking: _checking,
          ),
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

class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _UpcomingRail extends StatelessWidget {
  const _UpcomingRail({
    required this.events,
    required this.open,
    required this.checking,
  });
  final List<_Event> events;
  final ValueChanged<_Event> open;
  final String? checking;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Column(
      key: const ValueKey('marketplace-upcoming-events'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Heading('Upcoming events'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final event in events)
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 10),
                  child: SizedBox(
                    width: wide ? 240 : 160,
                    child: _EventCard(
                      event: event,
                      open: open,
                      checking: checking,
                      aspect: 1.65,
                      compact: true,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EventGrid extends StatelessWidget {
  const _EventGrid({
    required this.events,
    required this.open,
    required this.checking,
  });
  final List<_Event> events;
  final ValueChanged<_Event> open;
  final String? checking;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final single =
          box.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(14) > 20;
      const ratios = [3 / 4.1, 1 / 1.1, 3 / 3.5, 3 / 4.6];
      final columns = single ? 1 : 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var col = 0; col < columns; col++) ...[
            if (col > 0) const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  for (var i = col; i < events.length; i += columns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _EventCard(
                        event: events[i],
                        open: open,
                        checking: checking,
                        aspect: single ? 1.25 : ratios[i % ratios.length],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.open,
    required this.checking,
    required this.aspect,
    this.compact = false,
  });
  final _Event event;
  final ValueChanged<_Event> open;
  final String? checking;
  final double aspect;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (:hotel, :story, :title) = event;
    final start = story.eventStartsAt?.toUtc();
    final address = hotel.address?.trim() ?? '';
    final venue = _eventVenue(
      story,
      hotel.businessName,
      address: compact ? '' : address,
    );
    final colors = Theme.of(context).colorScheme;
    final details = stayEventDetails(story, hotel.businessName);
    final VoidCallback? openStory = checking == null ? () => open(event) : null;

    return Column(
      key: ValueKey('stay-event-${story.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '$title\n$details',
          excludeSemantics: true,
          onTap: openStory,
          child: InkWell(
            onTap: openStory,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: aspect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(compact ? 15 : 21),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Poster(
                          url: story.isVideo
                              ? story.thumbnailUrl ?? ''
                              : story.mediaUrl,
                        ),
                        if (checking == story.id)
                          const Center(
                            child: AzTurning(label: 'Checking event'),
                          )
                        else if (story.isVideo)
                          const Center(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0x99000000),
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(
                                  HugeIconsStroke.playCircle,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        if (start != null)
                          Positioned(
                            left: 9,
                            bottom: 9,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: Colors.white,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                child: Text(
                                  DateFormat(
                                    'd MMM',
                                    'en_US',
                                  ).format(start).toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: compact ? 1 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (start != null)
                  Text(
                    DateFormat("EEE, HH:mm 'GMT'", 'en_US').format(start),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Tooltip(
          message: 'Open ${hotel.businessName}',
          child: InkWell(
            onTap: hotel.bizId.isEmpty
                ? null
                : () => context.push(
                    Uri(pathSegments: ['', 'business', hotel.bizId]).toString(),
                  ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      venue,
                      maxLines: compact
                          ? (story.eventLocation == null ? 1 : 2)
                          : 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  if (hotel.bizId.isNotEmpty)
                    const Icon(HugeIconsStroke.arrowRight01, size: 16),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.secondaryContainer,
      child: Center(
        child: Icon(
          HugeIconsStroke.calendar03,
          size: 32,
          color: colors.onSecondaryContainer,
        ),
      ),
    );
    final uri = Uri.tryParse(url);
    if (!isArtUrl(url) &&
        (uri == null || uri.scheme != 'https' || uri.host.isEmpty)) {
      return fallback;
    }
    return LayoutBuilder(
      builder: (context, box) => AzamanNetworkImage(
        imageUrl: url,
        width: box.maxWidth,
        height: box.maxHeight,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}
