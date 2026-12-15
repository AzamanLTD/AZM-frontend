// =============================================================================
// AZAMAN — HOME PERSISTENT HEADER  (WORKSTREAM A, 2026-10-24)
//
// The Home notification/profile section becomes a pinned, Home-only floating
// header. It is NOT a conventional app bar and it is NOT global: this widget
// exists inside the Home composition only.
//
//   RESTING   — transparent band at the top; nothing paints behind the two
//               controls. Content scrolls UNDER the band; as it does, a
//               restrained translucent surface (tint + blur + hairline)
//               fades in, driven by the REAL scroll offset the Home page
//               feeds [scrollTint] — never by a timer or idle animation.
//   HANDOFF   — the wallet→activity handoff departs the header upward with
//               the rest of the wallet composition (the activity surface
//               owns its own top chrome; the deck peek reads cleanly).
//
//   PULL-DOWN — a downward drag on this bounded band progressively reveals
//               the in-app notification centre from the top edge. The
//               panel follows the finger both directions; release past the
//               threshold commits to open, release before it returns to
//               closed, and a deliberate high-velocity pull commits early.
//               The band is the ONLY gesture surface for this — the Home
//               list's own pull-to-refresh and the Recent Activity handoff
//               are untouched because the band is its own hit region above
//               the scroll view.
//
// Gesture ownership: the band is a full-width, 56px-tall hit surface ABOVE
// the scroll view in the Home Stack. Its vertical-drag recognizer only sees
// pointers that land inside those 56px, so ordinary content scrolling,
// refresh pulls from the content, and the bottom-overscroll activity
// handoff never compete with it. Pointer cancellation, route changes and
// lifecycle events all funnel into the same cancel path — the reveal
// settles closed and the overlay entry is removed.
// =============================================================================

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/home/home_fit.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/presence_header_button.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/notification_bell.dart';
import 'package:azaman/widgets/notification_overlay.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/providers/theme_provider.dart';

class HomePersistentHeader extends ConsumerStatefulWidget {
  const HomePersistentHeader({
    super.key,
    required this.onOpenSettings,
    required this.handoff,
    required this.scrollTint,
  });

  final VoidCallback? onOpenSettings;

  /// The wallet→activity handoff progress (0 = wallet rest, 1 = activity
  /// rest). The header departs with it — see the header docs above.
  final Animation<double> handoff;

  /// 0..1 translucency progress driven by the Home scroll offset.
  final ValueListenable<double> scrollTint;

  /// The band's height — also the clearance the Home content reserves.
  static const double bandHeight = 56;

  /// HOME FIT: on a short phone (a three-button bar on 360x800) the band
  /// gives up [_squeezeTrim] of the air above the bell and the avatar.
  static const double _squeezeTrim = 6;

  /// The band height for a [HomeFitData.squeeze].
  static double bandHeightFor(double squeeze) =>
      bandHeight - _squeezeTrim * squeeze;

  /// The live band height inside Home ([HomeFit]); [bandHeight] elsewhere.
  static double bandHeightOf(BuildContext context) =>
      bandHeightFor(HomeFit.of(context).squeeze);

  /// Drag distance that maps to a fully revealed notification centre.
  static const double _openFraction = 0.55;

  /// The reveal fraction at which a release commits to opening.
  static const double _commitReveal = 0.4;

  /// A deliberate downward pull commits at lower distance.
  static const double _commitVelocity = 700;

  @override
  ConsumerState<HomePersistentHeader> createState() =>
      _HomePersistentHeaderState();
}

class _HomePersistentHeaderState extends ConsumerState<HomePersistentHeader> {
  NotificationRevealController? _reveal;
  double _dragDy = 0;
  bool _commitArmed = false;

  /// The raw pointer that owns the live reveal session, and the
  /// cancellation flag it raises. Flutter delivers an ACCEPTED drag's
  /// PointerCancelEvent as onDragEnd (indistinguishable from a release
  /// at the gesture level), so the raw Listener below marks the cancel
  /// first — it sits DEEPER in the band's subtree, so its handleEvent
  /// runs before the recognizer's end callback within the same event
  /// dispatch. The end handler then funnels to the cancel path.
  int? _sessionPointer;
  bool _pointerCancelled = false;

