import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show handleNotificationTap;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/notifications/notification_center.dart';
import 'package:azaman/screens/notifications/notification_chips.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/deposit_continuations.dart';
import 'package:azaman/services/launcher_drafts.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// WORKSTREAM A (2026-10-24) — the driven reveal hand-off.
///
/// The Home header's bounded pull-down progressively reveals this panel:
/// the finger owns the panel's position through [update]; on release the
/// session issues a single [commit] (the panel settles open) or [cancel]
/// (it animates back to closed and removes itself). The controller is a
/// dumb command channel — every piece of panel positioning, animation and
/// entry lifecycle stays inside [NotificationOverlay]'s state, so there
/// is exactly one owner per stage of the interaction.
class NotificationRevealController extends ChangeNotifier {
  NotificationRevealController();

  double _reveal = 0;
  double get reveal => _reveal;

  int _command = 0; // 0 none, 1 commit, 2 cancel
  int get command => _command;

  /// The finger moved: [t] is the 0..1 reveal progress. Clamped — the
  /// panel never renders beyond fully open, and a reversed drag below
  /// zero simply holds it closed.
  void update(double t) {
    final clamped = t.clamp(0.0, 1.0);
    if (clamped == _reveal) return;
    _reveal = clamped;
    notifyListeners();
  }

  double _velocity = 0;

  /// The finger's speed at release, in dp a second, down the screen.
  double get velocity => _velocity;

  /// Release past the opening threshold: settle open, at the finger's speed.
  void commit([double velocity = 0]) {
    _velocity = velocity;
    _command = 1;
    notifyListeners();
  }

  /// Release below the threshold (or an interrupted/cancelled gesture):
  /// settle closed and remove the entry.
  void cancel([double velocity = 0]) {
    _velocity = velocity;
    _command = 2;
    notifyListeners();
  }
}

class NotificationOverlay extends ConsumerStatefulWidget {
  final VoidCallback onClose;

  /// When non-null the panel is DRIVEN: it mounts hidden and its on-screen
  /// position follows [drivenReveal] instead of its own entrance animation.
  final NotificationRevealController? drivenReveal;

  const NotificationOverlay({
    super.key,
    required this.onClose,
    this.drivenReveal,
  });

  /// One panel at a time, ever. A second `show` while the centre is open
  /// (or mid-reveal) is a bounce, not a stacked second entry.
  static bool _panelMounted = false;

  static void show(BuildContext context) {
    if (_panelMounted) return;
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => NotificationOverlay(onClose: () => entry.remove()),
    );
    overlay.insert(entry);
  }

  /// Begins the finger-driven reveal: mounts the panel hidden above the
  /// top edge and returns the controller the caller drags. Returns null
  /// if a panel is already mounted (the bell tap handles that case).
  static NotificationRevealController? beginReveal(BuildContext context) {
    if (_panelMounted) return null;
    final overlay = Overlay.of(context);
    final controller = NotificationRevealController();
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => NotificationOverlay(
        onClose: () => entry.remove(),
        drivenReveal: controller,
      ),
    );
    overlay.insert(entry);
    return controller;
  }

  @override
  ConsumerState<NotificationOverlay> createState() => _State();
}

