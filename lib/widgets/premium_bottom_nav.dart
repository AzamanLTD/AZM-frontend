// =============================================================================
// AZAMAN — THE BOTTOM BAR
//
// One bubble with the launcher in the middle, which is the Home button:
//
//     (Work)   (  Chat   · launcher ·   Marketplace  )
//
// On Chat and on Marketplace the bar turns to the page it is on. The two are
// mirrors of each other, because Chat lives at the left of the bar and
// Marketplace at the right: the way back always points to where the bar is
// (owner, 25 Dec 2026; Agent's Brain 45).
//
//     Marketplace     ( < )  ( Marketplace )  ( cart )
//     Chat         ( people )  (  Chat  )  ( > )
//
// Coming back, the two buttons slide out of the mark.
//
// TASK-010 — scroll-reactive compression. `main.dart` feeds every vertical
// scroll in the app into [navScrollCompression]; the bar gets a little lower
// and a little lighter over the first 60% of travel.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/nav_page_focus.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/chat_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';
import 'package:azaman/widgets/liquid/liquid_engine.dart';
import 'package:azaman/widgets/navigation/nav_bubble.dart';
import 'package:azaman/widgets/navigation/nav_tab_glyph.dart';
import 'package:azaman/theme/az_text.dart';

/// Scroll-reactive compression of the nav pill.
///
/// A single global [ValueNotifier] is written by the `NotificationListener` in
/// `main.dart` and read here, so the compression costs one rebuild of the
/// nav per scroll frame instead of threading a scroll controller through every
/// page. Value is the compression amount in [0,1] where 0 == full height and
/// 1 == fully compressed.
final ValueNotifier<double> navScrollCompression = ValueNotifier<double>(0);

/// Named compression constants so the curve is tunable in one place.
///
/// The compression is driven by the page's ABSOLUTE scroll offset, not by
/// per-frame deltas: the same pixel depth always produces the same pill state,
/// which makes the behaviour deterministic, bounded and reversible. The writer
/// side (`main.dart`, one `NotificationListener` over the whole shell) passes
/// every [ScrollNotification] to [applyTo]; nothing else may write to
/// [navScrollCompression].
class NavScrollCompression {
  const NavScrollCompression._();

  /// Scroll travel (logical pixels) from rest to fully compressed. ~1.5 list
  /// rows: enough that a deliberate scroll compresses the nav, short enough
  /// that it happens quickly and does not feel like the nav is chasing the
  /// finger.
  static const double travelPx = 90;

  /// Quantisation steps: the pill has 11 possible visual states between rest
  /// and compressed. Each step is ~1px of height and ~0.8% of opacity — visibly
  /// smooth — while capping a full-screen scroll at ~10 notifier writes
  /// instead of one per frame.
  static const int steps = 10;

  /// Opacity floor when fully compressed. A floating pill must never become
  /// translucent enough that the page shows through it, or it reads as a
  /// rendering bug rather than as depth.
  static const double compressedOpacity = 0.92;

  /// Height at rest (expanded pill).
  ///
  /// UX-CORRECTION §4 — the resting nav is icon-only, so the pill is a
  /// deliberate THINNER height: 48 keeps a comfortable margin above the
  /// 44px minimum tap target (the whole pill-height strip stays the
  /// button), instead of the 62px that icon+label needed. The icons keep
  /// their existing size — no enlargement to compensate.
  static const double expandedHeight = NavBandMetrics.itemHeight;

  /// Height when fully compressed.
  ///
  /// 44 IS the minimum tap target token: the compressed pill rests
  /// exactly on it, a deliberate floor rather than a scale-down that
  /// would read as cramped.
  static const double collapsedHeight = 44;

