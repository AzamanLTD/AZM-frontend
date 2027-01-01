// =============================================================================
// AZAMAN — STORY VIEWER: SCREEN + SHELL
//
// Replaces the single-controller viewer (Overhaul 05 §5). The public opener
// keeps the exact existing signature — callers (friends hub, messages hub,
// marketplace) are untouched. The shell owns: horizontal creator paging
// (PageView under the gesture arbiter), vertical dismiss, and the details
// sheet gate. Per-creator playback lives in StoryGroupPage.
//
// Motion: page slides use MotionTokens.spatial, dismiss spring-back uses
// MotionTokens.exit; under reduced motion every duration collapses to zero
// via AzMotion and Heroes are skipped entirely.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/experience/gateways/story_gateway.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart'
    show storyExpiryClockProvider;
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/stories/viewer/story_details_sheet.dart';
import 'package:azaman/widgets/stories/viewer/story_gesture_arbiter.dart';
import 'package:azaman/widgets/stories/viewer/story_group_page.dart';
import 'package:azaman/widgets/stories/viewer/story_interaction_bar.dart';

class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({
    super.key,
    required this.groups,
    this.initialGroupIndex = 0,
    this.heroTag,
    this.eventVenue,
  });

  final List<StoryGroup> groups;
  final int initialGroupIndex;
  final String? heroTag;

  /// Only supplied for a poster opened from Stay or Marketplace.
  final StoryShopBrand? eventVenue;

  /// Same container-transform open as the legacy viewer (fade + scale-up),
  /// collapsing to an instant switch under reduced motion.
  static Future<void> open(
    BuildContext context, {
    required List<StoryGroup> groups,
    int initialGroupIndex = 0,
    String? heroTag,
    StoryShopBrand? eventVenue,
  }) {
    final duration = AzMotion.duration(context, MotionTokens.emphasized);
    return Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        opaque: true,
        pageBuilder: (_, __, ___) => StoryViewerScreen(
          groups: groups,
          initialGroupIndex: initialGroupIndex,
          heroTag: heroTag,
          eventVenue: eventVenue,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: MotionTokens.enter,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends ConsumerState<StoryViewerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late PageController _pages;
  late List<StoryGroup> _groups;
  late final DateTime Function() _now;
  Timer? _expiry;
  int? _heroIndex;
  StoryItem? _resumeItem;
  late ValueNotifier<int> _active;
  final ValueNotifier<double> _dismiss = ValueNotifier(0); // 0..1
  final Map<int, StoryPageHandle> _pageHandles = {};
  late final AnimationController _dismissAnim;

  @override
  void initState() {
    super.initState();
    _now = ref.read(storyExpiryClockProvider);
    _groups = widget.groups;
    _heroIndex = widget.initialGroupIndex;
    _filterExpired(initial: true);
    WidgetsBinding.instance.addObserver(this);
    _dismissAnim = AnimationController(
      vsync: this,
      duration: MotionTokens.standard,
    )..addListener(() => _dismiss.value = _dismissAnim.value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The OS may suspend timers while a reply is open. Recheck wall time
    // before another interaction rather than waiting for the old timer.
    if (state == AppLifecycleState.resumed && _groups.isNotEmpty) {
      _filterExpired();
    }
  }

  // A viewer can stay open across a deadline, including while paused on a
  // poster. Keep the active story by identity when an earlier one falls away.
  void _filterExpired({bool initial = false}) {
    _expiry?.cancel();
    final now = _now();
    final index = initial ? widget.initialGroupIndex : _active.value;
    final current = _pageHandles[index]?.currentStory();
    StoryItem? resume;
    final remaining = <StoryGroup>[];
    int? hero;
    var page = 0;
    var changed = false;
    for (var i = 0; i < _groups.length; i++) {
      final group = _groups[i];
      final visible = group.visibleAt(now);
      if (!identical(visible, group)) changed = true;
      if (visible == null) continue;
      if (i == _heroIndex) hero = remaining.length;
      if (i < index) page++;
      if (i == index && current != null) {
        final at = group.stories.indexOf(current);
        if (at >= 0) {
          resume = group.stories
              .skip(at)
              .where((story) => story.expiresAt?.isAfter(now) ?? true)
              .firstOrNull;
          if (resume == null) page++;
        }
      }
      remaining.add(visible);
    }
    final delay = untilStoryExpiry(remaining, now);
    if (delay != null) {
      _expiry = Timer(delay, () => _filterExpired());
    }
    if (!initial && !changed) return;
    if (page >= remaining.length) {
      // The last creator disappeared. Never go back to an earlier creator.
      remaining.clear();
      page = 0;
      _expiry?.cancel();
    }
    _resumeItem = resume;
    _heroIndex = hero;
    _groups = remaining;
    if (initial || page != index) {
      if (!initial) {
        _pages.removeListener(_onPageScroll);
        _pages.dispose();
        _active.dispose();
      }
      _pages = PageController(initialPage: page, keepPage: false)
        ..addListener(_onPageScroll);
      _active = ValueNotifier(page);
    }
    if (!initial) setState(() {});
  }

  void _onPageScroll() {
    final page = _pages.page;
    if (page == null) return;
    final rounded = page.round();
    // The active creator flips at the drag midpoint, not on release, so the
    // outgoing page's playback stops while it is still partially visible.
    if (rounded != _active.value && (page - rounded).abs() < 0.5) {
      _active.value = rounded;
    }
  }

  void _goToGroup(int i) {
    if (i < 0 || i >= _groups.length) {
      Navigator.of(context).maybePop();
      return;
    }
    final travel = AzMotion.of(context).travel;
    travel
        ? _pages.animateToPage(
            i,
            duration: MotionTokens.spatial,
            curve: MotionTokens.enter,
          )
        : _pages.jumpToPage(i);
  }

  void _verticalUpdate(double dy) {
    final h = MediaQuery.sizeOf(context).height;
    if (dy > 0 || _dismiss.value > 0) {
      // Pull down (or already dismissing) → grow dismiss progress.
      _dismiss.value = (_dismiss.value + dy / (h * 0.5)).clamp(0.0, 1.0);
    } else if (dy < -12 && _dismiss.value == 0) {
      _openDetails();
    }
  }

  void _verticalEnd(double velocity) {
    if (_dismiss.value == 0) return;
    final commit = _dismiss.value >= 0.35 || velocity > 900;
    if (commit) {
      Navigator.of(context).maybePop();
      return;
    }
    if (!AzMotion.of(context).travel) {
      _dismiss.value = 0; // reduced motion: settle instantly
      return;
    }
    _dismissAnim.value = _dismiss.value;
    _dismissAnim.animateTo(0, curve: MotionTokens.exit);
  }

  void _openDetails() {
    final handle = _pageHandles[_active.value];
    if (handle == null) return;
    final capabilities = ref.read(storyGatewayProvider).capabilities;
    // The sheet offers only capability-gated affordances; with the real
    // gateway neither viewers nor reactions exist, so the swipe-up is a
    // deliberate no-op rather than an empty sheet.
    if (!capabilities.contains(StoryCapability.viewers) &&
        !capabilities.contains(StoryCapability.react)) {
      return;
    }
    if (_groups.isEmpty) return;
    final group = _groups[_active.value];
    final user = ref.read(currentUserProvider).value;
    final currentUserId = int.tryParse(user?.id ?? '');
    handle.sheetPause();
    AzamanSheet.showPanel<void>(
      context,
      builder: (ctx, sc) => StoryDetailsSheet(
        story: handle.currentStory(),
        authorId: group.authorId,
        currentUserId: currentUserId ?? -1,
      ),
    ).whenComplete(() {
      if (mounted && _pageHandles.containsValue(handle)) handle.sheetResume();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    _pages.removeListener(_onPageScroll);
    _pages.dispose();
    _active.dispose();
    _dismiss.dispose();
    _dismissAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(storyDraftsProvider); // unsent replies live as long as this
    if (_groups.isEmpty) {
      if (ModalRoute.isCurrentOf(context) == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.isCurrentOf(context) == true) {
            Navigator.of(context).maybePop();
          }
        });
      }
      return const ColoredBox(color: Colors.black);
    }
    return Scaffold(
      backgroundColor: Colors.black,
      // The keyboard covers the picture instead of squeezing it; the page
      // lifts its own bottom block.
      resizeToAvoidBottomInset: false,
      body: ValueListenableBuilder<double>(
        valueListenable: _dismiss,
        builder: (context, dismiss, child) => Container(
          color: Colors.black.withValues(alpha: 1 - 0.6 * dismiss),
          child: child,
        ),
        child: StoryGestureArbiter(
          key: ObjectKey(_pages),
          pageController: _pages,
          callbacks: StoryGestureCallbacks(
            onTap: (right) => _pageHandles[_active.value]?.tap(right),
            onHoldStart: () => _pageHandles[_active.value]?.holdStart(),
            onHoldEnd: () => _pageHandles[_active.value]?.holdEnd(),
            onVerticalUpdate: _verticalUpdate,
            onVerticalEnd: _verticalEnd,
            onPinchScale: (scale) => _pageHandles[_active.value]?.pinch(scale),
            onPinchEnd: () => _pageHandles[_active.value]?.pinchEnd(),
          ),
          child: PageView.builder(
            controller: _pages,
            // NeverScrollable: the arbiter owns horizontal gestures and
            // forwards them through position.drag; the PageScrollPhysics
            // parent keeps the page snap on release.
            physics: const NeverScrollableScrollPhysics(
              parent: PageScrollPhysics(),
            ),
            itemCount: _groups.length,
            itemBuilder: (context, i) {
              final group = _groups[i];
              final resume = group.stories.indexWhere(
                (s) => identical(s, _resumeItem),
              );
              return StoryGroupPage(
                key: ObjectKey(group),
                group: group,
                eventVenue: widget.groups.length == 1
                    ? widget.eventVenue
                    : null,
                myIndex: i,
                activeIndex: _active,
                dismissProgress: _dismiss,
                initialItem: resume >= 0 ? resume : _firstUnseen(group),
                onComplete: () => _goToGroup(i + 1),
                onRewindPast: () => _goToGroup(i - 1),
                onHandleReady: (index, handle) => _pageHandles[index] = handle,
                onHandleRemoved: (index, handle) {
                  if (_pageHandles[index] == handle) _pageHandles.remove(index);
                },
                heroTag: i == _heroIndex ? widget.heroTag : null,
              );
            },
          ),
        ),
      ),
    );
  }

  int _firstUnseen(StoryGroup group) {
    final unposted = group.stories.indexWhere(
      (s) => s.pending != null && s.pending == group.unposted,
    );
    if (unposted >= 0) return unposted;
    final i = group.stories.indexWhere((s) => !s.seen);
    return i < 0 ? 0 : i;
  }
}
