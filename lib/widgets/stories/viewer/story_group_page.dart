// =============================================================================
// AZAMAN — STORY VIEWER: GROUP PAGE
//
// ONE creator's stories inside the viewer's PageView (Overhaul 05 §4).
// Owns its playback controller and a bounded media map (index ± 1). Only the
// ACTIVE page advances and marks views; inactive pages pause their media and
// stop progressing. The shell forwards gesture outcomes through
// [StoryPageHandle]; no GlobalKeys, no cross-page state.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:video_player/video_player.dart';

import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/experience/gateways/story_gateway.dart';
import 'package:azaman/experience/motion/az_identity_morph.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/models/pending_story.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/notifications/notification_row.dart'
    show notificationTimeAgo;
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/story_ring.dart';
import 'package:azaman/widgets/stories/product/story_product_now.dart';
import 'package:azaman/widgets/stories/product/story_product_box.dart';
import 'package:azaman/widgets/stories/product/story_product_sheet.dart';
import 'package:azaman/widgets/stories/story_audience.dart';
import 'package:azaman/widgets/stories/viewer/story_chrome_region.dart';
import 'package:azaman/widgets/stories/viewer/story_interaction_bar.dart';
import 'package:azaman/widgets/stories/viewer/story_pending_note.dart';
import 'package:azaman/widgets/stories/viewer/story_media_controller.dart';
import 'package:azaman/widgets/stories/viewer/story_own_controls.dart';
import 'package:azaman/widgets/stories/viewer/story_playback_controller.dart';
import 'package:azaman/widgets/stories/viewer/story_product_tray.dart';
import 'package:azaman/widgets/stories/viewer/story_progress_bar.dart';
import 'package:azaman/widgets/stories/viewer/story_shop_action.dart';

/// Gesture outcomes the shell forwards to the ACTIVE page. Implemented by
/// the page state; registered through [StoryGroupPage.onHandleReady].
abstract interface class StoryPageHandle {
  /// The story this page is currently showing (used by the details sheet).
  StoryItem currentStory();

  void tap(bool rightSide);
  void holdStart();
  void holdEnd();
  void pinch(double scale);
  void pinchEnd();

  /// Pause/resume for modal layers above the viewer (details sheet, profile
  /// route) — a distinct reason from finger-hold so they never cancel out.
  void sheetPause();
  void sheetResume();
}

class StoryGroupPage extends ConsumerStatefulWidget {
  const StoryGroupPage({
    super.key,
    required this.group,
    required this.myIndex,
    required this.activeIndex,
    required this.dismissProgress,
    required this.initialItem,
    required this.onComplete,
    required this.onRewindPast,
    required this.onHandleReady,
    required this.onHandleRemoved,
    this.heroTag,
    this.eventVenue,
  });

  final StoryGroup group;
  final int myIndex;

  /// The shell's active-creator index; this page is live iff it matches
  /// [myIndex].
  final ValueListenable<int> activeIndex;

  /// Shell dismiss drag progress 0..1 for the shrink-away effect.
  final ValueListenable<double> dismissProgress;

  final int initialItem;
  final VoidCallback onComplete;
  final VoidCallback onRewindPast;

  /// Handle registration so the shell can forward arbiter outcomes without
  /// GlobalKey reach-in.
  final void Function(int index, StoryPageHandle handle) onHandleReady;
  final void Function(int index, StoryPageHandle handle) onHandleRemoved;

  /// Legacy Hero tag (marketplace passes its ring tag); otherwise the
  /// canonical story identity tag is used.
  final String? heroTag;

  /// Only supplied for a poster opened from Stay or Marketplace.
  final StoryShopBrand? eventVenue;

  @override
  ConsumerState<StoryGroupPage> createState() => _StoryGroupPageState();
}