  void _onBandPointerDown(PointerDownEvent e) {
    _sessionPointer ??= e.pointer;
  }

  void _onBandPointerCancel(PointerCancelEvent e) {
    if (_reveal != null && e.pointer == _sessionPointer) {
      _pointerCancelled = true;
    }
  }

  @override
  void dispose() {
    // An interrupted gesture (route change, lifecycle, pointer loss) must
    // never leave a half-revealed panel behind: settle it closed.
    _reveal?.cancel();
    _reveal = null;
    super.dispose();
  }

  double get _openDistance =>
      MediaQuery.sizeOf(context).height * HomePersistentHeader._openFraction;

  void _onDragStart(DragStartDetails _) {
    if (_reveal != null) return;
    _dragDy = 0;
    _commitArmed = false;
    _pointerCancelled = false;
    _reveal = NotificationOverlay.beginReveal(context);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final s = _reveal;
    if (s == null) return;
    _dragDy += d.primaryDelta ?? 0;
    if (_dragDy < 0) _dragDy = 0; // the reveal never dips below closed
    final r = (_dragDy / _openDistance).clamp(0.0, 1.0);
    // One threshold haptic when the pull crosses the commit boundary —
    // the same "meaningful interaction" rule the handoff uses.
    if (!_commitArmed && r >= HomePersistentHeader._commitReveal) {
      _commitArmed = true;
      AzamanHaptics.threshold();
    } else if (_commitArmed && r < HomePersistentHeader._commitReveal) {
      _commitArmed = false;
    }
    s.update(r);
  }

  void _onDragEnd(DragEndDetails d) {
    final s = _reveal;
    _reveal = null;
    if (s == null) return;
    // A raw pointer cancellation (system interruption) arrived with this
    // same event: funnel to the cancel path — never commit on a lost
    // pointer, regardless of threshold or velocity.
    if (_pointerCancelled) {
      _sessionPointer = null;
      s.cancel();
      return;
    }
    _sessionPointer = null;
    final v = d.primaryVelocity ?? 0;
    final r = (_dragDy / _openDistance).clamp(0.0, 1.0);
    if (_commitArmed ||
        r >= HomePersistentHeader._commitReveal ||
        v > HomePersistentHeader._commitVelocity) {
      s.commit();
    } else {
      s.cancel();
    }
  }

