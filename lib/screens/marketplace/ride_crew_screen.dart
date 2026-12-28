// =============================================================================
// RIDE CREW: THE CONDUCTOR'S PHONE
//
// /marketplace/business/trips: today's trips for the business the member
// works for (owner, or staff with "Manage boarding" or "Manage trips").
//
//   • UPPER panel (follows the mode): the day, and whether everything done
//     on this phone has reached the server: "All sent", "3 waiting to send"
//     (with Send now), or "No signal" with when the list was downloaded.
//   • LOWER area (follows the member's card colour): the trips in the order
//     they leave. Each says its time, route, status and how many seats have
//     boarded, as a filled pill.
//
// A trip opens the trip page: the next step as one large tap (Start
// boarding, Departed, Arrived), Delayed with how long and why, Scan a pass,
// and every passenger by seat. All of it works without a signal; see
// providers/ride_crew_controller.dart for how the queue is sent.
// =============================================================================

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/providers/worker_provider.dart'
    show
        staffAccessProvider,
        workBusinessIdProvider,
        scheduleBusinessIdProvider;
import 'package:azaman/services/ride_crew_service.dart'
    show rideWorkplaceProvider;
import 'package:azaman/assistant/assistant_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

ContinuousRectangleBorder _squircle(double r) =>
    ContinuousRectangleBorder(borderRadius: BorderRadius.circular(r));

/// How a trip's status reads on the phone.
String crewStatusLabel(String s) => switch (s) {
  'SCHEDULED' || 'ACTIVE' => 'Scheduled',
  'BOARDING' => 'Boarding',
  'DELAYED' => 'Delayed',
  'DEPARTED' => 'On the road',
  'ARRIVED' || 'COMPLETED' => 'Arrived',
  'CANCELLED' => 'Cancelled',
  _ => s,
};

class RideCrewScreen extends ConsumerStatefulWidget {
  /// The day shown in the header; today when null (tests pin it).
  final DateTime? today;
  const RideCrewScreen({super.key, this.today});

  @override
  ConsumerState<RideCrewScreen> createState() => _RideCrewScreenState();
}

