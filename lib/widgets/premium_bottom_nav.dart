// =============================================================================
// AZAMAN — 3-Tab Adaptive Bottom Navigation with Per-Tab Badges
//
// Tabs: Home · Chat · Marketplace  (NEW-HOME §15: P2P is no longer a
// permanent primary destination — it lives behind the Home P2P module and
// its canonical routes.)
// Each tab shows a live badge (unread counts, active trades, vault goals, etc.)
// The nav is a floating AzGlassNav pill (lib/widgets/glass/) that adapts to
// safe-area; the active tab sits in a capsule that slides between tabs.
//
// TASK-010 — scroll-reactive compression. `main.dart` feeds every vertical
// scroll in the app into [navScrollCompression]; the pill shrinks 62→52, drops
// to 0.92 opacity and its labels collapse to icons-only over the first 60% of
// travel. At rest it is identical to the old nav. See F-026 for the deliberately
// preserved icon-scale convention.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/marketplace_nav_focus.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/chat_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/liquid/liquid_engine.dart';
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
  static const double expandedHeight = 48;

  /// Height when fully compressed.
  ///
  /// 44 IS the minimum tap target token: the compressed pill rests
  /// exactly on it, a deliberate floor rather than a scale-down that
  /// would read as cramped.
  static const double collapsedHeight = 44;

  /// UX-CORRECTION §5B — the outer right inset of the whole bottom
  /// control band: the deliberate gap between the + and the screen edge
  /// (mirrors the pill's rest lateral inset, so the band is symmetric).
  static const double outerRightInset = 16;

  /// Lateral inset at rest.
  static const double expandedInset = 16;

  /// Lateral inset when fully compressed — the pill narrows as it shrinks.
  static const double collapsedInset = 34;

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

class _NavItem {
  final IconData icon, activeIcon;
  final String label;
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

const _kNavItems = [
  _NavItem(
    icon: HugeIconsStroke.home01,
    activeIcon: HugeIconsSolid.home01,
    label: 'Home',
  ),
  _NavItem(
    icon: HugeIconsStroke.message01,
    activeIcon: HugeIconsSolid.message01,
    label: 'Chat',
  ),
  _NavItem(
    icon: HugeIconsStroke.store01,
    activeIcon: HugeIconsSolid.store01,
    label: 'Marketplace',
  ),
];

const shellTabOrder = <int>[1, 0, 2];

class PremiumBottomNav extends ConsumerWidget {
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;

  /// Long-press on a tab. Wired for TASK-010b (vertical launcher); optional so
  /// callers that do not implement it simply get the default press feedback.
  final ValueChanged<int>? onTabLongPress;

  /// NEW-C: a tap on the ALREADY-ACTIVE tab. When null the nav keeps its
  /// legacy acknowledgement (a haptic only); the shell supplies the real
  /// contract (scroll-to-top with `kHouseSpring` + the already-here lift)
  /// through [NavRetapController].
  final VoidCallback? onActiveTabRetap;