class _State extends ConsumerState<NotificationOverlay>
    with TickerProviderStateMixin, WidgetsBindingObserver, NotificationCenter {
  /// Where the panel is, as a part of the screen's height: 0 is open, below 0
  /// is above the top edge. ONE value for the finger, the arrival and the
  /// leaving, so each goes on from where the last one left the panel. Moving it
  /// never builds the panel's rows again.
  late final AnimationController _place = AnimationController.unbounded(
    vsync: this,
    value: _away,
  );

  /// Just out of sight: the panel is 0.92 of the screen high.
  static const double _away = -0.92;

  /// Critically damped: quick, and never past the place it goes to.
  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 340,
  );

  /// Whether the panel is on its way out.
  bool _leaving = false;

  /// The short message at the foot of the panel. The app's own snack bar
  /// lies under the panel, where nobody would read it.
  String? _message;
  Timer? _messageTimer;

  @override
  void say(String text) {
    if (!mounted || _closing) return;
    _messageTimer?.cancel();
    setState(() => _message = text);
    _messageTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _message = null);
    });
  }

  /// REVIEW 4.1 — set the moment a card's open action begins closing the
  /// panel so a second tap (or the dismiss tap underneath) can't fire a
  /// second navigation for the same notification.
  bool _closing = false;

  // Driven by the finger that pulls the panel down from a page's top: the
  // controller's reveal sets [_place]; at release a spring takes over from
  // there.
  bool _entranceStarted = false;
  NotificationRevealController? _driver;

  @override
  void initState() {
    super.initState();
    NotificationOverlay._panelMounted = true;
    // §C.3 — opening the notification centre is one of the three expiry
    // enforcement points. loadForUser drops anything whose five-minute
    // wall clock has lapsed; only unexpired drafts render as continuation
    // cards. LOCAL drafts never touch the server unread count.
    WidgetsBinding.instance.addObserver(this);
    final uid = ref.read(authProvider).user?.id;
    ref.read(launcherDraftsProvider.notifier).loadForUser(uid);
    // Opening the panel asks the server again, so it never shows a list that
    // was fresh an hour ago as if it were fresh now.
    // It asks once the panel has arrived: an answer that lands on the way would
    // build the rows again under the finger.
    // FIX 3 — submitted deposit continuations have NO five-minute clock:
    // they load on every open and leave only on authoritative
    // resolution. Same for the foreground-return sweep below.
    ref.read(depositContinuationsProvider.notifier).loadForUser(uid);
    _driver = widget.drivenReveal;
    _driver?.addListener(_onDriver);
    // Not driven: the arrival starts in didChangeDependencies, where it is
    // known whether the person asked for less movement.
    // REVIEW 4.1 — the grab handle no longer bobs on a repeating idle
    // loop. Idle motion exists only to be looked at; the handle is a
    // dismissal affordance, and its affordance is communicated by its
    // position and the panel's own arrival — not by a permanent shimmy.
    // (Motion in this panel now happens only on interaction: the driven
    // reveal, the settle hand-off and the drag dismissal.)
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driver?.removeListener(_onDriver);
    NotificationOverlay._panelMounted = false;
    _place.dispose();
    _askLater?.cancel();
    _messageTimer?.cancel();
    super.dispose();
  }

  /// §C.1 — returning to the foreground is the third expiry-enforcement
  /// point: drafts are re-read from storage and anything past its
  /// five-minute wall clock is dropped, not displayed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final uid = ref.read(authProvider).user?.id;
    ref.read(launcherDraftsProvider.notifier).loadForUser(uid);
    ref.read(depositContinuationsProvider.notifier).loadForUser(uid);
    readFeed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entranceStarted) return;
    _entranceStarted = true;
    // The finger may have moved, or let go, before this first frame.
    _driver == null ? _open() : _onDriver();
  }

  void _onDriver() {
    if (!mounted) return;
    final driver = _driver!;
    final speed = driver.velocity / MediaQuery.sizeOf(context).height;
    switch (driver.command) {
      case 1:
        _letGoOfDriver();
        _open(speed);
      case 2:
        _letGoOfDriver();
        _dismiss(speed);
      default:
        _place.value = _away * (1 - driver.reveal);
    }
  }

  void _letGoOfDriver() {
    _driver?.removeListener(_onDriver);
    _driver = null;
  }

  bool _arrived = false;
  Timer? _askLater;

  /// Moves the panel from where it is to [to]. [speed] is in screens a second.
  /// With less movement asked for, it is simply there.
  Future<void> _moveTo(double to, double speed) async {
    if (MotionTokens.accessibleDuration(context, const Duration(seconds: 1)) ==
        Duration.zero) {
      _place.value = to;
      return;
    }
    await _place.animateWith(
      SpringSimulation(_spring, _place.value, to, speed),
    );
  }

  void _open([double speed = 0]) {
    _leaving = false;
    unawaited(_moveTo(0, speed.clamp(0, 6)));
    if (_arrived) return;
    _arrived = true;
    _askLater = Timer(const Duration(milliseconds: 300), () {
      if (mounted) ref.read(notificationProvider.notifier).refresh();
    });
  }

  /// Sends the panel up and away from where it is, at the finger's speed. It is
  /// gone the moment it is out of sight.
  void _dismiss([double speed = 0]) => _leave(_away, math.min(speed, 0));

  void _leave(double edge, double speed) {
    if (_leaving) return;
    _leaving = true;
    late final VoidCallback watch;
    void gone() {
      _place.removeListener(watch);
      if (mounted && _leaving) widget.onClose();
    }

    watch = () {
      if (!_leaving) {
        // Caught by the finger on the way out.
        _place.removeListener(watch);
      } else if (_place.value.abs() >= edge.abs()) {
        gone();
      }
    };
    _place.addListener(watch);
    // It aims past the edge, so it is still quick when it gets there.
    unawaited(_moveTo(edge * 1.3, speed));
  }

  void _dragStart(DragStartDetails _) {
    if (_closing) return;
    _leaving = false;
    _place.stop();
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (_closing) return;
    _place.value += (d.primaryDelta ?? 0) / MediaQuery.sizeOf(context).height;
  }

  void _dragEnd(DragEndDetails d) {
    if (_closing) return;
    final height = MediaQuery.sizeOf(context).height;
    final v = d.primaryVelocity ?? 0;
    final moved = _place.value * height;
    if (v < -350 || (moved < -80 && v < 200)) {
      _dismiss(v / height);
    } else if (v > 700 || moved > 90) {
      // Pushed down: it goes on down and out.
      _leave(1, math.max(v / height, 0));
    } else {
      unawaited(_moveTo(0, 0));
    }
  }

  /// Closes the panel, then goes. The page stacks on what was under the
  /// panel, never on the panel while it is leaving. Whatever [go] needs is
  /// taken from the context before this is called: the panel is gone by then.
  void _leaveFor(VoidCallback go) {
    if (_closing) return;
    _closing = true;
    _dismiss();
    Future<void>.delayed(const Duration(milliseconds: 260), go);
  }

  @override
  void openRoute(String route) {
    final router = GoRouter.of(context);
    _leaveFor(() => router.push(route));
  }

  @override
  void openStoreOrder(String orderId) {
    final navigator = Navigator.of(context);
    _leaveFor(
      () => navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ShopOrderScreen(orderId: orderId),
        ),
      ),
    );
  }

  /// Opens a notification: marks it read, resolves its actionPayload
  /// through the shared canonical dispatcher, and either navigates to
  /// the verified destination (closing this overlay first, exactly like
  /// the hub closes itself before deep-linking) or tells the truth when
  /// there is no supported destination.
  @override
  void openNotification(AppNotification n) {
    // Never double-dispatch while the overlay is already closing.
    if (_closing) return;
    ref.read(notificationProvider.notifier).markAsRead(n.id);

    final action = NotificationSwipePlanner.resolveOpen(n);
    // REVIEW 4.2 — DELEGATED actions keep their ESTABLISHED imperative
    // behaviour (e.g. OPEN_CHAT's FriendChatScreen push). The overlay
    // hands the action to the pre-existing router handler after its own
    // dismissal dance: the router is captured BEFORE the async gap, the
    // handleNotificationTap call happens after the overlay has closed,
    // so the imperative screen stacks on MainWrapper, never on the
    // dying overlay.
    if (action.resolution == NotificationActionResolution.delegated) {
      final actionName = action.actionName!;
      final actionPayload = action.payload;
      _leaveFor(
        () => handleNotificationTap(
          action: actionName,
          actionPayload: actionPayload,
        ),
      );
      return;
    }
    switch (action.resolution) {
      case NotificationActionResolution.navigable:
        openRoute(action.route!);
      case NotificationActionResolution.unsupportedAction:
        // Truthful fallback: the payload names an action this app build
        // does not support. Saying nothing would make the tap feel dead;
        // pretending success would be a lie.
        say("This notification's action isn't available yet.");
      case NotificationActionResolution.informational:
        // Purely informational notice — opening it is just reading it.
        break;
      case NotificationActionResolution.delegated:
        // Unreachable: the guard above routes delegated actions through
        // the established imperative handler before this switch runs.
        // Kept explicit so the switch stays exhaustive and honest.
        break;
    }
  }

  /// §C.3 — canonical destination per surface. These are the SAME routes
  /// the launcher windows push; Resume pushes the canonical route with the
  /// draft's editable inputs as extra, never an invented route.
  String _draftRoute(LauncherSurface surface) => switch (surface) {
    LauncherSurface.send => '/send',
    LauncherSurface.withdraw => '/withdraw',
    LauncherSurface.addCash => '/deposit',
    LauncherSurface.convert => '/convert',
  };

  String _draftTitle(LauncherSurface surface) => switch (surface) {
    LauncherSurface.send => 'Continue sending',
    LauncherSurface.withdraw => 'Continue withdrawal',
    LauncherSurface.addCash => 'Continue adding cash',
    LauncherSurface.convert => 'Continue conversion estimate',
  };

  IconData _draftIcon(LauncherSurface surface) => switch (surface) {
    LauncherSurface.send => HugeIconsStroke.sent,
    LauncherSurface.withdraw => HugeIconsStroke.arrowDownLeft01,
    LauncherSurface.addCash => HugeIconsStroke.creditCardAdd,
    LauncherSurface.convert => HugeIconsStroke.arrowDataTransferVertical,
  };

  /// §C.3 Resume — dismiss the panel FIRST (the same guard-and-order the
  /// notification dispatcher uses), then push the canonical route once.
  /// A second tap cannot double-navigate: `_closing` latches.
  void _resumeDraft(LauncherDraft draft) {
    if (_closing) return;
    HapticFeedback.lightImpact();
    final router = GoRouter.of(context);
    final route = _draftRoute(draft.surface);
    final payload = Map<String, dynamic>.from(draft.payload);
    _leaveFor(() => router.push(route, extra: payload));
  }

  // FIX 3 — the submitted-deposits section. Semantically DISTINCT from
  // the five-minute draft cards above: these are transactions the user
  // already instructed — their continuation survives every form-draft
  // TTL and leaves this list only when the ledger authoritatively
  // resolves them (settled/failed), because no cancellation endpoint
  // exists. There is deliberately NO destructive swipe here: discarding
  // a local form draft is a convenience; "removing" a submitted
  // operation would be a lie about money that may still move.
  Widget _buildSubmittedDepositsSection(
    AzamanColors colors,
    List<DepositContinuation> continuations,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Deposits in progress',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                decoration: TextDecoration.none,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ...continuations.map((c) {
            final ref = c.reference.trim();
            final short = ref.length > 14
                ? '…${ref.substring(ref.length - 12)}'
                : ref;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.accent, width: 0.8),
                ),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.accentSurface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        HugeIconsStroke.creditCardAdd,
                        size: 19,
                        color: colors.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add Cash — deposit in progress',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'Instruction $short sent — this is not a saved '
                            'form, so it stays until the deposit is '
                            'confirmed.',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _resumeDeposit(c),
                      style: TextButton.styleFrom(
                        backgroundColor: colors.accentSurface,
                        foregroundColor: colors.accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Check status',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  /// FIX 3 — resume a submitted deposit: same guard-and-order as a draft
  /// resume, but the route extra carries ONLY the durable reference —
  /// the deposit surface reconciles it against the ledger on arrival.
  void _resumeDeposit(DepositContinuation continuation) {
    if (_closing) return;
    HapticFeedback.lightImpact();
    final router = GoRouter.of(context);
    _leaveFor(
      () => router.push(
        '/deposit',
        extra: {'pendingReference': continuation.reference},
      ),
    );
  }

  /// §C.3 — the local continuation section. One row per unexpired draft:
  /// Resume reopens the canonical launcher surface with the stored
  /// editable inputs; a left/right swipe permanently discards the draft
  /// (an explicit user action — a refresh can never resurrect it).
  Widget _buildContinuationSection(
    AzamanColors colors,
    List<LauncherDraft> drafts,
    int nowMs,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Continue where you left off',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                decoration: TextDecoration.none,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ...drafts.map((d) {
            final expired = d.isExpiredAt(nowMs);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Dismissible(
                key: ValueKey('launcher_draft_${d.id}'),
                direction: DismissDirection.horizontal,
                // Swipe-away is the PERMANENT discard of this local
                // draft (and its stored editable state). It never
                // touches server notifications or any transaction.
                onDismissed: (_) {
                  AzamanHaptics.selection();
                  ref.read(launcherDraftsProvider.notifier).discardDraft(d.id);
                },
                background: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.only(left: 20),
                  decoration: BoxDecoration(
                    color: colors.danger,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    HugeIconsStroke.delete02,
                    color: Colors.white,
                  ),
                ),
                secondaryBackground: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                    color: colors.danger,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    HugeIconsStroke.delete02,
                    color: Colors.white,
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.divider, width: 0.8),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: colors.accentSurface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _draftIcon(d.surface),
                          size: 19,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _draftTitle(d.surface),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              'Saved locally ${d.minutesLeftAt(nowMs)}',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        // An expired card cannot Resume; the next
                        // loadForUser sweep removes it.
                        onPressed: expired ? null : () => _resumeDraft(d),
                        style: TextButton.styleFrom(
                          backgroundColor: colors.accentSurface,
                          foregroundColor: colors.accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Resume',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  /// What only the panel shows, above everything on the lower tone: money
  /// already instructed, then forms saved on this phone.
  ///
  /// Drafts and deposits are LOCAL and belong to one member. They are shown
  /// only while the state's own user is the member signed in now, so a direct
  /// account switch or a late read can never show somebody else's.
  @override
  List<Widget> centerExtras(BuildContext context, AzTwoTone tone) {
    final uid = ref.watch(authProvider).user?.id;
    final draftState = ref.watch(launcherDraftsProvider);
    final drafts = draftState.userId != null && draftState.userId == uid
        ? draftState.drafts
        : const <LauncherDraft>[];
    final depositState = ref.watch(depositContinuationsProvider);
    final deposits = depositState.userId != null && depositState.userId == uid
        ? depositState.continuations
        : const <DepositContinuation>[];
    return [
      if (deposits.isNotEmpty) ...[
        const SizedBox(height: 14),
        _buildSubmittedDepositsSection(tone.lower, deposits),
      ],
      if (drafts.isNotEmpty) ...[
        const SizedBox(height: 14),
        _buildContinuationSection(
          tone.lower,
          drafts,
          DateTime.now().millisecondsSinceEpoch,
        ),
      ],
    ];
  }

  Widget _header(AzTwoTone tone) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 6, 14, 0),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Notifications',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 27,
                letterSpacing: -0.8,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (ref.watch(unreadCountProvider) > 0)
          NotificationHeaderButton(
            key: const ValueKey('notification-panel-read-all'),
            icon: HugeIconsStroke.tickDouble02,
            label: 'Mark all read',
            onTap: markingAllRead ? null : markAllRead,
          ),
        NotificationHeaderButton(
          key: const ValueKey('notification-panel-settings'),
          icon: HugeIconsStroke.settings02,
          label: 'Notification settings',
          onTap: () => openRoute(AzRoutes.notificationPreferences),
        ),
      ],
    ),
  );

  /// The two tones, in one scroll under the fixed header. The upper tone is
  /// the panel's own glass; the lower one is the member's card colour.
  Widget _body(AzTwoTone tone) => CustomScrollView(
    key: const ValueKey('notification-panel-scroll'),
    slivers: [
      SliverToBoxAdapter(
        child: Stack(
          children: [
            Positioned.fill(
              child: AzDoodleWallpaper(
                page: DoodlePage.home,
                ink: tone.upper.textPrimary,
                originY: 56,
                fadeBottom: AzTwoToneFrame.doodleFade,
              ),
            ),
            HomePanelScope(
              colors: tone.upper,
              child: centerUpper(context, tone),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: AzTwoToneFrame.blendHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tone.lowerFill.withValues(alpha: 0), tone.lowerFill],
              ),
            ),
          ),
        ),
      ),
      DecoratedSliver(
        decoration: BoxDecoration(color: tone.lowerFill),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: HomePanelScope(
                colors: tone.lower,
                child: centerLower(context, tone),
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 34)),
            // A short list still ends on the lower tone.
            const SliverFillRemaining(
              hasScrollBody: false,
              child: SizedBox.shrink(),
            ),
          ],
        ),
      ),
    ],
  );

  /// The grab handle: outside the scroll, so a drag that starts on it always
  /// moves the panel.
  Widget _handle(AzTwoTone tone) => Semantics(
    button: true,
    label: 'Close notifications',
    onTap: _dismiss,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.5],
          colors: [tone.lowerFill.withValues(alpha: 0), tone.lowerFill],
        ),
      ),
      child: SizedBox(
        height: 34,
        child: Center(
          child: Container(
            width: 100,
            height: 5,
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              color: tone.lower.textPrimary.withValues(alpha: 0.30),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _messageBar(AzTwoTone tone) {
    final text = _message;
    return AnimatedSwitcher(
      duration: MotionTokens.accessibleDuration(
        context,
        const Duration(milliseconds: 260),
      ),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, t) => FadeTransition(
        opacity: t,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.6),
            end: Offset.zero,
          ).animate(t),
          child: child,
        ),
      ),
      child: text == null
          ? const SizedBox.shrink()
          : Semantics(
              key: ValueKey(text),
              liveRegion: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: ShapeDecoration(
                  color: tone.lower.isDark
                      ? Colors.white
                      : const Color(0xFF0B1220),
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(34),
                  ),
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    color: tone.lower.isDark
                        ? const Color(0xFF0B1220)
                        : Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final colors = theme.colors;
    final tone = AzTwoTone.of(theme);
    // One solid ground. A live blur of the page behind had to be worked out
    // again on every frame of the way in and out, and a phone could not keep up.
    final topPad = MediaQuery.paddingOf(context).top;
    final screenH = MediaQuery.sizeOf(context).height;

    final panel = RepaintBoundary(
      child: SizedBox(
        height: screenH * 0.92,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(24),
          ),
          child: DefaultTextStyle(
            // The panel floats over the app with no page of its own, so it
            // takes the app's type from the theme.
            style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
                .copyWith(decoration: TextDecoration.none),
            child: Container(
              decoration: BoxDecoration(
                color: tone.upperFill,
                border: MediaQuery.highContrastOf(context)
                    ? Border.all(color: colors.textSecondary)
                    : null,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(24),
                ),
              ),
              child: AzTwoToneScope(
                tone: tone,
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: topPad),
                        Stack(
                          children: [
                            Positioned.fill(
                              child: AzDoodleWallpaper(
                                page: DoodlePage.home,
                                ink: tone.upper.textPrimary,
                              ),
                            ),
                            HomePanelScope(
                              colors: tone.upper,
                              child: _header(tone),
                            ),
                          ],
                        ),
                        Expanded(child: _body(tone)),
                      ],
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _handle(tone),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 40,
                      child: _messageBar(tone),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        GestureDetector(
          onTap: _dismiss,
          child: Container(color: Colors.transparent),
        ),
        AnimatedBuilder(
          animation: _place,
          child: GestureDetector(
            // The panel follows the finger both ways. A drag that starts on the
            // list is the list's own and scrolls it.
            onVerticalDragStart: _dragStart,
            onVerticalDragUpdate: _dragUpdate,
            onVerticalDragCancel: () {
              if (!_closing && !_leaving) unawaited(_moveTo(0, 0));
            },
            onVerticalDragEnd: _dragEnd,
            child: panel,
          ),
          builder: (_, child) => Transform.translate(
            offset: Offset(0, _place.value * screenH),
            child: child,
          ),
        ),
      ],
    );
  }
}