  /// Maps an absolute scroll offset onto the quantised compression value.
  ///
  /// Non-positive offsets (a page at rest, or the negative pixels of a
  /// pull-to-refresh overscroll) always produce 0 — the guard that keeps
  /// pull-to-refresh from compressing the nav.
  static double fromPixels(double pixels) {
    if (!pixels.isFinite || pixels <= 0) return 0;
    final raw = (pixels / travelPx).clamp(0.0, 1.0);
    return ((raw * steps).round() / steps).clamp(0.0, 1.0);
  }

  /// The TASK-010 writer: feed a scroll notification, get the notifier updated.
  ///
  /// Returns false so the notification keeps bubbling to any other listener.
  /// Horizontal scrollables (notably Home's balance rail) are ignored — they
  /// must never drive the vertical navigation chrome.
  static bool applyTo(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final next = fromPixels(n.metrics.pixels);
    if (next != navScrollCompression.value) {
      navScrollCompression.value = next;
    }
    return false;
  }
}

/// NEW-C — the per-tab scroll registry behind tap-active-tab scroll-to-top.
///
/// The shell has ONE `NotificationListener` above every page, so no page
/// needs a controller threaded through it. Each vertical scroll notification
/// is offered here, keyed by the CURRENT shell tab. Only the OUTERMOST
/// scrollable of a tab is recorded: a notification whose scrollable has a
/// `ScrollableState` ancestor is nested inside a bigger list (its scrolling
/// belongs to the outer list's contract) and is ignored. The most recently
/// scrolled outermost scrollable wins — the one the user perceives as "the
/// page".
class TabScrollRegistry {
  TabScrollRegistry._();

  /// The app-scoped registry the shell writes into. A singleton because the
  /// shell and the nav are the only writers/readers and both are app-scoped.
  static final TabScrollRegistry instance = TabScrollRegistry._();

  /// The tab → its outermost vertical scrollable. A [ScrollableState] (not
  /// a position) is stored so liveness is a plain `mounted` check — a
  /// position outlives inspection only while its scrollable is mounted.
  final Map<int, ScrollableState> _primary = {};

  /// Records [n] for [tab]. Returns false so the notification keeps bubbling
  /// to any other listener (the shell composes this with
  /// [NavScrollCompression.applyTo]).
  ///
  /// A notification's context sits INSIDE the scrollable that emitted it,
  /// so [Scrollable.maybeOf] from there resolves THAT scrollable. It is
  /// the tab's primary only when no vertical scrollable exists ABOVE it —
  /// nested lists defer to their outer list.
  bool record(int tab, ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final ctx = n.context;
    if (ctx == null) return false;
    final scrollable = Scrollable.maybeOf(ctx, axis: Axis.vertical);
    if (scrollable == null) return false;
    if (identical(_primary[tab], scrollable)) return false;
    if (Scrollable.maybeOf(scrollable.context, axis: Axis.vertical) != null) {
      return false; // nested — the outer list owns the tab's scroll-to-top
    }
    _primary[tab] = scrollable;
    return false;
  }

  /// The tab's outermost scrollable position, or null when it has none
  /// recorded or the recorded scrollable has been unmounted. Dead entries
  /// are dropped.
  ScrollPosition? primaryFor(int tab) {
    final state = _primary[tab];
    if (state == null) return null;
    if (!state.mounted) {
      _primary.remove(tab);
      return null;
    }
    // A mounted scrollable that has emitted a notification always has its
    // position built (the position exists before the first scroll event).
    return state.position;
  }

  /// Test-only: forget everything (the singleton survives across tests).
  @visibleForTesting
  void debugReset() => _primary.clear();
}

/// NEW-C — the tap-active-tab contract owner (§2.3):
///
///   * the tab page is scrolled  → spring its outermost scrollable to the
///     top with `kHouseSpring` (a haptic `selectionClick` confirms the tap)
///   * the page is already at the top → the subtle "already here" lift of
///     the whole content (scale 1.0 → 0.985 → 1.0) as the acknowledgement
///
/// Reduced motion: the spring becomes an instant jump and the lift does
/// not play — the information ("you are at the top") is unchanged.
///
/// The shell (MainWrapper) owns the instance, wires it into
/// [PremiumBottomNav.onActiveTabRetap] and scales its content by
/// [lift]. Living here as one production unit means the contract is the
/// same code in the app and in the regression tests.
class NavRetapController {
  NavRetapController({required TickerProvider vsync})
    : liftCtrl = AnimationController(
        vsync: vsync,
        duration: MotionTokens.control,
        value: 1.0,
      );

