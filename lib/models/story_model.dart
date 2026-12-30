import 'package:azaman/utils/person_name.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show BusinessStory;
import 'package:azaman/models/pending_story.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/router/pending_deep_link.dart' show marketplaceLocation;

class StoryItem {
  final String id;
  final String mediaUrl;
  final String? thumbnailUrl;
  final String mediaType; // IMAGE | VIDEO
  final String? caption;
  final String? linkedBizId;
  final int durationSeconds;
  final bool boosted;
  final bool seen;
  final DateTime createdAt;

  /// Only the server knows how long a post, promotion or event should stay.
  /// Older feeds and drafts can omit this.
  final DateTime? expiresAt;

  /// Whether the FEED actually supplied [durationSeconds].
  ///
  /// GET /api/stories/feed returns only
  /// {id, mediaUrl, caption, linkedBizId, boosted, seen, createdAt} today, so
  /// [durationSeconds] is the 5-second image fallback unless this is non-null.
  /// The viewer must not present a server-supplied duration that the server
  /// never sent (Overhaul 05 §1, backend services/storyService.js feed map).
  final int? durationSecondsProvided;

  /// The server takes a reply to it from this member. False on a server that
  /// does not say.
  final bool canReply;

  /// What a shop sells from it, as it was when the feed was read.
  final List<StoryShopItem> offers;

  /// Whose shop that is.
  final StoryShopBrand? shop;

  /// It sells something. The picture or video is shown as any other; tapping
  /// what is on it opens the price and the choices.
  bool get isProduct => offers.isNotEmpty && pending == null;

  /// What it sells, in the order it is shown: the one whose picture the shop
  /// chose for the story leads, then the others in the shop's order.
  List<StoryShopItem> get shownOffers {
    final lead = offers.where((o) => o.pictures.contains(mediaUrl)).firstOrNull;
    return lead == null
        ? offers
        : [
            lead,
            for (final o in offers)
              if (!identical(o, lead)) o,
          ];
  }

  /// How many pictures it goes through: one for each thing it sells.
  int get parts => isProduct ? offers.length : 1;

  /// The picture of [part]; the first is the story's own. Empty when that
  /// product has none.
  String partPicture(int part) =>
      part == 0 ? mediaUrl : shownOffers[part].pictures.firstOrNull ?? '';

  /// Who posted it, when that is known for this story alone. The stories of
  /// one business can come from several people.
  final int? postedBy;

  /// Set when this is a story from this phone that the feed does not carry
  /// yet. It has no server id or address: [mediaUrl] is empty.
  final PendingStory? pending;

  /// Only the author's close friends see it.
  final bool forCloseFriends;

  const StoryItem({
    required this.id,
    required this.mediaUrl,
    this.thumbnailUrl,
    required this.mediaType,
    this.caption,
    this.linkedBizId,
    required this.durationSeconds,
    required this.boosted,
    required this.seen,
    required this.createdAt,
    this.expiresAt,
    this.durationSecondsProvided,
    this.canReply = false,
    this.offers = const [],
    this.shop,
    this.postedBy,
    this.pending,
    this.forCloseFriends = false,
  });

  /// The same story, now seen.
  StoryItem asSeen() => StoryItem(
    id: id,
    mediaUrl: mediaUrl,
    thumbnailUrl: thumbnailUrl,
    mediaType: mediaType,
    caption: caption,
    linkedBizId: linkedBizId,
    durationSeconds: durationSeconds,
    boosted: boosted,
    seen: true,
    createdAt: createdAt,
    expiresAt: expiresAt,
    durationSecondsProvided: durationSecondsProvided,
    canReply: canReply,
    offers: offers,
    shop: shop,
    postedBy: postedBy,
    pending: pending,
    forCloseFriends: forCloseFriends,
  );

  factory StoryItem.fromPending(PendingStory story) => StoryItem(
    id: story.id,
    mediaUrl: '',
    mediaType: story.video ? 'VIDEO' : 'IMAGE',
    caption: story.caption,
    durationSeconds: 5,
    boosted: false,
    // The member's own work is never news to them.
    seen: true,
    createdAt: story.createdAt,
    pending: story,
    forCloseFriends: story.closeFriends,
  );

  factory StoryItem.fromJson(Map<String, dynamic> j) => StoryItem(
    id: j['id'].toString(),
    mediaUrl: j['mediaUrl'].toString(),
    thumbnailUrl: j['thumbnailUrl']?.toString(),
    mediaType: j['mediaType']?.toString() ?? 'IMAGE',
    caption: j['caption']?.toString(),
    linkedBizId: j['linkedBizId']?.toString(),
    durationSeconds: (j['durationSeconds'] as num?)?.toInt() ?? 5,
    boosted: j['boosted'] == true,
    seen: j['seen'] == true,
    createdAt:
        DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
    expiresAt: _deadline(j['expiresAt']) ?? _deadline(j['eventEndsAt']),
    durationSecondsProvided: (j['durationSeconds'] as num?)?.toInt(),
    canReply: j['canReply'] == true,
    offers: storyOffersFrom(j['offers']),
    shop: StoryShopBrand.fromJson(j['shop']),
    forCloseFriends: j['audience'] == 'CLOSE_FRIENDS',
  );
}

