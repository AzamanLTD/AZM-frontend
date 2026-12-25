import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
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

  /// Release past the opening threshold: settle open.
  void commit() {
    _command = 1;
    notifyListeners();
  }

  /// Release below the threshold (or an interrupted/cancelled gesture):
  /// settle closed and remove the entry.
  void cancel() {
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
  late AnimationController _slideCtrl;
  late Animation<Offset> _slideAnim;

  /// How far the finger has moved the panel. The panel's position listens to
  /// it, so a drag moves the panel without building its rows again.
  final ValueNotifier<double> _drag = ValueNotifier<double>(0);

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

  // WORKSTREAM A — driven reveal state. In driven mode the panel's
  // vertical fraction (dy of screen height; 0 = open, negative = above
  // the top edge) is derived from the controller's reveal value. On
  // commit/cancel a short settle animation takes over FROM THE LIVE
  // FRACTION so the hand-off is continuous — never a jump to a canned
  // position.
  bool _drivenMode = false;
  bool _entranceStarted = false;
  NotificationRevealController? _driver;

  /// The continuous settle from a driven state (or the downward
  /// dismissal): animates a raw dy fraction from → to. The CONTROLLER is
  /// persistent (one per State — the panel's rebuild listener watches it,
  /// so it must never be swapped mid-flight); the TWEEN is re-created per
  /// settle with the live from/to fractions.
  late final AnimationController _settleCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Animation<double>? _settleAnim;
  bool _quietHoursEnabled = false;
  TimeOfDay _quietStart = const TimeOfDay(hour: 22, minute: 0);
  TimeOfDay _quietEnd = const TimeOfDay(hour: 7, minute: 0);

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
    Future.microtask(() {
      if (mounted) ref.read(notificationProvider.notifier).refresh();
    });
    // FIX 3 — submitted deposit continuations have NO five-minute clock:
    // they load on every open and leave only on authoritative
    // resolution. Same for the foreground-return sweep below.
    ref.read(depositContinuationsProvider.notifier).loadForUser(uid);
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _driver = widget.drivenReveal;
    _drivenMode = _driver != null;
    if (_drivenMode) {
      _driver!.addListener(_onDriverCommand);
      // Driven panels mount HIDDEN — the entrance animation never runs;
      // the finger supplies the position.
      _slideCtrl.value = 1.0;
    }
    // The non-driven entrance starts in didChangeDependencies: forward()
    // captures the controller's duration at call time, and the accessible
    // (reduced-motion) duration is only resolvable once the inherited
    // MediaQuery is available — starting it here would lock in the 420ms
    // default and animate under reduced motion.
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutQuart));
    _slideCtrl.forward();
    // REVIEW 4.1 — the grab handle no longer bobs on a repeating idle
    // loop. Idle motion exists only to be looked at; the handle is a
    // dismissal affordance, and its affordance is communicated by its
    // position and the panel's own arrival — not by a permanent shimmy.
    // (Motion in this panel now happens only on interaction: the driven
    // reveal, the settle hand-off and the drag dismissal.)
    _loadQuietHours();
  }

  Future<void> _loadQuietHours() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _quietHoursEnabled = prefs.getBool('quiet_hours_enabled') ?? false;
      final startHour = prefs.getInt('quiet_start_hour') ?? 22;
      final startMin = prefs.getInt('quiet_start_min') ?? 0;
      final endHour = prefs.getInt('quiet_end_hour') ?? 7;
      final endMin = prefs.getInt('quiet_end_min') ?? 0;
      _quietStart = TimeOfDay(hour: startHour, minute: startMin);
      _quietEnd = TimeOfDay(hour: endHour, minute: endMin);
    });
  }

  Future<void> _saveQuietHours() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('quiet_hours_enabled', _quietHoursEnabled);
    await prefs.setInt('quiet_start_hour', _quietStart.hour);
    await prefs.setInt('quiet_start_min', _quietStart.minute);
    await prefs.setInt('quiet_end_hour', _quietEnd.hour);
    await prefs.setInt('quiet_end_min', _quietEnd.minute);
  }

  bool _isCurrentlyQuietHours() {
    if (!_quietHoursEnabled) return false;
    final now = TimeOfDay.now();
    final nowMin = now.hour * 60 + now.minute;
    final startMin = _quietStart.hour * 60 + _quietStart.minute;
    final endMin = _quietEnd.hour * 60 + _quietEnd.minute;
    if (startMin <= endMin) {
      return nowMin >= startMin && nowMin < endMin;
    } else {
      // Spans midnight (e.g., 22:00 - 07:00)
      return nowMin >= startMin || nowMin < endMin;
    }
  }

  void _showQuietHoursSheet() {
    // NEW-B: Panel weight. With quiet hours enabled this body carries a
    // header, a description, a toggle and two time pickers — well past the
    // 45% whisper ceiling — and the Save row must stay reachable. Pinned.
    AzamanSheet.showPanel<void>(
      context,
      builder: (ctx, scrollController) => _QuietHoursSheet(
        enabled: _quietHoursEnabled,
        start: _quietStart,
        end: _quietEnd,
        scrollController: scrollController,
        onChanged: (enabled, start, end) {
          setState(() {
            _quietHoursEnabled = enabled;
            _quietStart = start;
            _quietEnd = end;
          });
          _saveQuietHours();
        },
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driver?.removeListener(_onDriverCommand);
    NotificationOverlay._panelMounted = false;
    _settleCtrl.dispose();
    _slideCtrl.dispose();
    _drag.dispose();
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
    // WORKSTREAM A: reduced motion receives direct state transitions — the
    // entrance/dismissal slide collapses to zero duration. MediaQuery is
    // not readable in initState, so the duration lands here (the first
    // build happens after dependencies resolve, before any animation can
    // matter — the same pattern the notification bell documents).
    _slideCtrl.duration = MotionTokens.accessibleDuration(
      context,
      const Duration(milliseconds: 420),
    );
    _settleCtrl.duration = MotionTokens.accessibleDuration(
      context,
      const Duration(milliseconds: 260),
    );
    if (!_entranceStarted && !_drivenMode) {
      _entranceStarted = true;
      _slideCtrl.forward();
    }
  }

  /// The driven command channel: every controller notification lands
  /// here. A reveal update is a plain position change; commit/cancel are
  /// consumed once and hand the panel to a continuous settle from the
  /// live fraction.
  void _onDriverCommand() {
    if (!mounted) return;
    switch (_driver!.command) {
      case 1: // commit
        _driver!.update(_driver!.reveal); // keep position; clear command
        _startSettle(from: _currentDrivenDy(), to: 0.0, thenRemove: false);
        break;
      case 2: // cancel
        _driver!.update(_driver!.reveal);
        _startSettle(from: _currentDrivenDy(), to: -0.92, thenRemove: true);
        break;
      default:
        // The panel's position listens to the driver itself.
        break;
    }
  }

  /// The live dy fraction while driven.
  double _currentDrivenDy() => -(1 - (_driver?.reveal ?? 0)) * 0.92;

  /// Animates the raw dy fraction [from] → [to]; when [thenRemove] the
  /// entry is removed at the end (settle-closed). Continuous with the
  /// live position — the settle always starts from where the panel
  /// actually is (the finger's last reveal, or the drag offset), never
  /// from a canned position.
  void _startSettle({
    required double from,
    required double to,
    required bool thenRemove,
  }) {
    _drivenMode = false;
    _settleAnim = Tween<double>(
      begin: from,
      end: to,
    ).animate(CurvedAnimation(parent: _settleCtrl, curve: Curves.easeOutCubic));
    if (thenRemove) {
      _settleCtrl.forward(from: 0).then((_) {
        if (mounted) widget.onClose();
      });
    } else {
      _settleCtrl.forward(from: 0).then((_) {
        // At rest. The panel answers to the finger and to its own closing
        // slide again, which an old settle would have held still.
        if (mounted && !_closing) setState(() => _settleAnim = null);
      });
    }
    setState(() {});
  }

  void _dismiss() => _slideCtrl.reverse().then((_) => widget.onClose());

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

  Widget _quietHoursChip(AzTwoTone tone) {
    final on = _isCurrentlyQuietHours();
    final ink = on ? tone.upper.textPrimary : tone.upper.textSecondary;
    return Semantics(
      button: true,
      label: on ? 'Quiet hours, on now' : 'Quiet hours',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _showQuietHoursSheet,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(HugeIconsSolid.moon01, size: 15, color: ink),
                const SizedBox(width: 5),
                Text(
                  on ? 'Quiet' : 'Quiet hrs',
                  style: TextStyle(
                    color: ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
        if (_quietHoursEnabled) _quietHoursChip(tone),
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
    // The panel's glass follows the shared tier rule: under Reduce effects
    // or high contrast it drops the blur and its fill turns opaque, with a
    // real edge, so the list never sits on a flat tint over sharp content.
    final solid = AzGlass.tierOf(context, ref) == AzGlassTier.solid;
    final topPad = MediaQuery.paddingOf(context).top;
    final screenH = MediaQuery.sizeOf(context).height;

    final panel = RepaintBoundary(
      child: SizedBox(
        height: screenH * 0.92,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(24),
          ),
          child: AzGlassBackdrop(
            sigma: 28,
            child: DefaultTextStyle(
              // The panel floats over the app with no page of its own, so it
              // takes the app's type from the theme.
              style:
                  (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
                      .copyWith(decoration: TextDecoration.none),
              child: Container(
                decoration: BoxDecoration(
                  color: solid
                      ? tone.upperFill
                      : colors.isDark
                      ? Colors.black.withValues(alpha: 0.75)
                      : Colors.white.withValues(alpha: 0.72),
                  border: solid
                      ? Border.all(
                          color: MediaQuery.highContrastOf(context)
                              ? colors.textSecondary
                              : colors.border,
                        )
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
      ),
    );

    return Stack(
      children: [
        GestureDetector(
          onTap: _dismiss,
          child: Container(color: Colors.transparent),
        ),
        AnimatedBuilder(
          // Everything that moves the panel. The panel itself is the child,
          // so moving it never builds its rows again.
          animation: Listenable.merge([
            _slideAnim,
            _settleCtrl,
            _drag,
            _driver,
          ]),
          child: GestureDetector(
            // WORKSTREAM A — the chrome's drag is BIDIRECTIONAL and
            // finger-attached. Upward stays the legacy dismissal; downward
            // now follows the finger too (the panel hangs from the top edge —
            // dragging it back down toward its origin dismisses it, matching
            // how it arrived). Drags that START on the notification list
            // itself are claimed by the list's own scrollable and never reach
            // this recognizer, so list scrolling stays a normal scroll.
            onVerticalDragStart: (_) => _drag.value = 0,
            onVerticalDragUpdate: (d) => _drag.value += d.primaryDelta ?? 0,
            onVerticalDragCancel: () => _drag.value = 0,
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              final drag = _drag.value;
              _drag.value = 0;
              if (v < -350 || drag < -80) {
                // Legacy upward dismissal.
                _dismiss();
              } else if (drag > 90 || v > 700) {
                // Downward dismissal: the panel settles DOWN past its origin
                // and the entry is removed.
                _startSettle(from: 0, to: 0.92, thenRemove: true);
              }
            },
            child: panel,
          ),
          builder: (_, child) {
            // WORKSTREAM A — one priority order for the panel's vertical
            // fraction: an in-flight settle (driven hand-off or downward
            // dismissal) wins; then the live driven reveal; then the
            // legacy finger drag; then the canned entrance animation.
            final double dy;
            if (_settleAnim != null) {
              dy = _settleAnim!.value;
            } else if (_drivenMode) {
              dy = _currentDrivenDy();
            } else if (_drag.value != 0) {
              dy = _drag.value / screenH;
            } else {
              dy = _slideAnim.value.dy;
            }
            return Transform.translate(
              offset: Offset(0, dy * screenH),
              child: child,
            );
          },
        ),
      ],
    );
  }
}

// ── Quiet Hours Bottom Sheet ─────────────────────────────────────────────────

class _QuietHoursSheet extends ConsumerStatefulWidget {
  final bool enabled;
  final TimeOfDay start;
  final TimeOfDay end;
  final void Function(bool enabled, TimeOfDay start, TimeOfDay end) onChanged;

  /// The sheet's own scroll controller, supplied by the Panel that hosts it.
  final ScrollController scrollController;

  const _QuietHoursSheet({
    required this.enabled,
    required this.start,
    required this.end,
    required this.onChanged,
    required this.scrollController,
  });

  @override
  ConsumerState<_QuietHoursSheet> createState() => _QuietHoursSheetState();
}

class _QuietHoursSheetState extends ConsumerState<_QuietHoursSheet> {
  late bool _enabled;
  late TimeOfDay _start;
  late TimeOfDay _end;

  @override
  void initState() {
    super.initState();
    _enabled = widget.enabled;
    _start = widget.start;
    _end = widget.end;
  }

  String _formatTime(TimeOfDay t) {
    final hour = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    final period = t.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:${t.minute.toString().padLeft(2, '0')} $period';
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;

    // NEW-B: the weight owns surface, radius and safe-area, so the old
    // Container and inline handle are deleted. Scrolls through the sheet's own
    // controller; Save is pinned below the scroll area.
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        HugeIconsSolid.moon01,
                        size: 22,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Quiet Hours',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Suppress non-urgent notifications during your quiet hours. Security alerts will still come through.',
                    style: TextStyle(color: colors.textTertiary, fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  // Enable toggle
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Enable Quiet Hours',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: _enabled,
                        activeColor: colors.accent,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_enabled) ...[
                    // Start time
                    GestureDetector(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _start,
                          builder: (_, child) => Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: Theme.of(
                                context,
                              ).colorScheme.copyWith(primary: colors.accent),
                            ),
                            child: child ?? const SizedBox(),
                          ),
                        );
                        if (picked != null) setState(() => _start = picked);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.border, width: 0.5),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              HugeIconsSolid.moon02,
                              size: 20,
                              color: colors.accent,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Start',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              _formatTime(_start),
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              HugeIconsStroke.arrowRight01,
                              size: 20,
                              color: colors.textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // End time
                    GestureDetector(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _end,
                          builder: (_, child) => Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: Theme.of(
                                context,
                              ).colorScheme.copyWith(primary: colors.accent),
                            ),
                            child: child ?? const SizedBox(),
                          ),
                        );
                        if (picked != null) setState(() => _end = picked);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.border, width: 0.5),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              HugeIconsSolid.sunrise,
                              size: 20,
                              color: colors.accent,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'End',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              _formatTime(_end),
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              HugeIconsStroke.arrowRight01,
                              size: 20,
                              color: colors.textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Save pinned.
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () {
                widget.onChanged(_enabled, _start, _end);
                Navigator.of(context).pop();
              },
              child: const Text(
                'Save',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
