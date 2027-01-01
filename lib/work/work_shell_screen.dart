// =============================================================================
// WORK SHELL — the employee's Work mode, one screen, two tones
//
// Upper tone: the business's Work colour, with who you are at work and the
// shift timer. Lower tone: the page for the tab you are on. The tabs follow
// plan F.1: Today, a Work tab renamed for the role (Floor, Till, Front desk,
// Trips, Pumps), Team and Me.
//
// A General manager (the highest role) lands on My Business first, with On
// Shift one tap away on the header's switch. Everyone else lands on Today.
// Staff may clock in with no scheduled shift and with no presence device at the
// workplace (owner decisions, 16 Dec 2026).
// =============================================================================

import 'package:azaman/assistant/assistant_routes.dart';
import 'package:flutter/material.dart';
import 'package:azaman/config.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/work/eat/floor_attention.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'team_chat.dart';
import 'package:azaman/screens/worker/worker_swaps_screen.dart';
import 'package:azaman/work/stay/work_stay_tab.dart';
import 'package:azaman/work/ride/ride_live_section.dart'
    show RideLiveView, rideStationProvider;
import 'package:azaman/work/ride/work_ride_tab.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/widgets/glass/az_glass_controls.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart' show StaffAccess;
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/widgets/navigation/nav_tab_glyph.dart';
import 'package:azaman/work/work_clock_screen.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_session_route.dart';
import 'package:azaman/work/work_sheets.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/work/work_directory.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart' show ToneSeam;
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// Opens Work mode over the app (no router page, so the app's own bottom band
/// does not sit under Work mode's tab band).
Future<void> openWorkMode(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'work-mode'),
      builder: (_) => const WorkShellScreen(),
    ),
  );
}

/// The job the shell shows: the picked one from the workplaces list, else one
/// built from the employee record when a server does not list workplaces.
final workShellWorkplaceProvider = Provider<Workplace?>((ref) {
  final session = ref.watch(workSessionProvider);
  final listed = ref.watch(currentWorkplaceProvider);
  // The shift pins the business for clock-out, never the role held at
  // clock-in. A refresh can remove this job or return another one first.
  final pinned = session.isOnShift ? session.workplace?.id : null;
  if (listed != null) {
    return pinned == null || listed.id == pinned ? listed : null;
  }
  final jobs = ref.watch(myWorkplacesProvider);
  if (jobs.isLoading || jobs.error is! WorkplaceListUnsupported) return null;
  final emp = ref.watch(workerDashboardProvider).asData?.value?.employee;
  if (emp == null || emp.status != EmployeeStatus.active) return null;
  if (pinned != null && emp.businessProfileId != pinned) return null;
  return Workplace(
    id: emp.businessProfileId,
    businessName: emp.businessName ?? 'Workplace',
    vertical: _verticalOfCategory(emp.businessCategory),
    roleLabel: emp.title ?? _roleName(emp.role),
    highestRole: emp.role == EmployeeRole.manager,
  );
});

String _verticalOfCategory(String? c) {
  switch (c) {
    case 'FOOD_BEVERAGE':
      return 'Eat';
    case 'RETAIL':
      return 'Shop';
    case 'HOSPITALITY':
      return 'Stay';
    case 'LOGISTICS':
      return 'Ride';
    case 'FUEL':
      return 'Fuel';
    default:
      return '';
  }
}

String _roleName(EmployeeRole r) {
  final n = r.name;
  return n.isEmpty ? 'Staff' : n[0].toUpperCase() + n.substring(1);
}

/// The Shop station on screen: the picked one while the rights still open it,
/// else the first. The same rule as the Shop section itself.
WorkTabItem _shopTab(StaffAccess access, WidgetRef ref) {
  final views = shopViewsFor(access);
  final picked = ref.watch(shopStationProvider(access.business.id));
  return switch (views.contains(picked) ? picked! : views.first) {
    ShopView.till => const WorkTabItem('Till', HugeIconsStroke.cashier),
    ShopView.stock => const WorkTabItem('Stock', HugeIconsStroke.package),
    ShopView.pickups => const WorkTabItem(
      'Pickups',
      HugeIconsStroke.shoppingBag01,
    ),
  };
}