DateTime? _deadline(Object? value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value);
  // A date without a timezone has no reliable instant on a traveller's phone.
  return parsed != null && parsed.isUtc ? parsed : null;
}

/// Reads a shared-product link out of a story caption.
///
/// A product shared to a personal story carries its reference as a canonical
/// azaman.tech product link in the caption (no Story column, no impersonation —
/// the story is never attributed to the shop). The viewer surfaces an "open
/// product" action from this, and shows the caption with the link removed.
/// Only our own verified-domain product links qualify ([marketplaceLocation]),
/// so the viewer never opens an arbitrary URL from a caption.
extension StoryProductLink on StoryItem {
  /// The matched product link token, if the caption carries one.
  String? get _productLinkToken {
    final text = caption;
    if (text == null || text.isEmpty) return null;
    for (final token in text.split(RegExp(r'\s+')).reversed) {
      if (token.isEmpty) continue;
      final uri = Uri.tryParse(token);
      if (uri == null) continue;
      final loc = marketplaceLocation(uri);
      if (loc != null &&
          Uri.parse(loc).queryParameters.containsKey('product')) {
        return token;
      }
    }
    return null;
  }

  /// The internal route that opens the shared product (e.g.
  /// `/business/BIZ-x?product=y`), or null when the caption carries no
  /// recognised product link.
  String? get productRoute {
    final token = _productLinkToken;
    return token == null ? null : marketplaceLocation(Uri.parse(token));
  }