  final AnimationController liftCtrl;

  /// The lift: scale 1.0 → 0.985 (fast out) → 1.0 (settling ease). Subtle
  /// by design — it acknowledges the tap, it does not perform.
  static final Animatable<double> _liftTween = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.985,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.985,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 65,
    ),
  ]);

  /// The scale animation the shell applies to its content. Rests at 1.0.
  Animation<double> get lift => liftCtrl.drive(_liftTween);

  /// Handles a tap on the already-active tab.
  void handleRetap({
    required int tab,
    required TabScrollRegistry registry,
    required BuildContext context,
  }) {
    final position = registry.primaryFor(tab);
    if (position == null || position.pixels <= 0) {
      // Already at the top (or nothing scrollable): the lift is the whole
      // signal — no haptic, the motion itself confirms the tap.
      if (AzMotion.of(context).travel) liftCtrl.forward(from: 0);
      return;
    }
    AzamanHaptics.selection();
    if (AzMotion.of(context).travel) {
      position.animateTo(
        0,
        duration: MotionTokens.emphasized,
        curve: kHouseSpring,
      );
    } else {
      position.jumpTo(0);
    }
  }

  void dispose() => liftCtrl.dispose();
}

const shellTabOrder = <int>[1, 0, 2];

class PremiumBottomNav extends ConsumerWidget {
  const PremiumBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onItemSelected,
    this.launcher,
    this.holdFor,
    this.onHoldWithoutActions,
    this.onWork,
    this.onCart,
    this.onPeople,
    this.onTabLongPress,
    this.onActiveTabRetap,
  });

  final int selectedIndex;
  final ValueChanged<int> onItemSelected;

  /// What holding the launcher opens. Null while no action is on offer.
  final PlusLauncherController? launcher;

  /// The actions in words, for the line that teaches the hold.
  final String? holdFor;
  final VoidCallback? onHoldWithoutActions;

  /// The circle at the left, for people who work somewhere or own a business.
  final VoidCallback? onWork;

  /// The circle beside the Marketplace pill, and the one beside Chat.
  final VoidCallback? onCart;
  final VoidCallback? onPeople;

  /// Long-press on Chat or Marketplace.
  final ValueChanged<int>? onTabLongPress;

  /// NEW-C: a tap on the ALREADY-ACTIVE tab. When null the nav keeps its
  /// legacy acknowledgement (a haptic only); the shell supplies the real
  /// contract (scroll-to-top with `kHouseSpring` + the already-here lift)
  /// through [NavRetapController].
  final VoidCallback? onActiveTabRetap;

  /// The height of the whole band: the resting bar with the launcher that
  /// stands a little proud of it. It never changes, so the page never jumps.
  static const double bandHeight = 56;

  /// Work, and the empty place that balances it at the right.
  static const double workSize = NavBandMetrics.sideButton;

  void _handleTap(int i) {
    if (i == selectedIndex) {
      final retap = onActiveTabRetap;
      if (retap != null) {
        retap();
        return;
      }
      AzamanHaptics.selection();
      return;
    }
    AzamanHaptics.nav();
    onItemSelected(i);
  }

  VoidCallback? _longPress(int i) {
    final cb = onTabLongPress;
    if (cb == null) return null;
    return () {
      AzamanHaptics.selection();
      cb(i);
    };
  }

  /// Every pane of the bar is one glass: the page behind them is blurred once
  /// for all of them.
  static final BackdropKey _glass = BackdropKey();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    // The page's own bar is a PRESENTATION of the selected tab: the shell turns
    // it on when the tab is chosen, back turns it off (the page stays), and
    // touching the page brings it again.
    final focused = selectedIndex != 0 && ref.watch(navPageFocusProvider);
    final tier = AzMotion.of(context).travel
        ? azTierOf(context, ref)
        : AzTier.still;

    void back() {
      AzamanHaptics.selection();
      ref.read(navPageFocusProvider.notifier).state = false;
    }

    // One listen rebuilds the whole nav as the page scrolls.
    return ValueListenableBuilder<double>(
      valueListenable: navScrollCompression,
      builder: (context, raw, _) {
        // Reduced motion: no compression at all.
        final t = AzMotion.of(context).travel ? raw.clamp(0.0, 1.0) : 0.0;
        final h =
            NavScrollCompression.expandedHeight +
            (NavScrollCompression.collapsedHeight -
                    NavScrollCompression.expandedHeight) *
                t;
        final opacity = 1 - (1 - NavScrollCompression.compressedOpacity) * t;

        double widthFor(double available) => (available - 2 * (workSize + 18))
            .clamp(168.0, NavBandMetrics.maxBarWidth)
            .toDouble();

        Widget normal(double spread, double dx) => LayoutBuilder(
          builder: (context, box) {
            // Work at the left and an empty place at the right keep the
            // launcher on the screen's own centre line, with or without a job.
            final width = widthFor(box.maxWidth);
            return SizedBox(
              height: bandHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox.square(
                    dimension: workSize,
                    child: onWork == null
                        ? null
                        : AzGlassIconButton(
                            key: const ValueKey('nav-work'),
                            size: workSize,
                            semanticLabel: 'Work',
                            onTap: onWork!,
                            child: Icon(
                              HugeIconsStroke.briefcase01,
                              size: 24,
                              color: colors.textPrimary,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  NavBubble(
                    launcherDx: dx,
                    width: width,
                    barHeight: h + NavBandMetrics.barExtra,
                    atHome: selectedIndex == 0,
                    onHome: () => _handleTap(0),
                    launcher: launcher,
                    holdFor: holdFor,
                    onHoldWithoutActions: onHoldWithoutActions,
                    spread: spread,
                    opacity: opacity,
                    left: _NavButton(
                      index: 1,
                      icon: HugeIconsStroke.message01,
                      activeIcon: HugeIconsSolid.message01,
                      label: 'Chat',
                      isSelected: selectedIndex == 1,
                      colors: colors,
                      onTap: () => _handleTap(1),
                      onLongPress: _longPress(1),
                    ),
                    right: _NavButton(
                      index: 2,
                      icon: HugeIconsStroke.store01,
                      activeIcon: HugeIconsSolid.store01,
                      label: 'Marketplace',
                      isSelected: selectedIndex == 2,
                      colors: colors,
                      onTap: () => _handleTap(2),
                      onLongPress: _longPress(2),
                    ),
                  ),
                  const SizedBox(width: 8 + workSize),
                ],
              ),
            );
          },
        );

        Widget circle({
          required Key key,
          required IconData icon,
          required String label,
          required VoidCallback onTap,
          ProviderListenable<int>? waiting,
        }) => AzGlassIconButton(
          key: key,
          size: h,
          semanticLabel: label,
          onTap: onTap,
          child: _Waiting(
            count: waiting,
            colors: colors,
            child: Icon(icon, size: 20, color: colors.textPrimary),
          ),
        );

        final _PageBar? page = !focused
            ? null
            : selectedIndex == 2
            ? _PageBar(
                direction: 1,
                height: h,
                colors: colors,
                travel: tier == AzTier.full,
                left: circle(
                  key: const ValueKey('marketplace-nav-back'),
                  icon: HugeIconsStroke.arrowLeft01,
                  label: 'Show full navigation',
                  onTap: back,
                ),
                pillKey: const ValueKey('marketplace-nav-pill'),
                icon: HugeIconsSolid.store01,
                label: 'Marketplace',
                hint: 'Explore categories',
                opens: true,
                unread: unreadCountProvider,
                onTap: () => _handleTap(2),
                onLongPress: _longPress(2),
                right: onCart == null
                    ? null
                    : circle(
                        key: const ValueKey('nav-cart'),
                        icon: HugeIconsStroke.shoppingCart01,
                        label: 'Your cart',
                        onTap: onCart!,
                        waiting: cartWaitingProvider,
                      ),
              )
            : _PageBar(
                direction: -1,
                height: h,
                colors: colors,
                travel: tier == AzTier.full,
                left: onPeople == null
                    ? null
                    : circle(
                        key: const ValueKey('nav-people'),
                        icon: HugeIconsStroke.userMultiple,
                        label: 'People',
                        onTap: onPeople!,
                        waiting: friendProvider.select(
                          (f) => f.pendingRequests.length,
                        ),
                      ),
                pillKey: const ValueKey('chat-nav-pill'),
                icon: HugeIconsSolid.message01,
                label: 'Chat',
                hint: 'Back to the top',
                onTap: () => _handleTap(1),
                onLongPress: _longPress(1),
                right: circle(
                  key: const ValueKey('chat-nav-back'),
                  icon: HugeIconsStroke.arrowRight01,
                  label: 'Show full navigation',
                  onTap: back,
                ),
              );

        return BackdropGroup(
          backdropKey: _glass,
          child: _SafeBandPad(
            child: LayoutBuilder(
              builder: (_, constraints) => _BandModeSwitch(
                tier: tier,
                normal: normal,
                page: page,
                reach: NavBubble.reach(
                  widthFor(constraints.maxWidth),
                  h + NavBandMetrics.barExtra,
                ),
                width: constraints.maxWidth,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Chat or Marketplace inside the bubble. Icon only: the name lives on for a
/// screen reader.
class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.index,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isSelected,
    required this.colors,
    required this.onTap,
    this.onLongPress,
  });

  final int index;
  final IconData icon, activeIcon;
  final String label;
  final bool isSelected;
  final AzamanColors colors;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: GestureDetector(
        key: ValueKey('nav-item-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: NavTabGlyph(
          icon: icon,
          activeIcon: activeIcon,
          selected: isSelected,
          colors: colors,
          decorate: (glyph) => _Waiting(
            count: index == 1 ? _unreadChats : unreadCountProvider,
            showNumber: index == 1,
            colors: colors,
            child: glyph,
          ),
        ),
      ),
    );
  }
}

final _unreadChats = totalUnreadChatCountProvider.select((a) => a.value ?? 0);

/// An icon with what waits behind it. Listens on its own, so a new message
/// repaints one icon and not the bar.
class _Waiting extends ConsumerWidget {
  const _Waiting({
    required this.count,
    required this.colors,
    required this.child,
    this.showNumber = true,
  });

  final ProviderListenable<int>? count;
  final AzamanColors colors;
  final Widget child;
  final bool showNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) => count == null
      ? child
      : _BadgeStack(
          icon: child,
          count: ref.watch(count!),
          showNumber: showNumber,
          color: colors,
        );
}

/// Reusable badge stack — shows a count badge or a dot
class _BadgeStack extends StatelessWidget {
  final Widget icon;
  final int count;
  final bool showNumber;
  final AzamanColors color;

  const _BadgeStack({
    required this.icon,
    required this.count,
    required this.showNumber,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        if (showNumber)
          Positioned(
            right: -6,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: color.danger,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: AzText.caption.copyWith(
                  // The badge sits on `danger`, so its text must be the paired
                  // foreground. `AzamanColors` does not carry an `onError`; the
                  // ColorScheme built from it does, and maps `onError` to white
                  // in both themes — the same value the old literal used, but
                  // now from the theme layer, so a future palette change
                  // cannot leave a white label on a light-red badge.
                  color: Theme.of(context).colorScheme.onError,
                  fontWeight: FontWeight.w800,
                  fontSize: 9,
                  letterSpacing: 0,
                ),
              ),
            ),
          )
        else
          Positioned(
            right: -2,
            top: -2,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color.danger,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

/// The band's bottom edge: clear of the home indicator / gesture bar.
class _SafeBandPad extends StatelessWidget {
  const _SafeBandPad({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: NavBandMetrics.bottomInset(bottom)),
      child: child,
    );
  }
}

/// Swaps the band between the one bubble and the bar of a page.
///
/// Both share the band's slot. The bubble stays MOUNTED while a page's bar is
/// up (the actions measure the launcher's place) but it is not painted, not
/// hit-tested and not in the semantics tree once the switch has landed.
///
/// Full closes the bubble into the launcher while the page's bar comes, and
/// opens it out again on the way back. Lite is a plain cross-fade. Still lands
/// on the next frame.
class _BandModeSwitch extends StatefulWidget {
  const _BandModeSwitch({
    required this.tier,
    required this.normal,
    required this.reach,
    required this.width,
    required this.page,
  });

  final AzTier tier;
  final double reach;
  final double width;

  /// The bubble, opened out by this much (1 = the whole bar).
  final Widget Function(double spread, double dx) normal;

  /// Null while the full bar shows.
  final _PageBar? page;

  @override
  State<_BandModeSwitch> createState() => _BandModeSwitchState();
}

class _BandModeSwitchState extends State<_BandModeSwitch>
    with TickerProviderStateMixin {
  // Carry the launcher and the arriving controls on the same path. A direct
  // Chat/Marketplace switch can move even when the bar is already focused.
  late final AnimationController _travel = AnimationController(
    vsync: this,
    duration: MotionTokens.standard,
    value: 1,
  );
  Animation<double> _offset = const AlwaysStoppedAnimation(0.0);

  /// 0 = the full bar, 1 = the page's bar.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: MotionTokens.standard,
    value: widget.page == null ? 0 : 1,
  );

  /// Kept while it leaves, so a page's bar never changes into another's on
  /// its way out.
  late _PageBar? _last = widget.page;

  @override
  void didUpdateWidget(_BandModeSwitch old) {
    super.didUpdateWidget(old);
    final previous = old.page;
    final next = widget.page;
    if (widget.tier != AzTier.full) {
      _travel.stop();
      _offset = const AlwaysStoppedAnimation(0.0);
    } else if (previous?.direction != next?.direction) {
      final start = _offset.value;
      final page = next ?? previous!;
      // Move the mark to the actual tapped slot before the page pill unfolds.
      final peak = page.direction * widget.reach;
      final returning = next == null && _travel.isAnimating;
      _offset = _travel.drive(
        TweenSequence<double>([
          if (!returning)
            TweenSequenceItem(
              tween: Tween<double>(
                begin: start,
                end: peak,
              ).chain(CurveTween(curve: MotionTokens.decelerate)),
              weight: 45,
            ),
          TweenSequenceItem(
            tween: Tween<double>(
              begin: returning ? start : peak,
              end: 0,
            ).chain(CurveTween(curve: MotionTokens.symmetric)),
            weight: 55,
          ),
        ]),
      );
      _travel.forward(from: 0);
    }
    _last = widget.page ?? _last;
    final target = widget.page == null ? 0.0 : 1.0;
    if (widget.tier == AzTier.still) {
      _c.value = target;
    } else if ((old.page == null) != (widget.page == null)) {
      _c.animateTo(target, curve: MotionTokens.symmetric);
    }
  }

  @override
  void dispose() {
    _travel.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onPage = widget.page != null;
    final travels = widget.tier == AzTier.full;
    return AnimatedBuilder(
      animation: Listenable.merge([_c, _travel]),
      builder: (context, _) {
        final t = _c.value;
        final last = _last;
        // Hand off while the tab slots are still open. A fast second tap
        // can change destination instead of hitting an invisible cart.
        final pageReady = onPage && t >= .30;
        final normalReady = onPage ? !pageReady : t <= .70;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Visibility(
              key: const ValueKey('nav-band-normal'),
              visible: t < 1,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: IgnorePointer(
                ignoring: !normalReady,
                child: ExcludeSemantics(
                  excluding: !normalReady,
                  child: Opacity(
                    // Closed into the mark first, gone after that.
                    opacity: travels ? ((1 - t) * 1.6).clamp(0.0, 1.0) : 1 - t,
                    child: widget.normal(
                      travels ? (1 - t * t) : 1,
                      _offset.value,
                    ),
                  ),
                ),
              ),
            ),
            if (t > 0 && last != null)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !pageReady,
                  child: ExcludeSemantics(
                    excluding: !pageReady,
                    child: Opacity(
                      opacity: t,
                      child: Center(
                        key: const ValueKey('nav-band-focused'),
                        child: Transform.translate(
                          offset: Offset(_offset.value, 0),
                          child: Transform.scale(
                            // Keep the incoming side controls inside the band.
                            scale: (1 - 2 * _offset.value.abs() / widget.width)
                                .clamp(0.5, 1.0)
                                .toDouble(),
                            child: _PageBarOpening(shown: t, child: last),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// How far a page's bar has come (1 = there).
class _PageBarOpening extends InheritedWidget {
  const _PageBarOpening({required this.shown, required super.child});

  final double shown;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PageBarOpening>()?.shown ?? 1;

  @override
  bool updateShouldNotify(_PageBarOpening old) => old.shown != shown;
}

/// The bar of one page: ( circle ) ( the page ) ( circle ).
///
/// A side with nothing to offer keeps its place empty, so the pill stands on
/// the screen's centre line. The circles come out from behind the pill.
class _PageBar extends StatelessWidget {
  const _PageBar({
    required this.direction,
    required this.height,
    required this.colors,
    required this.travel,
    required this.left,
    required this.right,
    required this.pillKey,
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
    this.onLongPress,
    this.unread,
    this.opens = false,
  });

  final double height;
  final AzamanColors colors;
  final bool travel;
  final double direction;
  final Widget? left, right;
  final Key pillKey;
  final IconData icon;
  final String label, hint;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ProviderListenable<int>? unread;

  /// A second tap opens something (the categories): said with a small arrow.
  final bool opens;

  /// Wide enough that they read as separate objects, close enough that they
  /// read as one control.
  static const double gap = AzSpace.sm;

  @override
  Widget build(BuildContext context) {
    final away = travel ? 1 - _PageBarOpening.of(context) : 0.0;
    Widget side(double direction, Widget? child) => SizedBox.square(
      dimension: height,
      child: child == null
          ? null
          : Transform.translate(
              offset: Offset(-direction * away * (height + gap), 0),
              child: Transform.scale(scale: 1 - 0.4 * away, child: child),
            ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        side(-1, left),
        const SizedBox(width: gap),
        Flexible(
          child: Transform.scale(scale: 1 - 0.18 * away, child: _pill()),
        ),
        const SizedBox(width: gap),
        side(1, right),
      ],
    );
  }

  Widget _pill() {
    return Semantics(
      button: true,
      selected: true,
      label: label,
      hint: hint,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: pillKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: AzGlassSurface(
          height: height,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: AzGlassPill(
              accent: colors.accent,
              // Already on glass: tint, rim and sheen, no second blur.
              backdrop: false,
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Waiting(
                    count: unread,
                    showNumber: false,
                    colors: colors,
                    child: Icon(icon, size: 20, color: colors.accent),
                  ),
                  const SizedBox(width: AzSpace.sm),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.label.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (opens) ...[
                    const SizedBox(width: 4),
                    Icon(
                      HugeIconsStroke.arrowUp01,
                      color: colors.textPrimary,
                      size: 16,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