/// The Ride station on screen, by the same rule as the Ride section.
WorkTabItem _rideTab(StaffAccess access, WidgetRef ref) {
  final views = rideViewsFor(access).map(rideStationFor).toList();
  final picked = ref.watch(rideStationProvider(access.business.id));
  return switch (views.contains(picked) ? picked! : views.first) {
    RideLiveView.trip => const WorkTabItem('Trips', HugeIconsStroke.bus01),
    RideLiveView.seats => const WorkTabItem('Seats', HugeIconsStroke.ticket01),
    RideLiveView.summary => const WorkTabItem(
      'Summary',
      HugeIconsStroke.invoice01,
    ),
    RideLiveView.vehicle => const WorkTabItem(
      'Vehicles',
      HugeIconsStroke.bus01,
    ),
  };
}

class WorkShellScreen extends ConsumerStatefulWidget {
  const WorkShellScreen({super.key});

  @override
  ConsumerState<WorkShellScreen> createState() => _WorkShellScreenState();
}

class _WorkShellScreenState extends ConsumerState<WorkShellScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // A role change can arrive while the phone is offline or suspended.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(workTodayProvider);
        ref.invalidate(workOpenItemsProvider);
        ref.invalidate(myWorkplacesProvider);
        ref.invalidate(staffAccessProvider);
        ref.invalidate(workerDashboardProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  int _tab = 0;
  String? _coverJob;
  String? _shortcutJob;
  bool _choseTab = false;

  /// Null until decided: the first frame that knows the role and the shift.
  bool? _business;

  // Capture the measured header before changing the active panel. Background
  // refreshes and reselecting the current tab must not restart the wave.
  void _showPanel(int next, {String? shortcut, String? cover, bool? business}) {
    final forward = next != _tab
        ? next > _tab
        : cover != null || business == false;
    // The shared host handles motion preferences and reduced motion.
    if (next != _tab ||
        cover != _coverJob ||
        (business != null && business != _business)) {
      ToneTideHost.switchTab(context, forward ? 1 : -1);
    }
    setState(() {
      _tab = next;
      _choseTab = true;
      _shortcutJob = shortcut;
      _coverJob = cover;
      if (business != null) _business = business;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final route = ModalRoute.of(context);
    assistantRoutes.setWorkStation(route, null);
    final w = ref.watch(workShellWorkplaceProvider);
    final session = ref.watch(workSessionProvider);
    final dashAsync = ref.watch(workerDashboardProvider);
    ref.listen(workSessionProvider.notifier, (previous, next) {
      if (identical(previous, next)) return;
      setState(() {
        _tab = 0;
        _coverJob = null;
        _shortcutJob = null;
        _business = null;
        _choseTab = false;
      });
    });

    final jobsAsync = ref.watch(myWorkplacesProvider);
    // Either request can finish first. Hydrate only when both records
    // belong to the current session and are still available after build.
    final dashboard = dashAsync.asData?.value;
    final current = dashboard?.currentShift;
    if (session.phase == WorkPhase.off && w != null && current != null) {
      final owner = ref.read(workSessionProvider.notifier);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(owner, ref.read(workSessionProvider.notifier))) {
          return;
        }
        if (identical(
          ref.read(workerDashboardProvider).asData?.value,
          dashboard,
        )) {
          owner.hydrate(
            ref.read(workShellWorkplaceProvider),
            current,
            employee: dashboard?.employee,
          );
        }
      });
    }

    var tone = WorkTone.of(w);

    final access = w == null
        ? null
        : ref.watch(staffAccessProvider).asData?.value;
    // A workplace refresh can reorder jobs before the rights lookup catches
    // up. Do not put one store's shortcuts under another store's name.
    final wrongStore =
        w != null &&
        access != null &&
        access.business.id != w.id &&
        !(AppConfig.demoMode && access.business.id == 'biz-${w.id}');
    if ((w == null || wrongStore) && session.isOnShift) {
      if (jobsAsync.isLoading || dashAsync.isLoading) {
        return Scaffold(
          backgroundColor: tone.upper,
          body: const AzLoadingRows(ink: Colors.white),
        );
      }
      // Never substitute a different business's tools. Keep the original
      // shift reachable even when the workplace check is offline.
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(leading: BackButton(onPressed: _leaveWork)),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    'Could not confirm access to this workplace.',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  TextButton(
                    onPressed: () {
                      ref.invalidate(myWorkplacesProvider);
                      ref.invalidate(workerDashboardProvider);
                      ref.invalidate(staffAccessProvider);
                    },
                    child: const Text('Try again'),
                  ),
                  WorkButton(
                    key: const ValueKey('work-end-shift'),
                    label: 'End shift',
                    kind: WorkButtonKind.dangerOutline,
                    icon: HugeIconsStroke.shutDown,
                    onTap: _endShift,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if ((jobsAsync.isLoading || dashAsync.isLoading) && w == null) {
      return Scaffold(
        backgroundColor: tone.upper,
        body: const AzLoadingRows(ink: Colors.white),
      );
    }
    if (w == null || wrongStore) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.background,
          elevation: 0,
          leading: BackButton(onPressed: _leaveWork),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child:
                wrongStore ||
                    dashAsync.hasError ||
                    (jobsAsync.hasError &&
                        jobsAsync.error is! WorkplaceListUnsupported)
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Could not check your workplace.',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                      FilledButton(
                        onPressed: () {
                          ref.invalidate(myWorkplacesProvider);
                          ref.invalidate(workerDashboardProvider);
                          ref.invalidate(staffAccessProvider);
                        },
                        child: const Text('Try again'),
                      ),
                    ],
                  )
                : Text(
                    'You are not an active employee',
                    style: TextStyle(color: colors.textSecondary, fontSize: 15),
                  ),
          ),
        ),
      );
    }

    // A General manager lands on My Business first; On Shift is one tap away.
    _business ??= w.highestRole && !session.isOnShift;
    final business = (_business ?? false) && w.highestRole;

    final eat =
        w.vertical.toLowerCase() == 'eat' &&
        access != null &&
        eatViewsFor(access).isNotEmpty;
    final hotel = w.vertical.toLowerCase() == 'stay';
    final stay = hotel && access != null && liveStayViewsFor(access).isNotEmpty;
    final shop =
        w.vertical.toLowerCase() == 'shop' &&
        access != null &&
        shopViewsFor(access).isNotEmpty;
    final ride =
        w.vertical.toLowerCase() == 'ride' &&
        access != null &&
        rideViewsFor(access).isNotEmpty;
    final rooms = stay && stayStation(access, ref) == StayView.rooms;
    if (!_choseTab &&
        session.phase == WorkPhase.onShift &&
        (eat ||
            stay ||
            shop ||
            ride ||
            (w.vertical.toLowerCase() == 'fuel' && access != null)) &&
        !business) {
      _tab = 1;
    }
    final eatView = eat ? eatViewOf(access, ref) : null;
    final takeaway = eatView == EatView.till;
    final service = eat && _tab == 1 && !takeaway;
    final restaurant = w.vertical.toLowerCase() == 'eat';
    final kitchen = eatView == EatView.kitchen;
    // Table alerts: only for a confirmed shift at this restaurant, and only
    // with the floor right there. The demo has no such feed.
    final attending =
        !AppConfig.demoMode &&
        restaurant &&
        access != null &&
        access.canWaitTables &&
        access.business.id == w.id &&
        session.isOnShift &&
        session.workplace?.id == w.id;
    final members = _tab == 2
        ? ref.watch(colleaguesProvider(w.id)).asData?.value
        : null;
    final teamCaption = members == null || members.any((p) => p.onDuty == null)
        ? w.businessName
        : '${members.where((p) => p.onDuty == true).length} on duty';
    if (restaurant && (eat || (w.themeHex?.isEmpty ?? true))) {
      tone = eatTone(kitchen: kitchen);
    }
    if (hotel &&
        (w.themeHex == null || w.themeHex!.toUpperCase() == "#0E8A8A")) {
      tone = const WorkTone(
        seed: Color(0xff087575),
        upper: Color(0xff102f34),
        upperSoft: Colors.white12,
        onUpper: Colors.white,
        onUpperMuted: Colors.white70,
      );
    }
    // Only the landing panel uses the light illustrated header. Keep the
    // business colour on its station controls and on dark surfaces.
    final headerTone = _tab == 0 && !colors.isDark
        ? WorkTone(
            seed: tone.seed,
            upper: workVerticalTint(w.vertical),
            upperSoft: Colors.white38,
            onUpper: const Color(0xff142133),
            onUpperMuted: const Color(0xff314054),
          )
        : tone;
    final tabs = [
      if (business)
        const WorkTabItem('Business', HugeIconsStroke.store01)
      else
        const WorkTabItem('Today', HugeIconsStroke.home01),
      // Named for the station on screen, so the tab, the header and the page
      // agree after a switch inside the page.
      if (shop)
        _shopTab(access, ref)
      else if (ride)
        _rideTab(access, ref)
      else
        WorkTabItem(
          stay
              ? (rooms ? 'Rooms' : 'Front desk')
              : takeaway
              ? 'Till'
              : eatView?.label ?? workTabLabel(w, access: access),
          stay
              ? (rooms ? HugeIconsStroke.bedSingle01 : HugeIconsStroke.key01)
              : takeaway
              ? HugeIconsStroke.cashier
              : kitchen
              ? HugeIconsStroke.chefHat
              : eatView == EatView.bookings
              ? HugeIconsStroke.calendar03
              : workTabIcon(w, access: access),
        ),
      const WorkTabItem('Team', HugeIconsStroke.userGroup),
      const WorkTabItem('Me', HugeIconsStroke.user),
    ];

    final tier = azTierOf(context, ref);
    final station =
        eat ||
            stay ||
            shop ||
            ride ||
            (w.vertical.toLowerCase() == 'fuel' && access != null)
        ? tabs[1]
        : null;
    final bottom = MediaQuery.of(context).padding.bottom;
    // On a folded phone's cover screen the usual gutter would leave the four
    // tabs under 48 points each.
    final gutter = MediaQuery.sizeOf(context).width < 300 ? 8.0 : 16.0;
    final canSwitch =
        (ref.watch(myWorkplacesProvider).valueOrNull?.length ?? 0) > 1;
    final covering = _tab == 2 && _coverJob == w.id;
    if (!covering && (_tab != 1 || access?.business.id == w.id)) {
      assistantRoutes.setWorkStation(route, tabs[_tab].label);
    }
    // Opening a station from a dashboard is a drill-down. Back should
    // restore the dashboard, including its search and scroll position.
    // Direct navigation in the dock remains a top-level choice.
    final fromOverview = _shortcutJob == w.id && _tab != 0;
    final backLabel = covering
        ? 'Back to team'
        : fromOverview
        ? 'Back to ${tabs.first.label}'
        : 'Back to Azaman';
    void shortcut(int index) => _showPanel(index, shortcut: w.id);
    void backWithinWork() =>
        covering ? _showPanel(2, shortcut: _shortcutJob) : _showPanel(0);
    final inside = covering || fromOverview;
    return PopScope(
      canPop: !inside,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && inside) backWithinWork();
      },
      child: Scaffold(
        backgroundColor: headerTone.upper,
        body: Column(
          children: [
            Stack(
              fit: StackFit.passthrough,
              children: [
                // Keep the gradient behind the moving crest, in the space
                // already reserved below the header controls.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ToneSeam(
                    key: const ValueKey('work-tone-seam'),
                    upper: headerTone.upper,
                    lower: colors.background,
                  ),
                ),
                Positioned.fill(
                  child: ToneTide(
                    key: const ValueKey('work-tide-header'),
                    upper: headerTone.upper,
                    lower: colors.background,
                    anchor: true,
                    fromBottom: 0,
                  ),
                ),
                TideArrival(
                  child: _Header(
                    workplace: w,
                    tone: headerTone,
                    session: session,
                    business: business,
                    onSwitchMode: w.highestRole
                        ? (b) => _showPanel(0, business: b)
                        : null,
                    onSwitchWorkplace: canSwitch
                        ? () => _chooseWorkplace(w)
                        : null,
                    hero: stay && _tab == 1
                        ? StayServiceHeader(access: access)
                        : service
                        ? ServiceScene(view: eatView!)
                        : WorkHeaderArt(
                            compact: true,
                            steady: true,
                            foreground: headerTone.onUpper,
                            secondary: headerTone.onUpperMuted,
                            title: switch (_tab) {
                              2 => covering ? 'Shift swaps' : 'My team',
                              3 =>
                                dashboard?.employee?.username == null
                                    ? 'My work'
                                    : '@${dashboard!.employee!.username}',
                              0 when !business =>
                                session.isOnShift ? 'On shift' : 'Today',
                              0 => 'Business',
                              // Rights not known yet: claim no station.
                              _ when access == null => 'Work',
                              _ => takeaway ? 'Takeaway till' : tabs[1].label,
                            },
                            caption: switch (_tab) {
                              2 => covering ? w.businessName : teamCaption,
                              0 => switch (w.vertical.toLowerCase()) {
                                'eat' => 'Restaurant service',
                                'shop' => 'Shop floor',
                                'ride' => 'Trip operations',
                                'stay' => 'Hotel operations',
                                'fuel' => 'Station operations',
                                _ => w.businessName,
                              },
                              3 => w.roleLabel,
                              _ => w.businessName,
                            },
                            hotel: hotel,
                            asset: switch (w.vertical.toLowerCase()) {
                              'shop' => 'assets/render/shop/store.webp',
                              'ride' =>
                                'assets/visual/vehicles/ride_station.webp',
                              'fuel' =>
                                'assets/visual/vehicles/fuel_station.webp',
                              'eat' =>
                                kitchen || takeaway
                                    ? 'dish_grill'
                                    : 'dining_room',
                              'stay' => rooms ? 'room_double_01' : 'facade',
                              _ => '',
                            },
                            motifs: switch (w.vertical.toLowerCase()) {
                              'shop' => const [
                                HugeIconsStroke.store01,
                                HugeIconsStroke.shoppingBag01,
                                HugeIconsStroke.package,
                              ],
                              'ride' => const [
                                HugeIconsStroke.bus01,
                                HugeIconsStroke.ticket01,
                              ],
                              'fuel' => const [HugeIconsStroke.fuelStation],
                              _ => null,
                            },
                          ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: _WorkSheet(
                upper: headerTone.upper,
                lower: colors.background,
                child: _WorkPanels(
                  key: ValueKey((
                    w.id,
                    ref.watch(workSessionProvider.notifier),
                  )),
                  tier: tier,
                  index: _tab,
                  children: [
                    if (business)
                      WorkMyBusinessTab(
                        openTeam: () => shortcut(2),
                        openStation: (station) {
                          if (access == null) return;
                          if (hotel) {
                            ref
                                .read(
                                  stayStationProvider(
                                    access.business.id,
                                  ).notifier,
                                )
                                .state = station == WorkStation.rooms
                                ? StayView.rooms
                                : StayView.arrivals;
                          } else if (station != WorkStation.tools) {
                            ref
                                .read(
                                  eatViewChoice(access.business.id).notifier,
                                )
                                .state = station == WorkStation.floor
                                ? EatView.floor
                                : EatView.kitchen;
                          }
                          shortcut(1);
                        },
                        workplace: w,
                        tone: tone,
                        bottomInset: 20,
                        onStartShift: () => session.isOnShift
                            ? _showPanel(0, business: false)
                            : _startShift(w),
                      )
                    else
                      WorkTodayTab(
                        station: station,
                        openStation: () => shortcut(1),
                        workplace: w,
                        tone: tone,
                        bottomInset: 20,
                        onStartShift: () => _startShift(w),
                        onEndShift: _endShift,
                      ),
                    WorkToolsTab(workplace: w, tone: tone, bottomInset: 20),
                    if (covering)
                      const WorkerSwapsScreen(embedded: true)
                    else if (_tab == 2)
                      WorkTeamTab(
                        openCover: () =>
                            _showPanel(2, shortcut: _shortcutJob, cover: w.id),
                        key: PageStorageKey('team-${w.id}'),
                        workplace: w,
                        tone: tone,
                        bottomInset: 20,
                      )
                    else
                      const SizedBox.shrink(),
                    WorkMeTab(workplace: w, tone: tone, bottomInset: 20),
                  ],
                ),
              ),
            ),
            FloorAttentionBar(
              workplaceId: w.id,
              active: attending,
              tone: tone,
              gutter: gutter,
            ),
            Container(
              color: colors.background,
              padding: EdgeInsets.fromLTRB(
                gutter,
                6,
                gutter,
                NavBandMetrics.bottomInset(bottom),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth:
                        NavBandMetrics.sideButton +
                        8 +
                        NavBandMetrics.maxBarWidth,
                  ),
                  child: Row(
                    children: [
                      Tooltip(
                        message: backLabel,
                        excludeFromSemantics: true,
                        child: AzGlassIconButton(
                          key: const ValueKey('work-nav-back'),
                          tier: AzGlassTier.solid,
                          semanticLabel: backLabel,
                          onTap: inside ? backWithinWork : _leaveWork,
                          size: NavBandMetrics.sideButton,
                          child: Icon(
                            HugeIconsStroke.arrowLeft01,
                            size: 24,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: WorkTabBand(
                          items: tabs,
                          index: _tab,
                          tone: tone,
                          onStationHold: access == null
                              ? null
                              : () => _showShortcuts(w, access, station, tier),
                          onChanged: _showPanel,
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
    );
  }

  Future<void> _showShortcuts(
    Workplace workplace,
    StaffAccess access,
    WorkTabItem? station,
    AzTier tier,
  ) async {
    final owner = ref.read(workSessionProvider.notifier);
    final shell = context;

    // Do not reroute an already open launcher to another job or role.
    bool current(AsyncValue<StaffAccess?> rights) =>
        mounted &&
        !rights.isLoading &&
        !rights.hasError &&
        identical(rights.asData?.value, access) &&
        identical(ref.read(workSessionProvider.notifier), owner) &&
        ref.read(workShellWorkplaceProvider)?.id == workplace.id;

    if (!current(ref.read(staffAccessProvider))) return;
    await showModalBottomSheet<void>(
      context: shell,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ref.read(themeProvider).colors.background,
      sheetAnimationStyle: switch (tier) {
        AzTier.full => null,
        AzTier.lite => const AnimationStyle(
          duration: Duration(milliseconds: 140),
          reverseDuration: Duration(milliseconds: 110),
        ),
        AzTier.still => AnimationStyle.noAnimation,
      },
      builder: workSessionRoute(
        shell,
        Consumer(
          builder: (sheet, scope, _) {
            scope.watch(workShellWorkplaceProvider);
            if (!current(scope.watch(staffAccessProvider))) {
              return SafeArea(
                child: TextButton(
                  onPressed: () => Navigator.pop(sheet),
                  child: const Text('Access changed. Close shortcuts'),
                ),
              );
            }
            final actions = workTodayActions(
              shell,
              scope,
              workplace,
              station,
              () => _showPanel(1, shortcut: _tab == 0 ? workplace.id : null),
            );
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: WorkDirectory(
                  key: const ValueKey('work-shortcuts'),
                  vertical: workplace.vertical,
                  colors: scope.watch(themeProvider).colors,
                  compact: true,
                  actions: [
                    for (final action in actions.take(4))
                      WorkAction(
                        title: action.title,
                        body: action.body,
                        icon: action.icon,
                        group: action.group,
                        tileKey: ValueKey('work-quick-${action.title}'),
                        onTap: () {
                          if (ModalRoute.of(sheet)?.isCurrent != true ||
                              !current(scope.read(staffAccessProvider))) {
                            return;
                          }
                          Navigator.pop(sheet);
                          action.onTap();
                        },
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _chooseWorkplace(Workplace current) async {
    final all = ref.read(myWorkplacesProvider).valueOrNull ?? const [];
    if (all.length < 2) return;
    final session = ref.read(workSessionProvider);
    final owner = ref.read(workSessionProvider.notifier);
    final choice = await showWorkplaceChooser(
      context,
      workplaces: all,
      preselectId: current.id,
      onShiftAtId: session.isOnShift ? session.workplace?.id : null,
    );
    if (choice == null ||
        !mounted ||
        !identical(owner, ref.read(workSessionProvider.notifier)) ||
        !identical(session, ref.read(workSessionProvider))) {
      return;
    }
    _coverJob = null;
    _shortcutJob = null;
    if (session.isOnShift) return;
    final jobs = ref.read(myWorkplacesProvider).asData?.value;
    final selected = jobs
        ?.where((w) => w.id == choice.workplace.id)
        .firstOrNull;
    if (selected == null) return;
    ref.read(activeWorkplaceProvider.notifier).state = selected.id;
    refreshWorkerData(ref);
    setState(() {
      _tab = 0;
      _choseTab = false;
      _business = choice.action == WorkChoiceAction.myBusiness
          ? true
          : (selected.highestRole ? false : null);
    });
    if (choice.action == WorkChoiceAction.clockIn) {
      await _startShift(selected);
    }
  }

  Future<void> _startShift(Workplace w) async {
    final n = ref.read(workSessionProvider.notifier);
    setState(() {
      _shortcutJob = null;
      _business = false;
      _tab = 0;
      _choseTab = false;
    });
    n.clockIn(w);
    await openWorkClock(context);
    // Back from the clock page: a refusal or a cancel leaves us off shift.
    if (!mounted) return;
    if (identical(n, ref.read(workSessionProvider.notifier)) &&
        ref.read(workSessionProvider).phase == WorkPhase.clockInRefused) {
      n.dismiss();
    }
  }

  void _leaveWork() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.maybePop();
    } else {
      context.go('/');
    }
  }

  Future<void> _endShift() async {
    final n = ref.read(workSessionProvider.notifier);
    final original = ref.read(workSessionProvider);
    final res = await showEndShiftSheet(context);
    if (res == null ||
        !mounted ||
        !identical(n, ref.read(workSessionProvider.notifier)) ||
        !identical(original, ref.read(workSessionProvider))) {
      return;
    }
    n.endShift(handOverTo: res.handOverTo);
    await openWorkClock(context, clockOut: true);
    if (!mounted) return;
    if (identical(n, ref.read(workSessionProvider.notifier)) &&
        ref.read(workSessionProvider).phase == WorkPhase.off) {
      // Summary read and closed: leave Work mode.
      _leaveWork();
    }
  }
}

/// Carry the bottom colour of the shared seam all the way to the sides.
/// Only the foreground clips, leaving both moving crests uninterrupted.
class _WorkSheet extends StatelessWidget {
  const _WorkSheet({
    required this.upper,
    required this.lower,
    required this.child,
  });
  final Color upper, lower;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const corners = BorderRadius.vertical(top: Radius.circular(30));
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: lower),
        ToneTide(
          key: const ValueKey('work-tide-sheet'),
          upper: upper,
          lower: lower,
          fromTop: 0,
        ),
        ClipRRect(borderRadius: corners, child: child),
      ],
    );
  }
}

/// Keep one stack so a switch preserves forms and list offsets. Only the
/// destination paints during travel. Inactive stations cannot retain input
/// focus or spend frames animating behind the active one.
class _WorkPanels extends StatefulWidget {
  const _WorkPanels({
    super.key,
    required this.index,
    required this.tier,
    required this.children,
  });

  final int index;
  final AzTier tier;
  final List<Widget> children;

  @override
  State<_WorkPanels> createState() => _WorkPanelsState();
}

class _WorkPanelsState extends State<_WorkPanels>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this, value: 1);
  double _direction = 0;

  @override
  void didUpdateWidget(_WorkPanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tier == AzTier.still) {
      if (_progress.value != 1) _progress.value = 1;
    } else if (widget.index != oldWidget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
      _progress.duration = Duration(
        milliseconds: widget.tier == AzTier.full ? 220 : 120,
      );
      _progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final axis = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return AnimatedBuilder(
      animation: _progress,
      child: IndexedStack(
        index: widget.index,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            TickerMode(
              enabled: i == widget.index,
              child: ExcludeFocus(
                excluding: i != widget.index,
                child: widget.children[i],
              ),
            ),
        ],
      ),
      builder: (context, child) {
        final left = 1 - Curves.easeOutCubic.transform(_progress.value);
        return FractionalTranslation(
          key: const ValueKey('work-panel-travel'),
          translation: Offset(
            widget.tier == AzTier.full ? axis * _direction * .045 * left : 0,
            0,
          ),
          child: Opacity(
            key: const ValueKey('work-panel-focus'),
            opacity: 1 - .16 * left,
            child: child,
          ),
        );
      },
    );
  }
}

// ── Header ───────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.workplace,
    required this.tone,
    required this.session,
    required this.business,
    required this.onSwitchMode,
    required this.onSwitchWorkplace,
    this.hero,
  });

  final Widget? hero;
  final Workplace workplace;
  final WorkTone tone;
  final WorkSession session;
  final bool business;
  final ValueChanged<bool>? onSwitchMode;

  /// Null when there is no other workplace to pick; the header is then plain
  /// text, not a button that does nothing.
  final VoidCallback? onSwitchWorkplace;

  @override
  Widget build(BuildContext context) {
    final onShift = session.isOnShift;
    // Keep the workplace visible. The shift pill and role already identify the mode.
    final eyebrow = workplace.businessName.toUpperCase();
    final mode = business
        ? 'My Business'
        : onShift
        ? 'At work'
        : 'Work mode';
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 18),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    excludeSemantics: true,
                    button: onSwitchWorkplace != null,
                    label:
                        '$mode, ${workplace.businessName}, '
                        '${workplace.roleLabel}',
                    hint: onSwitchWorkplace == null ? null : 'Change workplace',
                    onTap: onSwitchWorkplace,
                    child: InkWell(
                      key: const ValueKey('work-header-workplace'),
                      borderRadius: BorderRadius.circular(16),
                      onTap: onSwitchWorkplace,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Row(
                          children: [
                            WorkBadge(
                              vertical: workplace.vertical,
                              size: 44,
                              fill: tone.upperSoft,
                              ink: tone.onUpper,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    eyebrow,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tone.onUpperMuted,
                                      fontSize: 11,
                                      letterSpacing: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      workplace.roleLabel,
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: tone.onUpper,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (onSwitchWorkplace != null) ...[
                              const SizedBox(width: 6),
                              Icon(
                                HugeIconsStroke.arrowDown01,
                                size: 18,
                                color: tone.onUpperMuted,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _TimerPill(session: session, tone: tone),
                const SizedBox(width: 8),
              ],
            ),
            if (onSwitchMode != null) ...[
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: _ModeSwitch(
                  business: business,
                  tone: tone,
                  onChanged: onSwitchMode!,
                ),
              ),
            ],
            if (hero != null) ...[const SizedBox(height: 14), hero!],
          ],
        ),
      ),
    );
  }
}

class _TimerPill extends StatelessWidget {
  const _TimerPill({required this.session, required this.tone});
  final WorkSession session;
  final WorkTone tone;

  @override
  Widget build(BuildContext context) {
    final on = session.isOnShift;
    // Shift state is otherwise only the dot's colour once the timer runs.
    return Semantics(
      container: true,
      label: on ? 'On shift' : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: tone.upperSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? const Color(0xFF34C77B) : const Color(0xFF8FA3C7),
              ),
            ),
            const SizedBox(width: 8),
            if (on && session.confirmedAt != null)
              WorkTicker(
                builder: (_, now) => Text(
                  workElapsed(now.difference(session.confirmedAt!)),
                  key: const ValueKey('work-timer'),
                  style: TextStyle(
                    color: tone.onUpper,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              )
            else
              Text(
                on ? '—' : 'Off shift',
                key: const ValueKey('work-timer'),
                style: TextStyle(
                  color: tone.onUpper,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// My Business | On Shift, for the highest role.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.business,
    required this.tone,
    required this.onChanged,
  });

  final bool business;
  final WorkTone tone;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, IconData icon, bool selected, bool target) {
      return Expanded(
        child: Semantics(
          container: true,
          button: true,
          selected: selected,
          child: InkWell(
            key: ValueKey('work-mode-${target ? 'business' : 'shift'}'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => onChanged(target),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              decoration: BoxDecoration(
                color: selected ? tone.onUpper : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? tone.upper : tone.onUpperMuted,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: selected ? tone.upper : tone.onUpperMuted,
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tone.upperSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          seg('My Business', HugeIconsStroke.shield01, business, true),
          seg('On Shift', HugeIconsStroke.clock01, !business, false),
        ],
      ),
    );
  }
}

/// For other screens that need the shift as the dashboard reports it.
Shift? currentShiftOf(WorkerDashboard? d) => d?.currentShift;