  /// The caption with any recognised product link removed, so the viewer shows
  /// the author's words (if any) rather than a raw URL. Null when nothing is
  /// left once the link is taken out.
  String? get captionText {
    final text = caption;
    final token = _productLinkToken;
    if (text == null) return null;
    if (token == null) return text.isEmpty ? null : text;
    final cleaned = text.replaceFirst(token, '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}

/// The items a story carries. None when it sells nothing, and when the server
/// could not read them: the story is then shown as the photo it has.
List<StoryShopItem> storyOffersFrom(Object? raw) => [
  for (final item in raw is List ? raw : const [])
    ?StoryShopItem.fromJson(item, StoryShopState.unknown),
];

/// Wake once at the next boundary, even if the feed is offline. The cap
/// keeps long-running events inside the browser timer range.
Duration? untilStoryExpiry(Iterable<StoryGroup> groups, DateTime now) {
  DateTime? next;
  for (final group in groups) {
    for (final story in group.stories) {
      final end = story.expiresAt;
      if (end != null && (next == null || end.isBefore(next))) next = end;
    }
  }
  if (next == null) return null;
  const cap = Duration(days: 20);
  final delay = next.difference(now);
  return delay > cap
      ? cap
      : Duration(milliseconds: (delay.inMicroseconds / 1000).ceil());
}

class StoryGroup {
  final int authorId;
  final String authorUsername;
  final String? authorAvatarUrl;
  final bool hasUnseen;
  final bool isBoosted;
  final List<StoryItem> stories;

  /// This member keeps the author's stories quiet: they stand last and never
  /// count as new. Null when the server does not say, so it cannot be changed.
  final bool? muted;

  /// Something here is news to the member.
  bool get isNew => hasUnseen && muted != true;

  const StoryGroup({
    required this.authorId,
    required this.authorUsername,
    this.authorAvatarUrl,
    required this.hasUnseen,
    required this.isBoosted,
    required this.stories,
    this.muted,
  });

  StoryGroup copyWith({
    bool? hasUnseen,
    bool? isBoosted,
    List<StoryItem>? stories,
    bool? muted,
  }) => StoryGroup(
    authorId: authorId,
    authorUsername: authorUsername,
    authorAvatarUrl: authorAvatarUrl,
    hasUnseen: hasUnseen ?? this.hasUnseen,
    isBoosted: isBoosted ?? this.isBoosted,
    stories: stories ?? this.stories,
    muted: muted ?? this.muted,
  );

  /// Keep the same group object when playback can continue unchanged.
  StoryGroup? visibleAt(DateTime now, {Set<String> deleted = const {}}) {
    final remaining = [
      for (final story in stories)
        if (!deleted.contains(story.id) &&
            (story.expiresAt?.isAfter(now) ?? true))
          story,
    ];
    if (remaining.isEmpty) return null;
    if (remaining.length == stories.length) return this;
    return copyWith(
      stories: remaining,
      hasUnseen: remaining.any((story) => !story.seen),
      isBoosted: remaining.any((story) => story.boosted),
    );
  }

  factory StoryGroup.fromJson(Map<String, dynamic> j) {
    final author = j['author'] as Map<String, dynamic>? ?? {};
    return StoryGroup(
      authorId: (j['authorId'] as num?)?.toInt() ?? 0,
      authorUsername: PersonName.of(author) ?? '',
      authorAvatarUrl: author['profilePictureUrl']?.toString(),
      hasUnseen: j['hasUnseen'] == true,
      isBoosted: j['isBoosted'] == true,
      stories: (j['stories'] as List? ?? [])
          .map((s) => StoryItem.fromJson(s as Map<String, dynamic>))
          .toList(),
      muted: j['muted'] is bool ? j['muted'] as bool : null,
    );
  }
}

extension SellingStories on StoryGroup {
  /// The newest story here that sells something; the unseen ones first.
  StoryItem? get selling =>
      stories.where((s) => s.isProduct && !s.seen).firstOrNull ??
      stories.where((s) => s.isProduct).firstOrNull;
}

extension UnpostedStories on StoryGroup {
  /// The story whose upload the member should know about: one that needs a
  /// decision before one that is still sending. Null when all are posted.
  PendingStory? get unposted {
    PendingStory? sending;
    for (final item in stories) {
      final story = item.pending;
      if (story?.stage == PendingStoryStage.notPosted) return story;
      if (story?.stage == PendingStoryStage.sending) sending ??= story;
    }
    return sending;
  }
}

/// [groups] with this phone's [pending] stories in the member's own group,
/// which the server puts first. A confirmed story leaves as soon as the feed
/// has the real one.
List<StoryGroup> storyGroupsWithPending(
  List<StoryGroup> groups,
  List<PendingStory> pending, {
  required int myId,
  required String myUsername,
  String? myAvatarUrl,
}) {
  final at = groups.indexWhere((g) => g.authorId == myId);
  final own = at < 0 ? null : groups[at];
  final live = {for (final story in own?.stories ?? const []) story.id};
  final waiting = [
    for (final story in pending)
      if (!live.contains(story.storyId)) StoryItem.fromPending(story),
  ];
  if (waiting.isEmpty) return groups;
  return [
    StoryGroup(
      authorId: myId,
      authorUsername: own?.authorUsername ?? myUsername,
      authorAvatarUrl: own?.authorAvatarUrl ?? myAvatarUrl,
      hasUnseen: own?.hasUnseen ?? false,
      isBoosted: own?.isBoosted ?? false,
      stories: [...waiting, ...?own?.stories],
    ),
    for (final group in groups)
      if (!identical(group, own)) group,
  ];
}

/// Maps a real-rail business-story page onto the single viewer group.
///
/// The rail is GET /api/marketplace/business/:id/stories → {success, stories},
/// each row a Prisma Story plus its poster user. The Story schema carries no
/// media type, so we use the same URL rule as the story feed. The viewer
/// reads playback duration from the video. Images keep the 5-second default.
/// No per-viewer seen state or boost flag is available here.
/// [durationSecondsProvided] stays null — the server never sent a duration.
/// Group author is the first poster (the row set's only identity the rail
/// provides); hasUnseen=true reflects that no view record exists for these
/// rows when the ring was tapped.
StoryGroup storyGroupFromBusinessStories(
  List<BusinessStory> stories, {
  String Function(BusinessStory)? displayCaption,
}) {
  final first = stories.first;
  return StoryGroup(
    authorId: int.tryParse(first.userId) ?? 0,
    authorUsername: first.username ?? '',
    authorAvatarUrl: first.userProfilePictureUrl,
    hasUnseen: true,
    isBoosted: false,
    stories: stories
        .map(
          (s) => StoryItem(
            id: s.id,
            mediaUrl: s.mediaUrl,
            mediaType: s.isVideo ? 'VIDEO' : 'IMAGE',
            thumbnailUrl: s.thumbnailUrl,
            caption: displayCaption?.call(s) ?? s.caption,
            linkedBizId: s.businessProfileId,
            durationSeconds: 5,
            boosted: false,
            seen: false,
            offers: s.offers,
            shop: s.shop,
            createdAt: s.createdAt,
            // The business rail uses the Unix epoch for missing dates.
            expiresAt: s.expiresAt.millisecondsSinceEpoch > 0
                ? s.expiresAt
                : null,
            durationSecondsProvided: null,
            postedBy: int.tryParse(s.userId),
          ),
        )
        .toList(),
  );
}