  /// NEW-HOME §8/§10 (audit): a control placed STRUCTURALLY BESIDE the
  /// nav — [navigation] [+] — not a FAB floating above it. The shell
  /// passes the + launcher trigger here; it shares the pill's band,
  /// vertical center and safe-area handling, so the layout stays stable
  /// across device sizes.
  final Widget? trailing;
  final bool centeredHome;
  final VoidCallback? onWork;
  const PremiumBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onItemSelected,
    this.trailing,
    this.centeredHome = false,
    this.onWork,
    this.onTabLongPress,
    this.onActiveTabRetap,
  });

  void _handleTap(int i) {
    if (i == selectedIndex) {
      // NEW-C: a real retap contract (scroll-to-top + lift) when the caller
      // supplies one; the haptic-only acknowledgement remains only as the
      // default for callers that do not (F-025 is closed by the shell).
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

  void _handleLongPress(int i) {
    final cb = onTabLongPress;
    if (cb == null) return;
    AzamanHaptics.selection();
    cb(i);
  }

  /// The Work button, the pill and the + are three panes of one glass: the
  /// page behind them is blurred once for all three.
  static final BackdropKey _glass = BackdropKey();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    // Marketplace mode: a provider-driven REORGANISATION of this band
    // while the Marketplace root tab is selected — the shell sets the flag
    // on tab selection, the back circle clears it (staying on
    // Marketplace), and Marketplace content taps restore it.
    final marketplaceFocused =
        selectedIndex == 2 && ref.watch(marketplaceNavFocusProvider);
    // Passed down once so the buttons do not re-read MediaQuery in four
    // places, and so the whole nav agrees on the same mode in one frame.
    final reduceMotion = !AzMotion.of(context).travel;
    // One listen rebuilds the whole nav as the page scrolls.
    return ValueListenableBuilder<double>(
      valueListenable: navScrollCompression,
      builder: (context, raw, _) {
        // Reduced motion: no compression at all. The nav stays at rest height
        // and full opacity — the information is unchanged, nothing moves.
        final t = reduceMotion ? 0.0 : raw.clamp(0.0, 1.0);

        final h =
            NavScrollCompression.expandedHeight +
            (NavScrollCompression.collapsedHeight -
                    NavScrollCompression.expandedHeight) *
                t;
        final inset =
            NavScrollCompression.expandedInset +
            (NavScrollCompression.collapsedInset -
                    NavScrollCompression.expandedInset) *
                t;

        // NEW-HOME §10: the pill and any `trailing` control share ONE
        // bottom band. The trailing control sits in the row at the pill's
        // right, vertically centered on the pill, and the safe-area
        // padding below is computed ONCE for the whole band.
        // UX-CORRECTION §5B — EXPLICIT bottom-control geometry: the whole
        // band carries a named outer right inset so the + never sits flush
        // against the viewport edge. The nav + plus read as ONE intentional
        // bottom control system: [pill —gap— plus —outer inset— screen
        // edge]. `lg` mirrors the pill's own rest lateral inset (16), so
        // the composition is symmetric at rest.
        // Keep the route indices stable while moving Home to the middle.
        const order = shellTabOrder;
        final normalBand = centeredHome
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final width = (constraints.maxWidth - 136 - 16 * t).clamp(
                    144.0,
                    192.0 - 16 * t,
                  );
                  final height = h.clamp(48.0, 60.0);
                  return SizedBox(
                    height: 54,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox.square(
                          dimension: 54,
                          child: onWork == null
                              ? null
                              : AzGlassIconButton(
                                  key: const ValueKey('nav-work'),
                                  size: 54,
                                  semanticLabel: 'Work',
                                  onTap: onWork!,
                                  child: Icon(
                                    HugeIconsStroke.briefcase01,
                                    size: 26,
                                    color: colors.textPrimary,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: width,
                          height: height,
                          child: AzGlassNav(
                            itemCount: 3,
                            opacity:
                                1 -
                                (1 - NavScrollCompression.compressedOpacity) *
                                    t,
                            selectedIndex: order.indexOf(selectedIndex),
                            child: Row(
                              children: [
                                for (final i in order)
                                  _NavButton(
                                    item: _kNavItems[i],
                                    isSelected: selectedIndex == i,
                                    index: i,
                                    colors: colors,
                                    reduceMotion: reduceMotion,
                                    onTap: () => _handleTap(i),
                                    onLongPress: onTabLongPress == null
                                        ? null
                                        : () => _handleLongPress(i),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox.square(
                          dimension: 54,
                          child: trailing == null
                              ? null
                              : _PlusExit(
                                  visible: !marketplaceFocused,
                                  reduceMotion: reduceMotion,
                                  child: trailing!,
                                ),
                        ),
                      ],
                    ),
                  );
                },
              )
            : Padding(
                padding: const EdgeInsets.only(
                  right: NavScrollCompression.outerRightInset,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: inset),
                        // PHASE 3 glass: the pill is an AzGlassNav. The sizing
                        // container keeps the compression height; the glass owns
                        // the surface, the sliding active capsule and the
                        // compression opacity (applied to the content and the
                        // tint, never as a layer over the blur).
                        child: AnimatedContainer(
                          duration: AzMotion.duration(
                            context,
                            MotionTokens.fast,
                          ),
                          height: h,
                          child: AzGlassNav(
                            itemCount: _kNavItems.length,
                            selectedIndex: selectedIndex,
                            // Never below `compressedOpacity` (0.92).
                            opacity:
                                1.0 -
                                ((1.0 -
                                        NavScrollCompression
                                            .compressedOpacity) *
                                    t),
                            // The selected tab reads by the accent colour of its
                            // icon AND by the glass capsule AzGlassNav slides
                            // under it. Still no glow.
                            child: Row(
                              children: List.generate(
                                _kNavItems.length,
                                (i) => _NavButton(
                                  item: _kNavItems[i],
                                  isSelected: selectedIndex == i,
                                  index: i,
                                  colors: colors,
                                  reduceMotion: reduceMotion,
                                  onTap: () => _handleTap(i),
                                  onLongPress: onTabLongPress == null
                                      ? null
                                      : () => _handleLongPress(i),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: AzSpace.sm),
                      // Entering Marketplace mode pushes the + horizontally out
                      // of the composition to the right (a subtle easeInBack
                      // push), and it glides back in with an easeOutBack when
                      // the full nav returns.
                      _PlusExit(
                        visible: !marketplaceFocused,
                        reduceMotion: reduceMotion,
                        child: trailing!,
                      ),
                    ],
                  ],
                ),
              );

        final marketplaceBand = _MarketplaceModeBand(
          height: h.clamp(48.0, 60.0),
          colors: colors,
          // The shell opens the category picker on a second tap.
          onMarketplaceTap: () => _handleTap(2),
          onMarketplaceLongPress: onTabLongPress == null
              ? null
              : () => _handleLongPress(2),
          onBack: () {
            AzamanHaptics.selection();
            // One tap brings the whole nav row AND the + launcher back.
            // A PRESENTATION change only: Marketplace stays selected and
            // its content is untouched.
            ref.read(marketplaceNavFocusProvider.notifier).state = false;
          },
        );

        return BackdropGroup(
          backdropKey: _glass,
          child: _SafeBandPad(
            child: _BandModeSwitch(
              marketplaceMode: marketplaceFocused,
              reduceMotion: reduceMotion,
              normal: normalBand,
              marketplace: marketplaceBand,
            ),
          ),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  final _NavItem item;
  final bool isSelected;
  final int index;
  final AzamanColors colors;

  /// Passed down so the nav does not re-read MediaQuery in four places.
  final bool reduceMotion;

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _NavButton({
    required this.item,
    required this.isSelected,
    required this.index,
    required this.colors,
    required this.reduceMotion,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? colors.accent : colors.textTertiary;

    // UX-CORRECTION §4 — resting nav is ICON-ONLY. The visible label is
    // gone; the tab's identity lives on in Semantics so screen readers,
    // selected-state announcements and the active-tab contract are
    // unchanged.
    return Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        label: item.label,
        child: GestureDetector(
          key: ValueKey('nav-item-$index'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Icon with scale bounce + cross-fade between outline/solid.
              //
              // NOTE (pre-existing, kept deliberately — F-026): `end` is
              // `isSelected ? 1.0 : 0.92`, so the SELECTED icon is the full-size
              // one and unselected icons are scaled down. That is the opposite
              // of the usual convention, but it is the shipped behaviour and
              // changing it belongs to a task about the nav's identity, not to
              // scroll reactivity. `MotionTokens.spring` IS `Curves.easeOutBack`
              // — the curve this icon always used, now via the token.
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 1.0, end: isSelected ? 1.0 : 0.92),
                duration: reduceMotion ? Duration.zero : MotionTokens.fast,
                curve: MotionTokens.spring,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: _badge(context, color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, Color color) {
    final reduceMotion = !AzMotion.of(context).travel;
    final icon = AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : MotionTokens.fast,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.8, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: Icon(
        isSelected ? item.activeIcon : item.icon,
        color: color,
        size: 26,
        key: ValueKey(isSelected),
      ),
    );

    // Tab 1 (Chat) — unread message count
    if (index == 1) {
      return Consumer(
        builder: (_, ref, child) {
          final c = ref.watch(totalUnreadChatCountProvider).value ?? 0;
          return _BadgeStack(
            icon: child!,
            count: c,
            showNumber: true,
            color: colors,
          );
        },
        child: icon,
      );
    }

    // Tab 2 (Marketplace) — notification count for marketplace orders
    if (index == 2) {
      return Consumer(
        builder: (_, ref, child) {
          final c = ref.watch(unreadCountProvider);
          return _BadgeStack(
            icon: child!,
            count: c,
            showNumber: false,
            color: colors,
          );
        },
        child: icon,
      );
    }

    return icon;
  }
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

// ── CORRECTION I: the focused Marketplace band + the + exit ────────────────

/// The + control's horizontal exit into Marketplace mode.
/// visible=true → in place beside the pill. visible=false → the control
/// glides right, out of the composition, with an easeInBack push (a subtle
/// anticipation-back-then-depart); the reverse glide uses easeOutBack for a
/// settling bounce.
///
/// It keeps its layout slot while out: the full row it sits in is hidden in
/// Marketplace mode anyway, and a slot that collapsed would change the
/// band's height (the + is taller than the pill) and nudge the page.
class _PlusExit extends StatefulWidget {
  const _PlusExit({
    required this.visible,
    required this.reduceMotion,
    required this.child,
  });

  final bool visible;
  final bool reduceMotion;
  final Widget child;

  @override
  State<_PlusExit> createState() => _PlusExitState();
}

class _PlusExitState extends State<_PlusExit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: MotionTokens.standard,
    value: widget.visible ? 1 : 0,
  );

  @override
  void didUpdateWidget(_PlusExit old) {
    super.didUpdateWidget(old);
    if (old.visible == widget.visible) return;
    if (widget.reduceMotion) {
      // Reduced motion: the state lands deterministically — no glide.
      _c.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Departing: easeInBack (the push). Returning: easeOutBack (the
    // settle). The tween runs on raw ticks; the curve is applied to the
    // direction of travel.
    final curved = CurvedAnimation(
      parent: _c,
      curve: widget.visible ? Curves.easeOutBack : Curves.easeInBack,
    );
    // Opacity and hit-testing are read INSIDE the builder, on every tick.
    // They used to be read once in build(): coming back from Marketplace,
    // build ran with the controller at 0, so the + stayed invisible and
    // untappable after its glide finished — the launcher never returned
    // until something else rebuilt the nav.
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value; // 1 = in place, 0 = fully out
        return IgnorePointer(
          ignoring: t < 0.99,
          child: Opacity(
            opacity: (1.15 * t).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset((1 - curved.value) * 96, 0),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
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
      padding: EdgeInsets.only(
        bottom: bottom > 0 ? bottom + AzSpace.sm : AzSpace.lg,
      ),
      child: child,
    );
  }
}

/// Swaps the band between the full nav row and Marketplace mode.
///
/// Both presentations share the band's slot. The full row stays MOUNTED
/// (and keeps its size, so the band never jumps) while Marketplace mode is
/// up — the + trigger inside it is the launcher's anchor and must not be
/// torn down and rebuilt — but it is not painted, not hit-tested and not
/// in the semantics tree once the switch has landed.
///
/// The switch is a short cross-fade with a slight settle of the incoming
/// presentation. Reduced motion lands it on the next frame.
class _BandModeSwitch extends StatefulWidget {
  const _BandModeSwitch({
    required this.marketplaceMode,
    required this.reduceMotion,
    required this.normal,
    required this.marketplace,
  });

  final bool marketplaceMode;
  final bool reduceMotion;
  final Widget normal;
  final Widget marketplace;

  @override
  State<_BandModeSwitch> createState() => _BandModeSwitchState();
}

class _BandModeSwitchState extends State<_BandModeSwitch>
    with SingleTickerProviderStateMixin {
  /// 0 = full nav row, 1 = Marketplace mode.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: MotionTokens.standard,
    value: widget.marketplaceMode ? 1 : 0,
  );

  @override
  void didUpdateWidget(_BandModeSwitch old) {
    super.didUpdateWidget(old);
    if (old.marketplaceMode == widget.marketplaceMode) return;
    final target = widget.marketplaceMode ? 1.0 : 0.0;
    if (widget.reduceMotion) {
      _c.value = target;
    } else {
      _c.animateTo(target, curve: MotionTokens.symmetric);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.marketplaceMode;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            // The full nav row: sizes the band in both modes.
            Visibility(
              key: const ValueKey('nav-band-normal'),
              visible: t < 1,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: IgnorePointer(
                ignoring: mode,
                child: ExcludeSemantics(
                  excluding: mode,
                  child: Opacity(opacity: 1 - t, child: widget.normal),
                ),
              ),
            ),
            if (t > 0)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !mode,
                  child: ExcludeSemantics(
                    excluding: !mode,
                    child: Opacity(
                      opacity: t,
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        child: Center(
                          key: const ValueKey('nav-band-focused'),
                          child: widget.marketplace,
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

/// Marketplace mode: [ (back) ( Marketplace ) ].
///
/// The Marketplace item sits in its own glass pill in the bottom middle; the
/// back button is a separate glass circle to its left, detached from it. An
/// empty slot the circle's width balances the right side, so the pill is
/// centred on the screen, not on the pair. One tap on back brings the full
/// nav row and the + launcher back.
///
/// The marketplace screen owns its own search at the top; the band carries
/// none. Both surfaces follow the shared glass tier rule (solid under Reduce
/// effects or high contrast).
class _MarketplaceModeBand extends StatelessWidget {
  const _MarketplaceModeBand({
    required this.height,
    required this.colors,
    required this.onBack,
    required this.onMarketplaceTap,
    this.onMarketplaceLongPress,
  });

  final double height;
  final AzamanColors colors;
  final VoidCallback onBack;
  final VoidCallback onMarketplaceTap;
  final VoidCallback? onMarketplaceLongPress;

  /// The gap between the back circle and the pill: wide enough that they
  /// read as two objects, close enough that they read as one control.
  static const double gap = AzSpace.sm;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AzGlassIconButton(
          key: const ValueKey('marketplace-nav-back'),
          size: height,
          semanticLabel: 'Show full navigation',
          onTap: onBack,
          child: Icon(
            HugeIconsStroke.arrowLeft01,
            size: 20,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(width: gap),
        Semantics(
          button: true,
          selected: true,
          label: 'Marketplace',
          hint: 'Explore categories',
          onTap: onMarketplaceTap,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('marketplace-nav-pill'),
            behavior: HitTestBehavior.opaque,
            onTap: onMarketplaceTap,
            onLongPress: onMarketplaceLongPress,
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
                      Consumer(
                        builder: (_, ref, child) => _BadgeStack(
                          icon: child!,
                          count: ref.watch(unreadCountProvider),
                          showNumber: false,
                          color: colors,
                        ),
                        child: Icon(
                          HugeIconsSolid.store01,
                          size: 20,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: AzSpace.sm),
                      Text(
                        'Marketplace',
                        maxLines: 1,
                        style: AzText.label.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        HugeIconsStroke.arrowUp01,
                        color: colors.textPrimary,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: gap),
        // Balances the back circle so the pill sits in the bottom middle.
        SizedBox(width: height, height: height),
      ],
    );
  }
}