class _StoryGroupPageState extends ConsumerState<StoryGroupPage>
    with SingleTickerProviderStateMixin
    implements StoryPageHandle {
  late final StoryPlaybackController _playback;
  final Map<int, StoryMediaController> _media = {};

  /// Videos not fetched yet: they wait for a tap on mobile data.
  final Set<int> _waiting = {};
  bool _holdingForTap = false;
  double _zoom = 1;

  /// A story can be pinched larger, so it is asked for at twice the screen.
  double get _pictureWidth => MediaQuery.sizeOf(context).width * 2;

  /// The story index whose caption reveal holds playback, if any.
  int? _revealHeldForStory;

  /// True while an unposted story of the member's own holds playback.
  bool _waitingForDecision = false;

  /// The reply field is open.
  bool _replying = false;

  /// The server is being asked to delete the story on screen.
  bool _deleting = false;

  StoryShopBrand? get _venue {
    final venue = widget.eventVenue;
    final stories = widget.group.stories;
    if (venue == null ||
        venue.id.isEmpty ||
        stories.length != 1 ||
        stories.single.isProduct ||
        stories.single.linkedBizId != venue.id) {
      return null;
    }
    return venue;
  }

  bool get _isActive => widget.activeIndex.value == widget.myIndex;

  @override
  void initState() {
    super.initState();
    _playback = StoryPlaybackController(
      vsync: this,
      group: widget.group,
      onGroupComplete: widget.onComplete,
      onGroupRewindPast: widget.onRewindPast,
    )..addListener(_onPlaybackChanged);
    widget.activeIndex.addListener(_onActiveChanged);
    widget.onHandleReady(widget.myIndex, this);
    // start() notifies the playback listener synchronously, whose
    // _ensureMedia precaches images (a MediaQuery dependency) — that must
    // not happen inside initState. Same for the initial activation pass:
    // both are deferred to the first frame, which is also when the media
    // actually becomes visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.group.stories.any((s) => s.pending != null)) {
        ref.listenManual(storyOutboxProvider, (_, __) => _holdIfUnposted());
      }
      _playback.start(initialIndex: widget.initialItem);
      _onActiveChanged();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A person opening a specific event needs time to read the dates and
    // visit the venue. Do not pop the poster after the story timer expires.
    _playback.waitsForPerson =
        _venue != null || MediaQuery.accessibleNavigationOf(context);
  }

  @override
  void dispose() {
    widget.onHandleRemoved(widget.myIndex, this);
    widget.activeIndex.removeListener(_onActiveChanged);
    _playback.dispose();
    for (final m in _media.values) {
      m.dispose();
    }
    _media.clear();
    super.dispose();
  }

  void _onActiveChanged() {
    _playback.setActive(_isActive);
    if (_isActive) {
      _ensureMedia(_playback.index);
      _media[_playback.index]?.play();
      _markViewed();
    } else {
      if (_replying) FocusManager.instance.primaryFocus?.unfocus();
      for (final m in _media.values) {
        m.pause();
      }
    }
  }

  void _onReplying(bool open) {
    setState(() => _replying = open);
    open
        ? _playback.hold(PauseReason.reply)
        : _playback.release(PauseReason.reply);
  }

  void _onPlaybackChanged() {
    // WORKSTREAM F2 — a caption reveal hold never leaks across stories:
    // the reveal state is per-story (the block is keyed), and the hold is
    // released here, on the index change, while the page is active.
    if (_revealHeldForStory != null && _revealHeldForStory != _playback.index) {
      _revealHeldForStory = null;
      _playback.release(PauseReason.captionReveal);
    }
    _holdIfUnposted();
    final i = _playback.index;
    _ensureMedia(i);
    _ensureMedia(i + 1);
    _ensureMedia(i - 1);
    for (final e in _media.entries.toList()) {
      if ((e.key - i).abs() > 1) {
        e.value.dispose();
        _media.remove(e.key);
        _waiting.remove(e.key);
      }
    }
    _holdWhileWaiting();
    if (_playback.item.isProduct) {
      _fetchAhead(_playback.item, _playback.part + 1);
      _followVideo(_playback.part);
    }
    if (_isActive) {
      _replying || _playback.isStopped || _playback.part > 0
          ? _media[i]?.pause()
          : _media[i]?.play();
      _markViewed();
    }
    setState(() {}); // page-local rebuild: media/caption/header swap only
  }

  /// The story stands still while its video waits for a tap.
  void _holdWhileWaiting() {
    final waits = _playback.part == 0 && _waiting.contains(_playback.index);
    if (waits == _holdingForTap) return;
    _holdingForTap = waits;
    waits
        ? _playback.hold(PauseReason.waitingForTap)
        : _playback.release(PauseReason.waitingForTap);
  }

  void _playWaiting() {
    final i = _playback.index;
    if (_waiting.remove(i)) _prepare(i, _media[i]!);
    _holdWhileWaiting();
    setState(() {});
  }

  /// The part that was on screen, to know when it changes.
  int _shownPart = 0;

  /// A video leads what it sells: it stops for the pictures after it, and
  /// starts again when somebody goes back to it.
  void _followVideo(int part) {
    if (part == _shownPart) return;
    final back = part == 0;
    _shownPart = part;
    final media = _media[_playback.index];
    if (media == null || !media.isVideo) return;
    back
        ? media.video?.seekTo(Duration.zero)
        : _playback.release(PauseReason.buffering);
  }

  /// The next product's picture is ready before it is shown.
  final Set<String> _ahead = {};
  void _fetchAhead(StoryItem story, int part) {
    if (part >= story.parts) return;
    final url = story.partPicture(part);
    if (url.isEmpty || isArtUrl(url) || !_ahead.add(url)) return;
    precacheImage(
      _picture(url),
      context,
      onError: (_, _) {}, // it says so itself when it is shown
    );
  }

  ImageProvider _picture(String url) => ref.read(storyPictureProvider)(
    url,
    _pictureWidth * MediaQuery.devicePixelRatioOf(context),
    less: ref.read(fetchLessProvider),
  );

  /// A story that needs the member's decision does not run past them.
  void _holdIfUnposted() {
    final id = _playback.item.pending?.id;
    final waiting =
        id != null &&
        ref.read(storyOutboxProvider).find(id)?.stage ==
            PendingStoryStage.notPosted;
    if (waiting == _waitingForDecision) return;
    _waitingForDecision = waiting;
    waiting
        ? _playback.hold(PauseReason.unposted)
        : _playback.release(PauseReason.unposted);
  }

  void _markViewed() {
    // The server does not know a story that is still on its way.
    if (_playback.item.pending != null) return;
    // Deduped inside the gateway; the POST is fire-and-forget (existing
    // notifier swallows errors) and never blocks playback.
    ref.read(storyGatewayProvider).markViewed(_playback.item.id);
  }

  void _ensureMedia(int i) {
    if (i < 0 || i >= widget.group.stories.length || _media.containsKey(i)) {
      return;
    }
    final less = ref.read(fetchLessProvider);
    final controller = StoryMediaController(
      widget.group.stories[i],
      less: less,
      onVideoReady: (duration) {
        if (i == _playback.index) _playback.setDuration(duration);
      },
      onBuffering: (buffering) {
        if (i != _playback.index || _playback.part > 0) return;
        buffering
            ? _playback.hold(PauseReason.buffering)
            : _playback.release(PauseReason.buffering);
      },
    );
    _media[i] = controller;
    if (less && controller.isVideo) {
      _waiting.add(i);
      return;
    }
    _prepare(i, controller);
  }

  void _prepare(int i, StoryMediaController controller) {
    controller.prepare().then((_) {
      if (!mounted) return;
      if (i == _playback.index &&
          controller.isVideo &&
          controller.video != null) {
        if (_isActive && _playback.part == 0) controller.play();
      }
    });
    // A picture on this phone needs no fetching ahead.
    if (widget.group.stories[i].pending != null) return;
    if (!controller.isVideo && mounted) {
      // Neighbour prefetch without a context-dependent controller API.
      final picture = controller.imageProvider(
        _pictureWidth * MediaQuery.devicePixelRatioOf(context),
      );
      if (picture != null) {
        precacheImage(picture, context, onError: (_, _) {});
      }
    }
  }

  // ── StoryPageHandle: forwarded by the shell's arbiter ─────────────────────

  @override
  StoryItem currentStory() => _playback.item;

  @override
  void tap(bool rightSide) {
    // A tap beside the open reply field closes it; the words stay.
    if (_replying) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    rightSide ? _playback.next() : _playback.previous();
  }

  @override
  void holdStart() => _playback.hold(PauseReason.hold);

  @override
  void holdEnd() => _playback.release(PauseReason.hold);

  @override
  void pinch(double scale) {
    // Images only — video zoom would desync from playback geometry.
    if (_media[_playback.index]?.isVideo ?? true) return;
    _playback.hold(PauseReason.zoom);
    setState(() => _zoom = scale.clamp(1.0, 3.0));
  }

  @override
  void pinchEnd() {
    if (!_playback.isPaused && _zoom == 1) return;
    setState(() => _zoom = 1);
    _playback.release(PauseReason.zoom);
  }

  @override
  void sheetPause() => _playback.hold(PauseReason.sheet);

  @override
  void sheetResume() => _playback.release(PauseReason.sheet);

  // ── What it sells ──────────────────────────────────────────────────────────

  bool _choosing = false;

  /// The story waits while the choices, or a page they opened, are up.
  Future<void> _openProduct(StoryProductNow selling) async {
    if (_choosing) return;
    _choosing = true;
    AzamanHaptics.selection();
    _playback.hold(PauseReason.sheet);
    try {
      await openStoryProduct(
        context,
        ref,
        storyId: _playback.item.id,
        brand: selling.brand,
        item: selling.item,
      );
    } finally {
      _choosing = false;
      if (mounted) _playback.release(PauseReason.sheet);
    }
  }

  bool _videoPlays(StoryMediaController? media) =>
      _playback.part == 0 &&
      (media?.isVideo ?? false) &&
      media!.ready &&
      media.video != null;

  /// The product in its box, on its ground. A video that sells plays inside
  /// the box: whatever it is made of, a product is known at first glance.
  List<Widget> _product(
    StoryItem item,
    StoryProductNow selling,
    StoryMediaController? media,
    VoidCallback? open,
  ) {
    final part = _playback.part;
    final film = part == 0 && (media?.isVideo ?? false);
    // A video has no still of its own here; the product's picture gives the
    // ground its colour.
    final url = film ? selling.item.imageUrl ?? '' : item.partPicture(part);
    final photo = url.isEmpty || isArtUrl(url) ? null : _picture(url);
    final safe = MediaQuery.paddingOf(context);
    final said = !_replying && (item.captionText?.isNotEmpty ?? false);
    return [
      StoryProductGround(image: photo),
      Padding(
        // Between the header and the words with the reply field.
        padding: EdgeInsets.only(
          top: safe.top + 80,
          bottom: safe.bottom + (said ? 128 : 80),
        ),
        child: AnimatedScale(
          scale: _zoom,
          duration: AzMotion.duration(context, MotionTokens.standard),
          curve: MotionTokens.enter,
          child: StoryProductBox(
            key: ValueKey('story-product-box-${item.id}-$part'),
            item: selling.item,
            image: photo,
            original: photo == null
                ? null
                : ResizeImage(
                    CachedNetworkImageProvider(url),
                    width:
                        (_pictureWidth * MediaQuery.devicePixelRatioOf(context))
                            .round(),
                  ),
            media: film
                ? _film(media!)
                : azArtFromUrl(url, fit: BoxFit.contain),
            label: selling.spoken,
            onTap: film && !_videoPlays(media) ? null : open,
            onNext: selling.at < selling.of ? _playback.next : null,
            onBefore: selling.at > 1 ? _playback.previous : null,
          ),
        ),
      ),
    ];
  }

  Widget _film(StoryMediaController media) {
    final video = media.video;
    return ColoredBox(
      color: Colors.black,
      child: _waiting.contains(_playback.index)
          ? StoryChromeRegion(child: _TapToPlay(onTap: _playWaiting))
          : media.hasError
          ? const _MediaErrorState()
          : !media.ready || video == null
          ? const _MediaLoadingState()
          : FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: video.value.size.width,
                height: video.value.size.height,
                child: VideoPlayer(video),
              ),
            ),
    );
  }

  // ── Report and block ───────────────────────────────────────────────────────

  /// The story waits while the menu, or anything it opens, is up. Once the
  /// author is blocked there is nothing left of theirs to watch.
  Future<void> _openSafetyMenu() async {
    final item = _playback.item;
    final author = widget.group;
    _playback.hold(PauseReason.sheet);
    final muted = author.muted;
    var changeMute = false;
    final outcome = await showSafetyMenu(
      context,
      target: ReportTarget(
        item.linkedBizId == null
            ? ReportTargetType.story
            : ReportTargetType.businessStory,
        item.id,
      ),
      reportWhat: 'this story',
      person: author.authorId <= 0
          ? null
          : SafetyPerson(
              id: author.authorId,
              name: author.authorUsername,
              avatarUrl: author.authorAvatarUrl,
            ),
      extras: [
        if (muted != null)
          SafetyMenuExtra(
            id: 'mute-stories',
            icon: muted
                ? HugeIconsStroke.notification01
                : HugeIconsStroke.notificationOff01,
            label:
                '${muted ? 'Unmute' : 'Mute'} '
                "${author.authorUsername}'s stories",
            onChosen: () => changeMute = true,
          ),
      ],
    );
    if (!mounted) return;
    if (changeMute) return _setMuted(!muted!);
    if (outcome == SafetyOutcome.blocked) {
      await Navigator.of(context).maybePop();
      return;
    }
    _playback.release(PauseReason.sheet);
  }

  /// Leaves the viewer once the server keeps the change: somebody who mutes a
  /// person has seen enough of them.
  Future<void> _setMuted(bool muted) async {
    final author = widget.group;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text, AzMessageKind kind) {
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(azMessage(text, kind: kind));
      }
    }

    try {
      await container
          .read(storyActionsProvider)
          .mute(author.authorId, muted: muted);
    } on StoryActionFailure catch (e) {
      say(e.message, AzMessageKind.problem);
      if (mounted) _playback.release(PauseReason.sheet);
      return;
    }
    if (container.exists(storyFeedProvider)) {
      container
          .read(storyFeedProvider.notifier)
          .settleMuted(author.authorId, muted: muted);
    }
    say(
      muted
          ? "${author.authorUsername}'s stories are muted. They stay at the "
                'end of the row.'
          : "${author.authorUsername}'s stories are back in the row.",
      AzMessageKind.done,
    );
    if (mounted) await Navigator.of(context).maybePop();
  }

  // ── My own story ───────────────────────────────────────────────────────────

  /// The server's id for [item], or null while the server does not have it.
  String? _serverId(StoryItem item) {
    final pending = item.pending;
    if (pending == null) return item.id;
    return ref.watch(storyOutboxProvider).find(pending.id)?.storyId;
  }

  Future<void> _openOwnMenu(String storyId) async {
    _playback.hold(PauseReason.sheet);
    void asking(bool now) {
      if (mounted) setState(() => _deleting = now);
    }

    final gone = await showOwnStoryMenu(
      context,
      storyId: storyId,
      onDeleting: asking,
    );
    if (!mounted) return;
    if (gone) {
      await Navigator.of(context).maybePop();
      return;
    }
    _playback.release(PauseReason.sheet);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final item = _playback.item;
    final media = _media[_playback.index];
    final travel = AzMotion.of(context).travel;
    final isMine =
        '${item.postedBy ?? widget.group.authorId}' ==
        ref.watch(authProvider.select((a) => a.user?.id))?.toString();
    final ownId = isMine ? _serverId(item) : null;

    final selling = item.isProduct
        ? StoryProductNow.at(
            item,
            _playback.part,
            ref.watch(storyShopProvider(item.id)).valueOrNull,
          )
        : null;
    final under = selling == null
        ? '${_playback.index + 1} of ${widget.group.stories.length}'
        : selling.lineUnder(widget.group.authorUsername);
    // When it was posted. A product's line has its price to say instead,.
    final posted = selling != null || item.pending != null
        ? null
        : notificationTimeAgo(item.createdAt, DateTime.now());
    final small = AzText.caption.copyWith(
      color: Colors.white.withValues(alpha: selling == null ? 0.7 : 0.85),
    );
    final openProduct = selling != null && selling.opens
        ? () => _openProduct(selling)
        : null;

    return ValueListenableBuilder<double>(
      valueListenable: widget.dismissProgress,
      builder: (context, dismiss, child) =>
          Transform.scale(scale: 1 - 0.15 * dismiss, child: child),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // What a screen reader says of the story, and the moves that are
          // otherwise only touches.
          Semantics(
            key: const ValueKey('story-spoken'),
            container: true,
            liveRegion: _isActive,
            label: [
              '${selling != null
                  ? 'Something for sale'
                  : item.mediaType == 'VIDEO'
                  ? 'Video'
                  : 'Photo'} from ${widget.group.authorUsername}',
              if (item.forCloseFriends) 'for close friends',
              if (posted != null)
                posted
                    .replaceFirst(' h ', ' hours ')
                    .replaceFirst(' d ', ' days '),
              '${_playback.index + 1} of ${widget.group.stories.length}',
            ].join(', '),
            customSemanticsActions: {
              const CustomSemanticsAction(label: 'Next'): _playback.next,
              const CustomSemanticsAction(label: 'Previous'):
                  _playback.previous,
              if (_playback.isStopped)
                const CustomSemanticsAction(label: 'Play'): holdEnd
              else
                const CustomSemanticsAction(label: 'Pause'): holdStart,
            },
            child: const SizedBox.expand(),
          ),
          if (selling != null)
            ..._product(item, selling, media, openProduct)
          else
            RepaintBoundary(
              child: Center(
                child: media == null
                    ? const _MediaLoadingState()
                    : _waiting.contains(_playback.index)
                    ? StoryChromeRegion(child: _TapToPlay(onTap: _playWaiting))
                    : media.hasError
                    ? const _MediaErrorState()
                    : !media.ready
                    ? const _MediaLoadingState()
                    // AnimatedScale tracks the pinch and springs back
                    // to 1x on release; reduced motion collapses the
                    // duration to zero (AzMotion.duration).
                    : AnimatedScale(
                        scale: _zoom,
                        duration: AzMotion.duration(
                          context,
                          MotionTokens.standard,
                        ),
                        curve: MotionTokens.enter,
                        child: media.isVideo && media.video != null
                            ? AspectRatio(
                                aspectRatio: media.video!.value.aspectRatio,
                                child: VideoPlayer(media.video!),
                              )
                            : item.pending != null
                            ? _PendingPicture(story: item.pending!)
                            : AzamanNetworkImage(
                                imageUrl: item.mediaUrl,
                                fit: BoxFit.contain,
                                requestWidth: _pictureWidth,
                                placeholder: (_, __) =>
                                    Container(color: Colors.black),
                                errorWidget: (_, __, ___) =>
                                    const _MediaErrorState(),
                              ),
                      ),
              ),
            ),
          // The ground of a product is dark enough for words as it is.
          if (selling == null)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black54,
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black54,
                  ],
                  stops: [0.0, 0.2, 0.7, 1.0],
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                if (_venue == null || item.mediaType == 'VIDEO')
                  StoryProgressBar(
                    count: widget.group.stories.length,
                    index: _playback.index,
                    progress: _playback.progress,
                    boosted: item.boosted,
                    parts: (i) => widget.group.stories[i].parts,
                    part: _playback.part,
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AzSpace.lg,
                    vertical: AzSpace.sm,
                  ),
                  child: Row(
                    children: [
                      travel
                          ? Hero(
                              tag:
                                  widget.heroTag ??
                                  AzIdentityTag.story(widget.group.authorId),
                              child: _ring(),
                            )
                          : _ring(),
                      const SizedBox(width: AzSpace.sm),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  personLabel(
                                    widget.group.authorUsername,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AzText.label.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  // A product says only what is worth saying;
                                  // the line at the top counts its pieces.
                                  if (under != null)
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            under,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: small,
                                          ),
                                        ),
                                        if (posted != null)
                                          Flexible(
                                            child: Text(
                                              ' · $posted',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: small,
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            if (item.forCloseFriends) ...[
                              const SizedBox(width: AzSpace.sm),
                              MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.3,
                                child: const StoryCloseMark(words: true),
                              ),
                            ],
                            if (item.boosted) ...[
                              const SizedBox(width: AzSpace.sm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amberAccent.withValues(
                                    alpha: 0.2,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      HugeIconsSolid.flash,
                                      color: Colors.amberAccent,
                                      size: 12,
                                    ),
                                    SizedBox(width: 2),
                                    Text(
                                      'BOOSTED',
                                      style: TextStyle(
                                        color: Colors.amberAccent,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!isMine)
                        StoryChromeRegion(
                          child: IconButton(
                            key: const ValueKey('story-more'),
                            tooltip: 'Report or block',
                            icon: const Icon(
                              HugeIconsStroke.moreVertical,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: _openSafetyMenu,
                          ),
                        ),
                      if (ownId != null)
                        StoryChromeRegion(
                          child: IconButton(
                            key: const ValueKey('story-own-more'),
                            tooltip: 'Story options',
                            icon: const Icon(
                              HugeIconsStroke.moreVertical,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: _deleting
                                ? null
                                : () => _openOwnMenu(ownId),
                          ),
                        ),
                      // WORKSTREAM J — the close button is CHROME. The
                      // arbiter's raw opaque Listener spans the whole
                      // viewer and the header was never marked, so a
                      // close tap ALSO fired right-zone story navigation:
                      // mid-group it silently advanced the underlying
                      // group (the next story started and was marked
                      // viewed during the pop), and on the last story it
                      // raced the button's own maybePop. Marking the
                      // button hands the pointer to the chrome entirely
                      // (the F2 pattern) — one tap, one pop.
                      StoryChromeRegion(
                        child: IconButton(
                          tooltip: 'Close stories',
                          icon: const Icon(
                            HugeIconsStroke.cancel01,
                            color: Colors.white,
                            size: 22,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // ── WORKSTREAM F2 — the bottom block ──────────────────────────────
          //
          // The caption, the store/market CTA and the interaction bar are
          // ONE bottom-anchored column, in that order — the caption gets
          // its own predictable space directly above the CTA, the CTA is
          // NEVER covered (it is a sibling above the bar, not a floating
          // Positioned guessing the bar's height), and the whole block
          // adapts to small devices and large text scales instead of
          // hard-coding offsets that collide.
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.viewInsetsOf(context).bottom,
            child: SafeArea(top: false, child: _below(item, ownId, selling)),
          ),
          if (_deleting)
            const Positioned.fill(
              child: StoryChromeRegion(child: StoryDeletingVeil()),
            ),
        ],
      ),
    );
  }

  /// Everything under the story. It is CHROME: its buttons are never story
  /// tap-zones, its scrollable never dismisses the viewer. A story that sells
  /// something has no shop card here: tapping the product opens what can be
  /// done with it.
  Widget _below(StoryItem item, String? ownId, StoryProductNow? selling) =>
      StoryChromeRegion(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A shared product's link lives in the caption; the
            // viewer shows the author's words (if any) and renders
            // the link as the "open product" tray below, never raw
            // URL text (StoryProductLink on StoryItem).
            if (!_replying && (item.captionText?.isNotEmpty ?? false))
              // Keyed by the story: the reveal state never leaks
              // from one story into the next.
              _StoryCaptionBlock(
                key: ValueKey('story-caption-${item.id}'),
                caption: item.captionText!,
                eventPoster: _venue != null,
                // Reading the full caption holds the story (the
                // same OR-ed pause grammar as the sheet) so it
                // never auto-advances mid-read; collapsing resumes.
                onPause: () {
                  _revealHeldForStory = _playback.index;
                  _playback.hold(PauseReason.captionReveal);
                },
                onResume: () {
                  _revealHeldForStory = null;
                  _playback.release(PauseReason.captionReveal);
                },
              ),
            if (item.linkedBizId != null && selling == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                child: StoryShopAction(
                  key: ValueKey('story-shop-${item.id}'),
                  storyId: item.id,
                  bizId: item.linkedBizId!,
                  eventVenue: _venue,
                  onPause: () => _playback.hold(PauseReason.sheet),
                  onResume: () => _playback.release(PauseReason.sheet),
                ),
              ),
            // A product shared to a PERSONAL story (never attributed
            // to the shop, so linkedBizId stays null): the only
            // product affordance is "open product", never a payment.
            if (item.linkedBizId == null && item.productRoute != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                child: StoryProductTray(
                  route: item.productRoute!,
                  onPause: () => _playback.hold(PauseReason.sheet),
                  onResume: () => _playback.release(PauseReason.sheet),
                ),
              ),
            if (ownId != null)
              StoryViewsChip(
                key: ValueKey('story-views-$ownId'),
                storyId: ownId,
                onPause: () => _playback.hold(PauseReason.sheet),
                onResume: () => _playback.release(PauseReason.sheet),
              ),
            if (item.pending != null)
              StoryPendingNote(
                key: ValueKey('story-pending-${item.id}'),
                story: item.pending!,
                onAsking: (asking) => asking
                    ? _playback.hold(PauseReason.sheet)
                    : _playback.release(PauseReason.sheet),
                onDiscarded: () => Navigator.of(context).maybePop(),
              ),
            StoryInteractionBar(
              key: ValueKey('story-reply-${item.id}'),
              story: item,
              authorName: widget.group.authorUsername,
              authorId: widget.group.authorId,
              onFocusChanged: _onReplying,
            ),
          ],
        ),
      );

  Widget _ring() => StoryRing(
    avatarUrl: widget.group.authorAvatarUrl,
    // The viewer's own progress UI is authoritative here — a ring built
    // from the opening snapshot would go stale mid-view (viewed dots
    // never flip while watching). Plain border, current behavior.
    counts: const StoryRingCounts.empty(),
    isBoosted: false,
    size: 36,
  );
}

/// The member's own picture, straight from this phone.
class _PendingPicture extends StatelessWidget {
  const _PendingPicture({required this.story});

  final PendingStory story;

  @override
  Widget build(BuildContext context) {
    final picture = story.picture;
    if (picture == null) return const _MediaErrorState();
    return Image(
      image: picture,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const _MediaErrorState(),
    );
  }
}

class _MediaLoadingState extends StatelessWidget {
  const _MediaLoadingState();

  @override
  Widget build(BuildContext context) =>
      const Center(child: AzTurning(size: 28, color: Colors.white70));
}

/// In place of a video that is not fetched until it is asked for.
class _TapToPlay extends StatelessWidget {
  const _TapToPlay({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Play video. It uses mobile data.',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      key: const ValueKey('story-tap-to-play'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsSolid.play, color: Colors.white, size: 52),
            SizedBox(height: 10),
            Text(
              'Tap to play',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MediaErrorState extends StatelessWidget {
  const _MediaErrorState();

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.black12,
    child: const Center(
      child: Icon(
        HugeIconsStroke.imageNotFound01,
        color: Colors.white30,
        size: 48,
      ),
    ),
  );
}

// ── WORKSTREAM F2 — the bounded, revealable story caption block ─────────────
//
// The caption gets its OWN predictable space in the bottom block (never a
// floating overlay guessing the CTA's position). Long captions (> ~20
// words) truncate with a "See more" affordance; the full reveal is
// bounded (never more than a third of the viewport) and scrollable, and
// collapses back with "Show less". The TRUNCATED caption still carries
// the FULL text to semantics — the visual ellipsis never discards the
// caption from the a11y tree (the Text's semantics label is the whole
// string; the affordance is a separate labelled button).
class _StoryCaptionBlock extends StatefulWidget {
  const _StoryCaptionBlock({
    super.key,
    required this.caption,
    required this.eventPoster,
    required this.onPause,
    required this.onResume,
  });

  final String caption;
  final bool eventPoster;

  /// Playback holds while the full reveal is open, and resumes on
  /// collapse — the same OR-ed pause grammar the sheet uses.
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  State<_StoryCaptionBlock> createState() => _StoryCaptionBlockState();
}

class _StoryCaptionBlockState extends State<_StoryCaptionBlock> {
  /// The brief's ~20-word threshold for the "See more" reveal.
  static const int _revealWordThreshold = 20;

  /// The full reveal never occupies more than a third of the viewport —
  /// the CTA and the reply bar stay reachable on every device.
  static const double _revealMaxViewportFraction = 1 / 3;

  bool _expanded = false;

  bool get _isLong =>
      widget.caption.trim().split(RegExp(r'\s+')).length > _revealWordThreshold;

  // NOTE: the block NEVER releases from dispose — notifying listeners
  // during element teardown is unsafe ("deactivated widget's ancestor").
  // A hold that outlives the block is released by the PAGE on the story
  // index change (see _onPlaybackChanged), and one that outlives the page
  // dies with the controller. The block only holds/releases on its OWN
  // live affordance toggles, which always run with the tree stable.

  Widget _affordance(String label, IconData icon, VoidCallback onTap) =>
      SizedBox(
        height: 48,
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(
            icon,
            size: 14,
            color: Colors.white.withValues(alpha: 0.7),
          ),
          label: Text(
            label,
            style: AzText.caption.copyWith(
              color: Colors.white.withValues(alpha: 0.7),
              fontWeight: FontWeight.w600,
            ),
          ),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
            alignment: Alignment.centerLeft,
            foregroundColor: Colors.white.withValues(alpha: 0.7),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final style = AzText.bodyL.copyWith(
      color: Colors.white,
      shadows: const [Shadow(blurRadius: 8, color: Colors.black54)],
    );

    // The title, venue and GMT times span several lines even when they
    // contain very few words. Keep the action reachable at large type.
    if (widget.eventPoster) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.xl,
          0,
          AzSpace.xl,
          AzSpace.sm,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                MediaQuery.sizeOf(context).height * _revealMaxViewportFraction,
          ),
          child: SingleChildScrollView(
            child: personLabel(widget.caption, style: style),
          ),
        ),
      );
    }
    if (!_isLong) {
      // Short caption: whole text, own bounded space above the CTA.
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.xl,
          0,
          AzSpace.xl,
          AzSpace.sm,
        ),
        child: personLabel(widget.caption, style: style),
      );
    }

    if (!_expanded) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.xl,
          0,
          AzSpace.xl,
          AzSpace.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            personLabel(
              widget.caption,
              style: style,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            _affordance('See more', HugeIconsStroke.arrowDown01, () {
              widget.onPause();
              setState(() => _expanded = true);
            }),
          ],
        ),
      );
    }

    // Full reveal: bounded to a third of the viewport, scrollable, and
    // collapsible — the CTA below stays reachable on every device and
    // at every text scale.
    final maxHeight =
        MediaQuery.sizeOf(context).height * _revealMaxViewportFraction;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AzSpace.xl, 0, AzSpace.xl, AzSpace.sm),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              personLabel(widget.caption, style: style),
              _affordance('Show less', HugeIconsStroke.arrowUp01, () {
                setState(() => _expanded = false);
                widget.onResume();
              }),
            ],
          ),
        ),
      ),
    );
  }
}