  void _onDragCancel() {
    final s = _reveal;
    _reveal = null;
    _sessionPointer = null;
    _pointerCancelled = false;
    s?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final colors = homeColors(context, ref);
    final user = ref.watch(authProvider).user;
    final reduceMotion = !AzMotion.of(context).travel;
    final username = user?.username ?? '';

    // The member's own identity, top left: squircle avatar, name and
    // Azaman ID. Tapping it opens the profile. The menu button on the right
    // opens the shell's settings drawer.
    final identity = _IdentityBlock(
      colors: colors,
      username: username,
      azamanId: user?.azamanId,
      pictureUrl: user?.profilePictureUrl,
      onTap: () {
        AzamanHaptics.nav();
        pushWithVerticalTransition(context, const ProfileScreen());
      },
    );
    // The band is a fixed height, so the identity text scales only a little.
    final identityFixed = MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: MediaQuery.textScalerOf(
          context,
        ).clamp(maxScaleFactor: 1.15),
      ),
      child: identity,
    );
    final identityAnimated = reduceMotion
        ? identityFixed
        : identityFixed.animate().scale(
            begin: const Offset(0.96, 0.96),
            end: const Offset(1, 1),
            duration: 300.ms,
            curve: Curves.easeOutBack,
            alignment: Alignment.centerLeft,
          );

    final menuButton = Semantics(
      button: true,
      label: 'Settings',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () {
          AzamanHaptics.nav();
          widget.onOpenSettings?.call();
        },
        child: SizedBox(
          key: const ValueKey('home-settings-button'),
          width: 44,
          height: 44,
          child: Icon(
            HugeIconsStroke.menu02,
            size: 22,
            color: colors.textPrimary,
          ),
        ),
      ),
    );

    // The band: one row. Identity on the left; presence, notifications and
    // the menu on the right. The Presence button is a zero-size box while
    // presence is off, so the band is unchanged then.
    final controls = Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8 - HomePersistentHeader._squeezeTrim * HomeFit.of(context).squeeze,
        4,
        4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: identityAnimated,
            ),
          ),
          const PresenceHeaderButton(),
          const NotificationBell(),
          menuButton,
        ],
      ),
    );

    Widget band = SizedBox(
      key: const ValueKey('home-persistent-header'),
      height: HomePersistentHeader.bandHeightOf(context),
      child: Stack(
        children: [
          // The translucent surface — mounted only once the scroll tint
          // exists, so the resting band paints nothing at all and the
          // blur never runs at rest.
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: widget.scrollTint,
                builder: (context, tint, _) {
                  if (tint <= 0.01) return const SizedBox.shrink();
                  return ClipRect(
                    child: AzGlassBackdrop.builder(
                      sigma: 18 * tint,
                      builder: (context, tier) {
                        final solid = tier == AzGlassTier.solid;
                        return DecoratedBox(
                          key: const ValueKey('home-header-surface'),
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(
                              alpha: (solid ? 1 : 0.78) * tint,
                            ),
                            border: Border(
                              bottom: BorderSide(
                                color: colors.border.withValues(
                                  alpha: 0.6 * tint,
                                ),
                                width: 0.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
          controls,
        ],
      ),
    );

    // Entrance: the same block-0 choreography the in-flow header had —
    // identity arrives from the left. Removed under reduced motion.
    if (!reduceMotion) {
      band = band
          .animate()
          .fadeIn(duration: MotionTokens.control, curve: MotionTokens.enter)
          .slideX(
            begin: -0.04,
            end: 0,
            duration: MotionTokens.control,
            curve: MotionTokens.enter,
          );
    }

    // The bounded pull-down surface, then the handoff departure on top.
    final draggable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      onVerticalDragCancel: _onDragCancel,
      // Raw pointer plumbing (see _onBandPointerCancel): sits deeper than
      // the GestureDetector so its cancel marks the session BEFORE the
      // recognizer's end callback reads the flag.
      child: Listener(
        // Opaque: the band's own subtree is sparsely hit-testable, and
        // deferToChild would starve the listener of the raw events.
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onBandPointerDown,
        onPointerCancel: _onBandPointerCancel,
        child: band,
      ),
    );

    return AnimatedBuilder(
      animation: widget.handoff,
      builder: (context, _) {
        final t = widget.handoff.value;
        return IgnorePointer(
          ignoring: t > 0.01,
          child: Opacity(
            opacity: 1 - t,
            child: Transform.translate(
              offset: Offset(
                0,
                -(HomePersistentHeader.bandHeightOf(context) + 12) * t,
              ),
              child: draggable,
            ),
          ),
        );
      },
    );
  }
}

/// The member's identity on Home: a squircle avatar, the name and the
/// Azaman ID. One 48dp-high tap target that opens the profile.
class _IdentityBlock extends StatelessWidget {
  const _IdentityBlock({
    required this.colors,
    required this.username,
    required this.azamanId,
    required this.pictureUrl,
    required this.onTap,
  });

  final AzamanColors colors;
  final String username;
  final String? azamanId;
  final String? pictureUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = username.trim().isEmpty ? 'You' : username.trim();
    final id = (azamanId == null || azamanId!.trim().isEmpty)
        ? '\u2014'
        : azamanId!.trim();
    return Semantics(
      button: true,
      label: 'Your profile, $name, Azaman ID $id',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Hero(
                tag: 'profile-avatar',
                child: ChatAvatar(
                  key: const ValueKey('home-profile-avatar'),
                  imageUrl: pictureUrl,
                  name: name,
                  size: 44,
                  fallbackFill: colors.card,
                  fallbackInk: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      id,
                      key: const ValueKey('home-azaman-id'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3,
                        height: 1.2,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