class _RideCrewScreenState extends ConsumerState<RideCrewScreen> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(rideCrewProvider.notifier, (_, controller) {
      Future.microtask(() {
        if (mounted &&
            identical(ref.read(rideCrewProvider.notifier), controller)) {
          controller.load();
        }
      });
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final upper = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final lowerFill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final s = ref.watch(rideCrewProvider);
    final today = widget.today ?? DateTime.now();

    return Scaffold(
      backgroundColor: lowerFill,
      body: RefreshIndicator(
        onRefresh: () => ref.read(rideCrewProvider.notifier).load(),
        child: CustomScrollView(
          key: const Key('ride-crew'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: HomePanelScope(
                colors: upper,
                child: Container(
                  color: upper.background,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 16, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Back',
                                onPressed: () => Navigator.maybePop(context),
                                icon: Icon(
                                  HugeIconsStroke.arrowLeft01,
                                  color: upper.textPrimary,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'Today\'s trips',
                                  style: TextStyle(
                                    color: upper.textPrimary,
                                    fontSize: AzText.sizeTitleXl,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 16, top: 2),
                            child: Text(
                              rideDayLabel(today),
                              style: TextStyle(
                                color: upper.textSecondary,
                                fontSize: AzText.sizeBodyL,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: CrewSyncBar(state: s, colors: upper),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.notes.isNotEmpty)
                      CrewNotes(
                        notes: s.notes,
                        colors: lower,
                        onDismiss: () =>
                            ref.read(rideCrewProvider.notifier).dismissNotes(),
                      ),
                    if (s.loading && s.trips.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(40),
                        child: AzLoadingRows(rows: 3, ink: lower.textPrimary),
                      )
                    else if (s.trips.isEmpty)
                      _Empty(
                        colors: lower,
                        text:
                            s.loadError ??
                            (s.offline
                                ? 'No signal, and no list on this phone yet. Open this page once with a signal before you go to the yard.'
                                : 'No trips today.'),
                      )
                    else
                      for (final t in s.trips)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: CrewTripCard(
                            trip: t,
                            colors: lower,
                            onOpen: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => UncontrolledProviderScope(
                                  container: ProviderScope.containerOf(
                                    context,
                                    listen: false,
                                  ),
                                  child: RideCrewTripScreen(tripId: t.id),
                                ),
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether what was done on this phone has reached the server.
class CrewSyncBar extends ConsumerWidget {
  final RideCrewState state;
  final AzamanColors colors;
  const CrewSyncBar({super.key, required this.state, required this.colors});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = state.queue.length;
    final (icon, text) = state.syncing
        ? (HugeIconsStroke.cloudUpload, 'Sending…')
        : state.offline
        ? (
            HugeIconsStroke.wifiOff01,
            waiting > 0
                ? 'No signal · $waiting to send'
                : 'No signal${state.downloadedAt == null ? '' : ' · list from ${_hm(state.downloadedAt!)}'}',
          )
        : waiting > 0
        ? (HugeIconsStroke.cloudUpload, '$waiting to send')
        : (HugeIconsStroke.checkmarkCircle02, 'All sent');
    return Row(
      key: const Key('crew-sync'),
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: ShapeDecoration(
              color: colors.softSurface,
              shape: _squircle(28),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: colors.textPrimary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: AzText.sizeBody,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (waiting > 0 && !state.syncing)
          TextButton(
            key: const Key('crew-send-now'),
            onPressed: () => ref.read(rideCrewProvider.notifier).flush(),
            child: Text(
              'Send now',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    );
  }
}

/// What the conductor should know (refusals, how many were told).
class CrewNotes extends StatelessWidget {
  final List<String> notes;
  final AzamanColors colors;
  final VoidCallback onDismiss;
  const CrewNotes({
    super.key,
    required this.notes,
    required this.colors,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final shown = notes.length > 3 ? notes.sublist(notes.length - 3) : notes;
    return Container(
      key: const Key('crew-notes'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: ShapeDecoration(color: colors.card, shape: _squircle(36)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              HugeIconsStroke.alert02,
              size: 18,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final n in shown)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      n,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: AzText.sizeBody,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: onDismiss,
            icon: Icon(
              HugeIconsStroke.cancel01,
              size: 18,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final AzamanColors colors;
  final String text;
  const _Empty({required this.colors, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
    child: Column(
      children: [
        Icon(HugeIconsStroke.bus01, size: 36, color: colors.textSecondary),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: AzText.sizeBodyL,
          ),
        ),
      ],
    ),
  );
}

/// Seats boarded of seats booked, as a pill that fills.
class CrewBoardedPill extends StatelessWidget {
  final int boarded;
  final int booked;
  final AzamanColors colors;
  const CrewBoardedPill({
    super.key,
    required this.boarded,
    required this.booked,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final f = booked == 0 ? 0.0 : (boarded / booked).clamp(0.0, 1.0);
    return Semantics(
      label: '$boarded of $booked seats boarded',
      excludeSemantics: true,
      child: Container(
        height: 30,
        decoration: ShapeDecoration(
          color: colors.softSurface,
          shape: _squircle(30),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            AnimatedFractionallySizedBox(
              duration: AzMotion.duration(
                context,
                const Duration(milliseconds: 360),
              ),
              curve: Curves.easeOutCubic,
              widthFactor: f,
              heightFactor: 1,
              child: ColoredBox(color: colors.textPrimary),
            ),
            Center(
              child: Text(
                '$boarded of $booked boarded',
                style: TextStyle(
                  color: f > 0.55 ? colors.background : colors.textPrimary,
                  fontSize: AzText.sizeBodyS,
                  fontWeight: FontWeight.w800,
                  fontFeatures: AzText.tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusTag extends StatelessWidget {
  final String status;
  final AzamanColors colors;
  const _StatusTag({required this.status, required this.colors});

  @override
  Widget build(BuildContext context) {
    final strong = status == 'BOARDING' || status == 'DEPARTED';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(
        color: strong ? colors.textPrimary : colors.softSurface,
        shape: _squircle(20),
      ),
      child: Text(
        crewStatusLabel(status),
        style: TextStyle(
          color: strong ? colors.background : colors.textPrimary,
          fontSize: AzText.sizeLabel,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class CrewTripCard extends StatelessWidget {
  final CrewTrip trip;
  final AzamanColors colors;
  final VoidCallback onOpen;
  const CrewTripCard({
    super.key,
    required this.trip,
    required this.colors,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.card,
      shape: _squircle(40),
      child: InkWell(
        key: Key('crew-trip-${trip.id}'),
        customBorder: _squircle(40),
        onTap: () {
          AzamanHaptics.nav();
          onOpen();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _hm(trip.departureAt),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: AzText.sizeTitleL,
                      fontWeight: FontWeight.w900,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${trip.origin} → ${trip.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: AzText.sizeBodyL,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _StatusTag(status: trip.status, colors: colors),
                ],
              ),
              if (trip.routeName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    trip.routeName,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: AzText.sizeBodyS,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              CrewBoardedPill(
                boarded: trip.seatsBoarded,
                booked: trip.seatsBooked,
                colors: colors,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── ONE TRIP ─────────────────────────────────────────────────────────────────

const crewDelayMinutes = [10, 15, 20, 30, 45, 60, 90, 120];
const crewDelayReasons = [
  'Traffic',
  'Waiting for passengers',
  'Vehicle check',
  'Loading luggage',
  'Fuelling',
  'Weather',
];

String _stepLabel(String s) => switch (s) {
  'BOARDING' => 'Start boarding',
  'DEPARTED' => 'Departed',
  'ARRIVED' => 'Arrived',
  _ => s,
};

IconData _stepIcon(String s) => switch (s) {
  'BOARDING' => HugeIconsStroke.door01,
  'DEPARTED' => HugeIconsStroke.navigation03,
  _ => HugeIconsStroke.flag01,
};

/// Opens the camera and returns what it read (null when closed).
typedef CrewScannerOpener = Future<String?> Function(BuildContext context);

Future<String?> openCrewScanner(BuildContext context) => Navigator.of(
  context,
).push<String>(MaterialPageRoute(builder: (_) => const _CrewScannerPage()));

// A dispatcher may move a trip through its stages without checking tickets.
// A dashboard can open a different operator from the selected staff job.
final _crewActions = Provider.autoDispose<({bool scan, bool update})>((ref) {
  final id = ref.watch(rideWorkplaceProvider);
  const none = (scan: false, update: false);
  if (id == null || id.isEmpty) return none;
  final bool Function(String) can;
  if (id == ref.watch(workBusinessIdProvider)) {
    final staff = ref.watch(staffAccessProvider).asData?.value;
    if (staff == null ||
        staff.business.id != id &&
            staff.business.id != ref.watch(scheduleBusinessIdProvider)) {
      return none;
    }
    can = staff.can;
  } else {
    final hands = ref.watch(handsProvider(id)).asData?.value;
    if (hands == null) return none;
    can = hands.can;
  }
  if (!can('transit.manifests.view')) return none;
  final scan = can('transit.manifests.manage');
  return (scan: scan, update: scan || can('transit.trips.manage'));
}, dependencies: [rideWorkplaceProvider]);

class RideCrewTripScreen extends ConsumerStatefulWidget {
  final String tripId;
  final CrewScannerOpener openScanner;
  const RideCrewTripScreen({
    super.key,
    required this.tripId,
    this.openScanner = openCrewScanner,
  });

  @override
  ConsumerState<RideCrewTripScreen> createState() => _RideCrewTripScreenState();
}

class _RideCrewTripScreenState extends ConsumerState<RideCrewTripScreen> {
  CrewScanOutcome? _last;
  RideCrewController? _scanOwner;
  bool _scanning = false;

  RideCrewController get _c => ref.read(rideCrewProvider.notifier);

  void _say(String? problem, String done) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(azMessage(problem ?? done));
  }

  Future<void> _step(String status) async {
    final controller = _c;
    if (status != 'BOARDING') {
      final ok = await AzamanConfirmSheet.show(
        context,
        title: '${_stepLabel(status)}?',
        message: status == 'DEPARTED'
            ? 'Every passenger is told the coach has left. Passengers not on board are left behind.'
            : 'Every passenger is told the coach has arrived.',
        confirmLabel: _stepLabel(status),
        cancelLabel: 'Not yet',
        confirmKey: const Key('crew-step-yes'),
        cancelKey: const Key('crew-step-no'),
      );
      if (ok != true) return;
    }
    AzamanHaptics.commit();
    if (!mounted || !identical(controller, _c)) return;
    if (!ref.read(_crewActions).update) return;
    final problem = await controller.tap(widget.tripId, status);
    _reportStep(controller, problem);
  }

  void _reportStep(RideCrewController controller, String? problem) {
    if (!mounted || !identical(controller, _c)) return;
    final state = ref.read(rideCrewProvider);
    final queued = state.queue.any(
      (tap) => tap.tripId == widget.tripId && tap.kind == 'status',
    );
    // The server result already appears in the trip's activity list.
    if (problem != null || queued) {
      _say(problem, 'Update queued. Waiting for confirmation.');
    }
  }

  Future<void> _delay(AzamanColors colors) async {
    final controller = _c;
    final picked = await showModalBottomSheet<(int, String)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.background,
      shape: _squircle(48),
      builder: (_) => CrewDelaySheet(colors: colors),
    );
    if (picked == null || !mounted || !identical(controller, _c)) return;
    AzamanHaptics.commit();
    if (!ref.read(_crewActions).update) return;
    final problem = await controller.tap(
      widget.tripId,
      'DELAYED',
      minutes: picked.$1,
      reason: picked.$2,
    );
    _reportStep(controller, problem);
  }

  Future<void> _scan() async {
    if (_scanning || !ref.read(_crewActions).scan) return;
    final controller = _c;
    final raw = await widget.openScanner(context);
    if (raw == null || !mounted || !identical(controller, _c)) return;
    final current = ref.read(rideCrewProvider).trip(widget.tripId);
    if (!ref.read(_crewActions).scan ||
        current == null ||
        current.hasLeft ||
        current.status == 'CANCELLED') {
      return;
    }
    setState(() {
      _scanning = true;
      _last = null;
    });
    final CrewScanOutcome out;
    try {
      out = await controller.scan(raw, onTripId: widget.tripId);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
    if (!mounted || !identical(controller, _c)) return;
    _scanOwner = controller;
    if (out.pending) {
      AzamanHaptics.selection();
    } else if (out.boarded) {
      AzamanHaptics.success();
    } else {
      AzamanHaptics.warning();
    }
    if (mounted) setState(() => _last = out);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final upper = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final lowerFill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final s = ref.watch(rideCrewProvider);
    final trip = s.trip(widget.tripId);
    if (trip == null) {
      return Scaffold(
        backgroundColor: lowerFill,
        appBar: AppBar(backgroundColor: upper.background),
        body: _Empty(colors: lower, text: 'This trip is not on today\'s list.'),
      );
    }
    final actions = ref.watch(_crewActions);
    final steps = actions.update
        ? crewNextSteps(trip.status)
        : const <String>[];
    final canDelay = actions.update && crewMayDelay(trip.status);
    final passengers = [...trip.passengers]
      ..sort((a, b) {
        final sa = a.seats.isEmpty ? '' : a.seats.first.$1;
        final sb = b.seats.isEmpty ? '' : b.seats.first.$1;
        return _seatCompare(sa, sb);
      });
    final canScan = actions.scan && !trip.hasLeft && trip.status != 'CANCELLED';

    return Scaffold(
      backgroundColor: lowerFill,
      body: CustomScrollView(
        key: const Key('ride-crew-trip'),
        slivers: [
          SliverToBoxAdapter(
            child: HomePanelScope(
              colors: upper,
              child: Container(
                color: upper.background,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () => Navigator.maybePop(context),
                              icon: Icon(
                                HugeIconsStroke.arrowLeft01,
                                color: upper.textPrimary,
                              ),
                            ),
                            Text(
                              _hm(trip.departureAt),
                              style: TextStyle(
                                color: upper.textPrimary,
                                fontSize: AzText.sizeTitleL,
                                fontWeight: FontWeight.w900,
                                fontFeatures: AzText.tabular,
                              ),
                            ),
                            const Spacer(),
                            _StatusTag(status: trip.status, colors: upper),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Text(
                            '${trip.origin} → ${trip.destination}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: upper.textPrimary,
                              fontSize: AzText.sizeTitleXl,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 0, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CrewSyncBar(state: s, colors: upper),
                              const SizedBox(height: 14),
                              for (final step in steps)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _BigTap(
                                    key: Key('crew-step-$step'),
                                    icon: _stepIcon(step),
                                    label: _stepLabel(step),
                                    filled: step == steps.first,
                                    colors: upper,
                                    onTap: () => _step(step),
                                  ),
                                ),
                              Row(
                                children: [
                                  if (canDelay)
                                    Expanded(
                                      child: _BigTap(
                                        key: const Key('crew-step-DELAYED'),
                                        icon: HugeIconsStroke.hourglass,
                                        label: 'Delayed',
                                        filled: false,
                                        colors: upper,
                                        onTap: () => _delay(upper),
                                      ),
                                    ),
                                  if (canDelay && canScan)
                                    const SizedBox(width: 10),
                                  if (canScan)
                                    Expanded(
                                      child: _BigTap(
                                        key: const Key('crew-scan'),
                                        icon: HugeIconsStroke.qrCode,
                                        label: _scanning
                                            ? 'Checking…'
                                            : 'Scan a pass',
                                        filled:
                                            steps.isEmpty ||
                                            trip.status == 'BOARDING',
                                        colors: upper,
                                        onTap: _scan,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
            sliver: SliverList.list(
              children: [
                if (_last != null && identical(_scanOwner, _c))
                  CrewScanResult(
                    outcome: _last!.pending
                        ? CrewScanOutcome.afterScan(
                            trip.passengers
                                .where(
                                  (p) =>
                                      p.bookingId ==
                                      _last!.passenger?.bookingId,
                                )
                                .firstOrNull,
                          )
                        : _last!,
                    colors: lower,
                  ),
                if (s.notes.isNotEmpty)
                  CrewNotes(
                    notes: s.notes,
                    colors: lower,
                    onDismiss: _c.dismissNotes,
                  ),
                CrewBoardedPill(
                  boarded: trip.seatsBoarded,
                  booked: trip.seatsBooked,
                  colors: lower,
                ),
                const SizedBox(height: 14),
                if (passengers.isEmpty)
                  _Empty(colors: lower, text: 'No passengers booked yet.')
                else
                  for (final p in passengers)
                    CrewPassengerRow(passenger: p, colors: lower),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "2A" before "10A": seats by row number, then letter.
int _seatCompare(String a, String b) {
  final ra = RegExp(r'^(\d+)').firstMatch(a);
  final rb = RegExp(r'^(\d+)').firstMatch(b);
  if (ra != null && rb != null) {
    final c = int.parse(ra.group(1)!).compareTo(int.parse(rb.group(1)!));
    if (c != 0) return c;
  }
  return a.compareTo(b);
}

class _BigTap extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final AzamanColors colors;
  final VoidCallback onTap;
  const _BigTap({
    super.key,
    required this.icon,
    required this.label,
    required this.filled,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hc = MediaQuery.highContrastOf(context);
    final bg = filled ? colors.textPrimary : colors.softSurface;
    final fg = filled ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: bg,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(36),
          side: hc && !filled
              ? BorderSide(color: colors.textPrimary, width: 1.5)
              : BorderSide.none,
        ),
        child: InkWell(
          customBorder: _squircle(36),
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: AzText.sizeBodyL,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CrewScanResult extends StatelessWidget {
  final CrewScanOutcome outcome;
  final AzamanColors colors;
  const CrewScanResult({
    super.key,
    required this.outcome,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final ok = outcome.boarded;
    final tone = outcome.pending
        ? colors.textSecondary
        : ok
        ? colors.success
        : colors.danger;
    final p = outcome.passenger;
    return Container(
      key: const Key('crew-scan-result'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(36),
          side: BorderSide(color: tone, width: 2),
        ),
      ),
      child: Row(
        children: [
          Icon(
            outcome.pending
                ? HugeIconsStroke.clock01
                : ok
                ? HugeIconsStroke.checkmarkCircle02
                : HugeIconsStroke.alert02,
            color: tone,
            size: 28,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  outcome.message,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: AzText.sizeBodyL,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (p != null)
                  Text(
                    [
                      p.name ?? p.bookingRef,
                      if (p.seats.length > 1) '${p.seats.length} seats',
                    ].join(' · '),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: AzText.sizeBody,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CrewPassengerRow extends StatelessWidget {
  final CrewPassenger passenger;
  final AzamanColors colors;
  const CrewPassengerRow({
    super.key,
    required this.passenger,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final p = passenger;
    final (icon, note) = p.boardedHere
        ? (HugeIconsStroke.cloudUpload, 'Boarded · waiting to send')
        : p.boarded
        ? (HugeIconsStroke.tick02, 'Boarded')
        : p.status == 'NO_SHOW'
        ? (HugeIconsStroke.cancel01, 'No-show')
        : (HugeIconsStroke.clock01, p.paid ? 'Waiting · paid' : 'Waiting');
    final names = p.seats
        .map((s) => s.$2)
        .whereType<String>()
        .where((n) => n.trim().isNotEmpty)
        .toList();
    return Container(
      key: Key('crew-pax-${p.bookingId}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: ShapeDecoration(color: colors.card, shape: _squircle(32)),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 52),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: p.boarded ? colors.textPrimary : colors.softSurface,
              shape: _squircle(24),
            ),
            child: Text(
              p.seats.isEmpty ? '–' : p.seats.map((s) => s.$1).join(' '),
              style: TextStyle(
                color: p.boarded ? colors.background : colors.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: AzText.sizeBody,
                fontFeatures: AzText.tabular,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name ?? p.bookingRef,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: AzText.sizeBodyL,
                  ),
                ),
                Text(
                  [
                    if (names.length > 1) names.join(', ') else p.bookingRef,
                    note,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: AzText.sizeBodyS,
                  ),
                ),
              ],
            ),
          ),
          Icon(icon, size: 20, color: colors.textPrimary),
        ],
      ),
    );
  }
}

/// How late and why. Returns (minutes, reason).
class CrewDelaySheet extends StatefulWidget {
  final AzamanColors colors;
  const CrewDelaySheet({super.key, required this.colors});

  @override
  State<CrewDelaySheet> createState() => _CrewDelaySheetState();
}

class _CrewDelaySheetState extends State<CrewDelaySheet> {
  int? _minutes;
  String? _reason;

  Widget _chip(String label, bool on, VoidCallback tap, Key key) {
    final c = widget.colors;
    return Material(
      key: key,
      color: on ? c.textPrimary : c.softSurface,
      shape: _squircle(28),
      child: InkWell(
        customBorder: _squircle(28),
        onTap: () {
          AzamanHaptics.selection();
          tap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              color: on ? c.background : c.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final ready = _minutes != null && _reason != null;
    TextStyle head() => TextStyle(
      color: c.textPrimary,
      fontSize: AzText.sizeBodyL,
      fontWeight: FontWeight.w800,
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Running late',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: AzText.sizeTitleL,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Every passenger is told how late and why.',
              style: TextStyle(color: c.textSecondary),
            ),
            const SizedBox(height: 16),
            Text('How late', style: head()),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in crewDelayMinutes)
                  _chip(
                    m < 60
                        ? '$m min'
                        : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60}'}',
                    _minutes == m,
                    () => setState(() => _minutes = m),
                    Key('crew-delay-$m'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Why', style: head()),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in crewDelayReasons)
                  _chip(
                    r,
                    _reason == r,
                    () => setState(() => _reason = r),
                    Key('crew-reason-$r'),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                key: const Key('crew-delay-send'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.textPrimary,
                  foregroundColor: c.background,
                  disabledBackgroundColor: c.softSurface,
                  shape: _squircle(32),
                ),
                onPressed: ready
                    ? () => Navigator.pop(context, (_minutes!, _reason!))
                    : null,
                child: const Text(
                  'Tell passengers',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CrewScannerPage extends StatefulWidget {
  const _CrewScannerPage();

  @override
  State<_CrewScannerPage> createState() => _CrewScannerPageState();
}

class _CrewScannerPageState extends State<_CrewScannerPage>
    with HideAssistant<_CrewScannerPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan a pass or counter ticket'),
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          final raw = capture.barcodes.firstOrNull?.rawValue;
          if (raw == null || _done) return;
          _done = true;
          Navigator.pop(context, raw);
        },
      ),
    );
  }
}
