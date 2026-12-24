import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/top_edge_fade.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/launcher_drafts.dart';
import 'package:azaman/services/deposit_continuations.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/router/app_router.dart' show handleNotificationTap;
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/notifications/notification_actions.dart';
import 'package:azaman/screens/notifications/notification_row.dart';
import 'package:azaman/screens/notifications/notification_states.dart';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:go_router/go_router.dart';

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
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _slideCtrl;
  late Animation<Offset> _slideAnim;
  int _tab = 0;
  double _drag = 0;

  /// The one row left open by a swipe; opening another closes it.
  final ValueNotifier<String?> _openRow = ValueNotifier<String?>(null);

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  late final NotificationActionRunner _runner = NotificationActionRunner(
    ref: ref,
    open: _openNotification,
    say: _say,
  );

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
      if (mounted) _refresh();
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
    _openRow.dispose();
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
        setState(() {});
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
      _settleCtrl.forward(from: 0);
    }
    setState(() {});
  }

  void _dismiss() => _slideCtrl.reverse().then((_) => widget.onClose());

  /// Opens a notification: marks it read, resolves its actionPayload
  /// through the shared canonical dispatcher, and either navigates to
  /// the verified destination (closing this overlay first, exactly like
  /// the hub closes itself before deep-linking) or tells the truth when
  /// there is no supported destination.
  void _openNotification(AppNotification n) {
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
      _closing = true;
      _dismiss();
      Future<void>.delayed(const Duration(milliseconds: 260), () {
        handleNotificationTap(action: actionName, actionPayload: actionPayload);
      });
      return;
    }
    switch (action.resolution) {
      case NotificationActionResolution.navigable:
        final route = action.route!;
        final router = GoRouter.of(context);
        _closing = true;
        _dismiss();
        // Push after the overlay reverse completes so the deep-link stacks
        // on MainWrapper, not on top of a dying overlay. The router is
        // captured BEFORE the async gap; the overlay widget itself is
        // disposed by then, so nothing may touch its context here.
        Future<void>.delayed(const Duration(milliseconds: 260), () {
          router.push(route);
        });
      case NotificationActionResolution.unsupportedAction:
        // Truthful fallback: the payload names an action this app build
        // does not support. Saying nothing would make the tap feel dead;
        // pretending success would be a lie.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("This notification's action isn't available yet."),
            duration: Duration(seconds: 2),
          ),
        );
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
    LauncherSurface.send => Icons.send_rounded,
    LauncherSurface.withdraw => Icons.south_west_rounded,
    LauncherSurface.addCash => Icons.add_card_rounded,
    LauncherSurface.convert => Icons.swap_vert_circle_rounded,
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
    _closing = true;
    _dismiss();
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      router.push(route, extra: payload);
    });
  }

  // REVIEW 4.1 — classification is AUTHORITATIVE on the server's explicit
  // NotificationCategory. Title keyword matching survives only as the
  // LEGACY fallback for old `general` notifications (which predate the
  // category field) and can never override or re-file an explicit
  // category. A notification the server filed as MONEY is a money
  // notification whatever its title says — and vice versa.

  bool _isSystem(AppNotification n) {
    if (n.category == NotificationCategory.system ||
        n.category == NotificationCategory.adminSystem ||
        n.category == NotificationCategory.vendorPriority) {
      return true;
    }
    if (n.category != NotificationCategory.general) return false;
    // Legacy fallback only.
    final t = (n.title + n.body).toLowerCase();
    return t.contains('cfo') ||
        t.contains('balance low') ||
        t.contains('low balance');
  }

  bool _isMoney(AppNotification n) {
    if (n.category == NotificationCategory.money) return true;
    if (n.category != NotificationCategory.general) return false;
    // Legacy fallback only.
    final t = n.title.toLowerCase();
    return t.contains('deposit') ||
        t.contains('withdraw') ||
        t.contains('transfer') ||
        t.contains('payment') ||
        t.contains('vault') ||
        t.contains('susu') ||
        t.contains('route') ||
        t.contains('auction') ||
        t.contains('escrow') ||
        t.contains('invoice');
  }

  bool _isSocial(AppNotification n) {
    if (n.category == NotificationCategory.social ||
        n.category == NotificationCategory.chat) {
      return true;
    }
    if (n.category != NotificationCategory.general) return false;
    // Legacy fallback only: old uncategorised mail that is not money or
    // system surfaces under Social.
    return !_isMoney(n) && !_isSystem(n);
  }

  // Business notification card — shown when the Business tab is selected.
  // Business notifications (NEW_ORDER, KYB_STATUS_CHANGED, etc.) live on a
  // separate API + screen, so we show a summary card with a deep-link.
  Widget _buildBusinessSection(
    BuildContext context,
    AzamanColors colors,
    int unread,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.onClose();
              // NEW-A: canonical business notifications route.
              context.push(AzRoutes.businessNotifications);
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.divider, width: 0.5),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.storefront_rounded,
                      size: 22,
                      color: colors.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Business Notifications',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          unread > 0
                              ? '$unread unread notification${unread == 1 ? '' : 's'}'
                              : 'All caught up',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (unread > 0)
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: colors.danger,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        '$unread',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: colors.textSecondary,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'New orders, KYB updates, and other business alerts appear here.',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  bool _isSecurity(AppNotification n) =>
      n.category == NotificationCategory.securityAccount;

  bool _matchesTab(AppNotification n, int tab) {
    switch (tab) {
      case 0:
        return !n.isRead;
      case 1:
        return _isMoney(n);
      case 2:
        return _isSocial(n);
      case 3:
        return _isSecurity(n);
      case 4:
        return _isSystem(n);
      default:
        return false;
    }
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
                        Icons.add_card_rounded,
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
    _closing = true;
    _dismiss();
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      router.push(
        '/deposit',
        extra: {'pendingReference': continuation.reference},
      );
    });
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
                    Icons.delete_outline_rounded,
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
                    Icons.delete_outline_rounded,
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

  /// The type filters: one row of chips, each a tonal squircle icon, the
  /// name and the unread count, with a 48dp tap height. The same badges the
  /// rows wear, so a filter and what it shows read as one family.
  Widget _filterBar(
    AzamanColors colors,
    List<(int, IconData, Color, String, int)> items,
  ) {
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (idx, icon, tint, label, count) = items[i];
          final sel = _tab == idx;
          final ink = colors.isDark
              ? Color.lerp(tint, Colors.white, 0.4)!
              : tint;
          return Semantics(
            button: true,
            selected: sel,
            label: count > 0 ? '$label, $count unread' : label,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _tab = idx);
              },
              child: Center(
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.only(left: 6, right: 14),
                  decoration: ShapeDecoration(
                    color: sel ? colors.accent : colors.softSurface,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: sel
                              ? Colors.white.withValues(alpha: 0.22)
                              : ink.withValues(alpha: 0.16),
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 16,
                          color: sel ? Colors.white : ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        label,
                        style: TextStyle(
                          color: sel ? Colors.white : colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      if (count > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '$count',
                          style: TextStyle(
                            color: sel
                                ? Colors.white.withValues(alpha: 0.85)
                                : colors.textTertiary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    // The panel's glass follows the shared tier rule: under Reduce effects
    // or high contrast it drops the blur and its fill turns opaque, with a
    // real edge, so the list never sits on a flat tint over sharp content.
    final solid = AzGlass.tierOf(context, ref) == AzGlassTier.solid;
    final topPad = MediaQuery.of(context).padding.top;
    final screenH = MediaQuery.of(context).size.height;
    final hasBiz = ref.watch(myBusinessProvider).profile != null;
    final bizUnread = ref.watch(bizUnreadCountProvider);
    // REVIEW 4.1 — the visible list is derived from the ONE canonical
    // server-notification source (notificationProvider), never from a
    // hand-picked subset of category slices. The previous three-way merge
    // (general + security + vendor) silently omitted every notification
    // the server explicitly categorised as money, social, chat or
    // system — supported by the model and provider, invisible here.
    // Deriving from the single source also makes omission and duplicates
    // structurally impossible: every notification appears exactly once.
    final allN = [...ref.watch(notificationProvider)]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final filtered = allN.where((n) => _matchesTab(n, _tab)).toList();
    final unread =
        allN.where((n) => !n.isRead).length + (hasBiz ? bizUnread : 0);
    final sysCnt = allN.where(_isSystem).length;
    final money = allN.where(_isMoney).length;
    final social = allN.where(_isSocial).length;
    final secCnt = allN.where(_isSecurity).length;

    // §C.3 — LOCAL continuation drafts: a distinct source, rendered above
    // the category card. They are NOT server notifications — the unread
    // count above is untouched — and never re-filed into a category.
    //
    // REVIEW GAP 4 — RENDER GATE: the centre renders drafts ONLY when
    // the draft state's userId matches the CURRENT authenticated user.
    // A stale in-flight load, a direct account switch or a session
    // invalidation can leave the state momentarily owned by the previous
    // user; those records never reach the screen.
    final draftState = ref.watch(launcherDraftsProvider);
    // REVIEW FOLLOW-UP P1 — WATCH, not read: the render gate must
    /// re-evaluate the moment the session identity changes (direct
    /// account switch included), without depending on some unrelated
    /// provider update happening to trigger a rebuild.
    final currentUid = ref.watch(authProvider).user?.id;
    final drafts =
        (draftState.userId != null && draftState.userId == currentUid)
        ? draftState.drafts
        : const <LauncherDraft>[];

    // FIX 3 — SUBMITTED deposit continuations: a separate lifecycle with
    // its own authority. A deposit that was already instructed never
    // disappears because a form-draft clock expired. Same render gate:
    // only the active user's continuations are shown.
    final contState = ref.watch(depositContinuationsProvider);
    final continuations =
        (contState.userId != null && contState.userId == currentUid)
        ? contState.continuations
        : const <DepositContinuation>[];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Build the body: business tab shows a link to business notifications,
    // other tabs show the filtered notification list.
    final showBusinessTab = _tab == 5 && hasBiz;

    return Stack(
      children: [
        GestureDetector(
          onTap: _dismiss,
          child: Container(color: Colors.transparent),
        ),
        AnimatedBuilder(
          // The settle controller carries the driven reveal hand-off and
          // the downward dismissal — without it in the listenable the
          // panel would freeze at the hand-off position (the controller
          // ticks but nobody rebuilds).
          animation: Listenable.merge([_slideAnim, _settleCtrl]),
          builder: (_, __) {
            // WORKSTREAM A — one priority order for the panel's vertical
            // fraction: an in-flight settle (driven hand-off or downward
            // dismissal) wins; then the live driven reveal; then the
            // legacy finger drag; then the canned entrance animation.
            final double dy;
            if (_settleAnim != null) {
              dy = _settleAnim!.value;
            } else if (_drivenMode) {
              dy = _currentDrivenDy();
            } else if (_drag != 0) {
              dy = _drag / screenH;
            } else {
              dy = _slideAnim.value.dy;
            }
            final off = Offset(0, dy);
            return Transform.translate(
              offset: Offset(0, off.dy * screenH),
              child: GestureDetector(
                // WORKSTREAM A — the chrome's drag is BIDIRECTIONAL and
                // finger-attached. Upward stays the legacy dismissal;
                // downward now follows the finger too (the panel hangs
                // from the top edge — dragging it back down toward its
                // origin dismisses it, matching how it arrived). Drags
                // that START on the notification list itself are claimed
                // by the list's own scrollable and never reach this
                // recognizer, so list scrolling stays a normal scroll.
                onVerticalDragStart: (d) {
                  setState(() => _drag = 0);
                },
                onVerticalDragUpdate: (d) {
                  final delta = d.primaryDelta ?? 0;
                  if (delta != 0) {
                    setState(() => _drag += delta);
                  }
                },
                onVerticalDragCancel: () {
                  setState(() => _drag = 0);
                },
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -350 || _drag < -80) {
                    // Legacy upward dismissal.
                    _drag = 0;
                    _dismiss();
                  } else if (_drag > 90 || v > 700) {
                    // Downward dismissal: the panel settles DOWN past
                    // its origin and the entry is removed.
                    _drag = 0;
                    _startSettle(from: 0, to: 0.92, thenRemove: true);
                  } else {
                    setState(() => _drag = 0);
                  }
                },
                child: SizedBox(
                  height: screenH * 0.92,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(24),
                    ),
                    child: AzGlassBackdrop(
                      sigma: 28,
                      child: DefaultTextStyle(
                        style: const TextStyle(decoration: TextDecoration.none),
                        child: Container(
                          decoration: BoxDecoration(
                            color: solid
                                ? (colors.isDark ? Colors.black : Colors.white)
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(height: topPad + 14),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  children: [
                                    // Overflow-safe title (pre-existing
                                    // defect surfaced by the Workstream A
                                    // tests): at 400dp and below — and at
                                    // large text scales — the trailing
                                    // controls (quiet-hours chip, gear,
                                    // Read all) alone can exceed the row.
                                    // The title yields first, with a clean
                                    // ellipsis fallback; at normal widths
                                    // nothing changes.
                                    Flexible(
                                      child: Text(
                                        'Notifications',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    // Quiet hours indicator
                                    if (_quietHoursEnabled)
                                      GestureDetector(
                                        onTap: _showQuietHoursSheet,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          margin: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _isCurrentlyQuietHours()
                                                ? colors.accent.withValues(
                                                    alpha: 0.15,
                                                  )
                                                : colors.softSurface,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                HugeIconsSolid.moon01,
                                                size: 13,
                                                color: _isCurrentlyQuietHours()
                                                    ? colors.accent
                                                    : colors.textTertiary,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                _isCurrentlyQuietHours()
                                                    ? 'Quiet'
                                                    : 'Quiet hrs',
                                                style: TextStyle(
                                                  color:
                                                      _isCurrentlyQuietHours()
                                                      ? colors.accent
                                                      : colors.textTertiary,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  decoration:
                                                      TextDecoration.none,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    // Settings gear
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _showQuietHoursSheet,
                                      child: Container(
                                        width: 48,
                                        height: 48,
                                        alignment: Alignment.center,
                                        color: Colors.transparent,
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: colors.softSurface,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Icon(
                                            HugeIconsSolid.settings02,
                                            size: 15,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      key: const ValueKey(
                                        'notification-panel-read-all',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _markAllRead,
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        alignment: Alignment.center,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.accentSurface,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                HugeIconsSolid
                                                    .checkmarkCircle02,
                                                size: 13,
                                                color: colors.accent,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                'Read all',
                                                style: TextStyle(
                                                  color: colors.accent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  decoration:
                                                      TextDecoration.none,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (continuations.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                _buildSubmittedDepositsSection(
                                  colors,
                                  continuations,
                                ),
                              ],
                              if (drafts.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                _buildContinuationSection(
                                  colors,
                                  drafts,
                                  nowMs,
                                ),
                              ],
                              const SizedBox(height: 10),
                              _filterBar(colors, [
                                (
                                  0,
                                  HugeIconsStroke.notification01,
                                  NotificationKind.system.color,
                                  'Unread',
                                  unread,
                                ),
                                (
                                  1,
                                  HugeIconsStroke.moneyReceiveFlow01,
                                  NotificationKind.money.color,
                                  'Money',
                                  money,
                                ),
                                (
                                  2,
                                  HugeIconsStroke.userGroup,
                                  NotificationKind.social.color,
                                  'Social',
                                  social,
                                ),
                                (
                                  3,
                                  HugeIconsStroke.lockKey,
                                  NotificationKind.security.color,
                                  'Security',
                                  secCnt,
                                ),
                                (
                                  4,
                                  HugeIconsStroke.shield01,
                                  NotificationKind.system.color,
                                  'System',
                                  sysCnt,
                                ),
                                if (hasBiz)
                                  (
                                    5,
                                    HugeIconsStroke.store01,
                                    NotificationKind.order.color,
                                    'Business',
                                    bizUnread,
                                  ),
                              ]),
                              const SizedBox(height: 8),
                              Expanded(
                                // Rows dissolve into the panel at both ends
                                // instead of meeting a hard line.
                                child: TopEdgeFade(
                                  extent: 14,
                                  child: TopEdgeFade.bottom(
                                    extent: 18,
                                    child: showBusinessTab
                                        ? _buildBusinessSection(
                                            context,
                                            colors,
                                            bizUnread,
                                          )
                                        : filtered.isEmpty
                                        ? _emptyState(colors, allN.isEmpty)
                                        : _buildGroupedList(filtered, colors),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 10,
                                  top: 6,
                                ),
                                child: Center(
                                  child: Container(
                                    width: 100,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: colors.textTertiary.withValues(
                                        alpha: 0.35,
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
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
          },
        ),
      ],
    );
  }

  Future<void> _refresh() => ref.read(notificationProvider.notifier).refresh();

  /// Marks everything read and says what the server answered.
  Future<void> _markAllRead() async {
    HapticFeedback.lightImpact();
    final updated = await ref
        .read(notificationProvider.notifier)
        .markAllAsRead();
    if (!mounted) return;
    if (updated == null) {
      _say("Couldn't reach the server. We'll retry next time you open this.");
    } else if (updated > 0) {
      _say('Marked $updated notification${updated == 1 ? '' : 's'} as read.');
    }
  }

  /// What the list says when it has no rows: a stand-in while the first
  /// answer is on its way, the failure when the server could not be reached,
  /// and "nothing here" only when the server answered.
  Widget _emptyState(AzamanColors colors, bool nothingAtAll) {
    final load = ref.watch(notificationLoadProvider);
    // Idle means nothing has been asked yet (no session token): that is
    // not an answer, so it is not "all caught up" either.
    if (nothingAtAll &&
        (load == NotificationLoadState.loading ||
            load == NotificationLoadState.idle)) {
      return SingleChildScrollView(
        child: NotificationSkeleton(color: colors.divider),
      );
    }
    if (nothingAtAll && load == NotificationLoadState.failed) {
      return SingleChildScrollView(
        child: NotificationMessage(
          icon: HugeIconsStroke.wifiDisconnected01,
          title: "Couldn't load notifications",
          body: 'Check your connection, then try again.',
          ink: colors.textPrimary,
          inkSecondary: colors.textSecondary,
          actionLabel: 'Try again',
          onAction: _refresh,
        ),
      );
    }
    return SingleChildScrollView(
      child: NotificationMessage(
        icon: _tab == 0
            ? HugeIconsStroke.checkmarkCircle01
            : HugeIconsStroke.notificationOff01,
        title: _tab == 0 ? "You're all caught up" : 'Nothing here',
        body: _tab == 0
            ? 'New activity on your money, orders and chats shows up here.'
            : 'Nothing in this category yet.',
        ink: colors.textPrimary,
        inkSecondary: colors.textSecondary,
      ),
    );
  }

  /// The friend whose chat a notification's payload names, if the member has
  /// that chat (so a Mute really has something to mute).
  Map<String, dynamic>? _friendOf(
    AppNotification n,
    List<Map<String, dynamic>> friends,
  ) {
    final id = NotificationSwipePlanner.chatId(n);
    if (id == null) return null;
    for (final f in friends) {
      if ((f['friendshipId'] ?? f['id'])?.toString() == id) return f;
    }
    return null;
  }

  // ── Date-grouped notification list ──────────────────────────────────────────
  Widget _buildGroupedList(List<AppNotification> items, AzamanColors colors) {
    final friends = ref.watch(friendProvider).friends;
    final groups = <String, List<AppNotification>>{};
    final now = DateTime.now();
    for (final n in items) {
      groups
          .putIfAbsent(notificationDayLabel(n.createdAt, now), () => [])
          .add(n);
    }
    final present = [
      for (final label in notificationDayOrder)
        if (groups.containsKey(label)) label,
    ];
    final load = ref.watch(notificationLoadProvider);

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: present.length + 1,
      itemBuilder: (_, index) {
        if (index == 0) {
          return load == NotificationLoadState.failed
              ? NotificationStaleBanner(
                  ink: colors.textPrimary,
                  inkSecondary: colors.textSecondary,
                  onRetry: _refresh,
                )
              : const SizedBox.shrink();
        }
        final sectionIdx = index - 1;
        final label = present[sectionIdx];
        final sectionItems = groups[label]!;
        if (sectionItems.isEmpty) {
          return const SizedBox();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NotificationDayHeading(label: label, color: colors.textTertiary),
            ...sectionItems.map(
              (n) => NotificationRow(
                key: ValueKey(n.id),
                notification: n,
                plan: NotificationSwipePlanner.planFor(
                  n,
                  canMuteChat: _friendOf(n, friends) != null,
                  chatMuted: _friendOf(n, friends)?['muted'] == true,
                ),
                ink: colors.textPrimary,
                inkSecondary: colors.textSecondary,
                ground: Colors.transparent,
                dark: colors.isDark,
                now: now,
                openRow: _openRow,
                // REVIEW 4.1 — the row itself is tappable: opening a
                // notification marks it read and dispatches its real
                // actionPayload through the shared action-to-route
                // resolver (the same one the notification hub uses).
                onTap: () => _openNotification(n),
                onAction: (a) => _runner.run(n, a),
              ),
            ),
          ],
        );
      },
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
                              Icons.chevron_right_rounded,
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
                              Icons.chevron_right_rounded,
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
