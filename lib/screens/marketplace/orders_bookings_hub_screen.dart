// lib/screens/marketplace/orders_bookings_hub_screen.dart
// =============================================================================
// ORDERS & BOOKINGS — one place for everything a customer has bought or
// booked in the marketplace, and what each one is waiting for.
//
// Before, each kind lived somewhere else or nowhere: store orders behind the
// marketplace receipt icon, trips only from the transit success sheet, no
// list of hotel or table reservations at all (the check-in QR showed once and
// was lost), invoices only from a store that sent one.
//
//   Needs you  the few things waiting on the customer right now, most urgent
//              first: answer an ID-check boarding, pay a saved order, today's
//              boarding pass or check-in QR, confirm a handed-over order, an
//              unpaid bill, a table bill the restaurant has ready. Each opens
//              the thing itself.
//   Orders     store orders, with Pay / Got it / Report a problem
//   Trips      transit bookings, boarding QR, the ID-check answer
//   Reservations  stays and tables, with the check-in QR on the day
//   Bills      table tabs still open or ready to pay, then invoices,
//              unpaid first
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/widgets/expiry_countdown.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/screens/storefront_order_history_screen.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/money/native_amount_display.dart'
    show nativeAmountTextProvider;
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

enum HubTab { orders, trips, reservations, bills }

HubTab hubTabFromQuery(String? raw) => switch ((raw ?? '').toLowerCase()) {
  'trips' => HubTab.trips,
  'reservations' || 'stays' => HubTab.reservations,
  'bills' || 'invoices' => HubTab.bills,
  _ => HubTab.orders,
};

enum HubTaskKind {
  answerBoarding,
  answerCheckIn,
  payOrder,
  boardingPass,
  checkIn,
  confirmOrder,
  payBill,
  payTab,
}

/// One thing waiting on the customer. [route] opens it directly; without
/// one, the hub switches to [tab], where the item's own actions are.
@immutable
class HubTask {
  const HubTask({
    required this.kind,
    required this.title,
    required this.detail,
    required this.tab,
    this.route,
    this.id,
  });
  final HubTaskKind kind;
  final String title;
  final String detail;
  final HubTab tab;
  final String? route;
  final String? id;
}

String _clock(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _day(DateTime t) {
  final l = t.toLocal();
  return '${_days[l.weekday - 1]} ${l.day} ${_months[l.month - 1]}';
}

/// What needs the customer now, most urgent first. Pure, for tests.
/// "Pay GH₵ 450.00" when a cedi figure can be shown; "Pay a bill" when the
/// bill is USDC-native and no cedi value is known (never a made-up figure).
String _billTitle(double usdc, ResolvedNativeAmount Function(double)? show) {
  if (show == null) return 'Pay ${storeUsdcLabel(usdc)}';
  final r = show(usdc);
  return r.kind == EquivalenceKind.unavailable
      ? 'Pay a bill'
      : 'Pay ${r.primary}';
}

/// The other denomination, kept as a secondary note: the estimate's source
/// for a cedi customer, or the USDC amount with the cedi value as "—".
String _billNote(double usdc, ResolvedNativeAmount Function(double)? show) {
  if (show == null) return '';
  final r = show(usdc);
  return r.kind == EquivalenceKind.unavailable
      ? ' · ${r.primary} · cedi value \u2014'
      : ' · ${r.secondary}';
}

List<HubTask> hubTasks({
  List<Map<String, dynamic>> orders = const [],
  List<TransitBookingSummary> trips = const [],
  List<ReservationSummary> reservations = const [],
  List<BusinessInvoice> invoices = const [],
  List<DineInTab> tabs = const [],
  required DateTime now,

  /// How a USDC-native bill is shown (cedi first for a cedi customer). Left
  /// null, the bill reads in its own USDC.
  ResolvedNativeAmount Function(double usdc)? billAmount,

  /// Set while the app takes no payments (the launch edition). A bill then
  /// says who to pay instead of "Pay", and an earlier order that could only
  /// be paid in the app is not a task.
  EditionMoney? payDirect,
}) {
  final out = <HubTask>[];
  for (final t in trips.where((t) => t.awaitsBoardingAnswer)) {
    out.add(
      HubTask(
        kind: HubTaskKind.answerBoarding,
        title: 'Was this you?',
        detail: 'Boarded by ID check · ${t.origin} → ${t.destination}',
        tab: HubTab.trips,
        id: t.id,
      ),
    );
  }
  for (final r in reservations.where((r) => r.awaitsCheckInAnswer)) {
    out.add(
      HubTask(
        kind: HubTaskKind.answerCheckIn,
        title: 'Was this you?',
        detail: 'Checked in by ID check · ${r.businessName}',
        tab: HubTab.reservations,
        id: r.id,
      ),
    );
  }
  for (final o in orders) {
    final payment = StoreOrderPayment.fromOrder(o);
    if (payment == null || payDirect != null) continue;
    out.add(
      HubTask(
        kind: HubTaskKind.payOrder,
        // A cedi order reads in cedi; an older USDC-native order is shown
        // cedi first like a bill, with its USDC amount as the note.
        title: !payment.canPay
            ? 'Pay'
            : payment.inCedi
            ? 'Pay ${payment.totalLabel}'
            : _billTitle(payment.totalUsdc, billAmount),
        detail:
            '${payment.storeName} · not paid yet'
            '${payment.canPay && !payment.inCedi ? _billNote(payment.totalUsdc, billAmount) : ''}',
        tab: HubTab.orders,
        id: o['id']?.toString(),
      ),
    );
  }
  for (final t in trips) {
    final at = t.departureAt;
    if (!t.canShowBoardingQr || at == null) continue;
    if (at.isAfter(now.add(const Duration(hours: 24))) ||
        at.isBefore(now.subtract(const Duration(hours: 1)))) {
      continue;
    }
    out.add(
      HubTask(
        kind: HubTaskKind.boardingPass,
        title: 'Boarding pass',
        detail: '${t.origin} → ${t.destination} · ${_clock(at)}',
        tab: HubTab.trips,
        route: '/marketplace/transit/boarding/${t.id}',
        id: t.id,
      ),
    );
  }
  for (final r in reservations) {
    if (!r.canShowCheckInQr(now)) continue;
    out.add(
      HubTask(
        kind: HubTaskKind.checkIn,
        title: 'Check-in QR',
        detail: '${r.businessName} · ${r.start != null ? _day(r.start!) : ''}',
        tab: HubTab.reservations,
        route: '/marketplace/booking/checkin-qr/${r.id}',
        id: r.id,
      ),
    );
  }
  for (final o in orders) {
    if (storeOrderStage(o) != StoreOrderStage.confirm) continue;
    final store = o['businessProfile'] is Map
        ? (o['businessProfile']['businessName']?.toString() ?? 'The store')
        : 'The store';
    out.add(
      HubTask(
        kind: HubTaskKind.confirmOrder,
        title: 'Got your order?',
        detail: '$store handed it over',
        tab: HubTab.orders,
        id: o['id']?.toString(),
      ),
    );
  }
  // A table bill the restaurant has ready (FINALIZED): the customer is at
  // the table, so it comes before invoices.
  for (final t in tabs.where((t) => t.status == 'FINALIZED')) {
    out.add(
      HubTask(
        kind: HubTaskKind.payTab,
        title: payDirect == null
            ? 'Pay ${t.money(t.grandTotal)}'
            : 'Bill ready · ${payDirect.tab(t, t.grandTotal)}',
        detail:
            '${t.businessName.isEmpty ? 'Your table' : t.businessName}'
            '${t.tableLabel != null ? ' · table ${t.tableLabel}' : ''}'
            ' · ${payDirect == null ? 'bill ready' : 'pay at the table'}',
        tab: HubTab.bills,
        route: AzRoutes.dineInTab(t.id),
        id: t.id,
      ),
    );
  }
  for (final i in invoices.where((i) => i.status == InvoiceStatus.sent)) {
    out.add(
      HubTask(
        kind: HubTaskKind.payBill,
        title: payDirect != null
            ? 'Bill · ${payDirect.billTotal(i)}'
            : i.isGhs
            ? 'Pay ${AzMoney.ghsExact(i.billTotalGhs) ?? 'a bill'}'
            : _billTitle(i.billTotalUsdc, billAmount),
        detail:
            [
              i.businessName ?? 'A bill',
              i.invoiceRef,
              if (payDirect != null) 'pay the business',
            ].join(' · ') +
            (payDirect != null || i.isGhs
                ? ''
                : _billNote(i.billTotalUsdc, billAmount)),
        tab: HubTab.bills,
        route: '/business-market/invoices/${i.id}',
        id: i.id,
      ),
    );
  }
  return out;
}

/// [hubTasks] over what the app has read so far, for this page and for the
/// cart sheet of the bottom bar.
List<HubTask> watchHubTasks(WidgetRef ref, DateTime now) {
  final currency = ref.watch(currencyProvider);
  final rate = ref.watch(fxRateProvider).valueOrNull;
  return hubTasks(
    orders: ref.watch(myStoreOrdersProvider).valueOrNull ?? const [],
    trips: ref.watch(myTransitBookingsProvider).valueOrNull ?? const [],
    reservations: ref.watch(myReservationsProvider).valueOrNull ?? const [],
    invoices: ref.watch(myInvoicesProvider).invoices,
    tabs: ref.watch(myDineInTabsProvider).valueOrNull ?? const [],
    now: now,
    billAmount: (usdc) => resolveNativeAmount(
      amountUsdc: usdc,
      preference: currency,
      snapshot: rate,
    ),
    payDirect: ref.watch(payDirectOnlyProvider)
        ? ref.watch(editionMoneyProvider)
        : null,
  );
}

class OrdersBookingsHubScreen extends ConsumerStatefulWidget {
  const OrdersBookingsHubScreen({
    super.key,
    this.initialTab = HubTab.orders,
    this.secondFactorPrompt,
    this.now,
  });

  final HubTab initialTab;

  /// Replaces the second-factor sheet (tests).
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  /// A fixed clock (tests and captures).
  final DateTime? now;

  @override
  ConsumerState<OrdersBookingsHubScreen> createState() =>
      _OrdersBookingsHubScreenState();
}

class _OrdersBookingsHubScreenState
    extends ConsumerState<OrdersBookingsHubScreen>
    with SingleTickerProviderStateMixin {
  /// Launch edition: while Bills waits, the Bills tab is not built.
  late final bool _billsWaits = ref.read(
    featureLockedProvider(LaunchFeature.bills),
  );

  late final TabController _tabs = TabController(
    length: _billsWaits ? HubTab.values.length - 1 : HubTab.values.length,
    vsync: this,
    initialIndex: widget.initialTab.index.clamp(
      0,
      (_billsWaits ? HubTab.values.length - 1 : HubTab.values.length) - 1,
    ),
  );

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final invoices = ref.read(myInvoicesProvider);
      if (invoices.invoices.isEmpty && !invoices.isLoading) {
        ref.read(myInvoicesProvider.notifier).load();
      }
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _open(HubTask task) {
    if (task.route != null) {
      context.push(task.route!);
    } else {
      _tabs.animateTo(task.tab.index.clamp(0, _tabs.length - 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = watchHubTasks(ref, widget.now ?? DateTime.now());
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final labels = [
      'Orders',
      'Trips',
      'Reservations',
      if (!_billsWaits) 'Bills',
    ];
    return AzTwoToneScope(
      tone: tone,
      child: Scaffold(
        backgroundColor: tone.lowerFill,
        body: Column(
          children: [
            ColoredBox(
              color: tone.upperFill,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AzDoodleWallpaper(
                      page: DoodlePage.marketplace,
                      ink: tone.upper.textPrimary,
                      fadeBottom: 40,
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 12, 2),
                          child: Row(
                            children: [
                              AzFrameIconButton(
                                key: const ValueKey('hub-back'),
                                icon: HugeIconsStroke.arrowLeft01,
                                label: 'Back',
                                onTap: () {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go(AzRoutes.shell);
                                  }
                                },
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    'Orders',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AzText.display.copyWith(
                                      color: tone.upper.textPrimary,
                                      fontSize: 26,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                          child: Text(
                            'Orders, trips, reservations and bills',
                            style: TextStyle(
                              color: tone.upper.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (tasks.isNotEmpty)
                          NeedsYouStrip(
                            tasks: tasks,
                            tone: tone,
                            onOpen: _open,
                          ),
                        ActivityChips(
                          labels: labels,
                          selected: _tabs.index,
                          tone: tone,
                          onSelect: (i) => _tabs.animateTo(i),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: AzTwoToneFrame.blendHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tone.upperFill, tone.lowerFill],
                  ),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  StoreOrdersView(
                    secondFactorPrompt: widget.secondFactorPrompt,
                  ),
                  const MyTransitTripsView(),
                  MyReservationsView(now: widget.now),
                  if (!_billsWaits) const MyBillsView(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The few things waiting on the customer, most urgent first.
class NeedsYouStrip extends StatelessWidget {
  const NeedsYouStrip({
    super.key,
    required this.tasks,
    required this.tone,
    required this.onOpen,
  });
  final List<HubTask> tasks;
  final AzTwoTone tone;
  final void Function(HubTask) onOpen;

  IconData _icon(HubTaskKind k) => switch (k) {
    HubTaskKind.answerBoarding => HugeIconsStroke.identityCard,
    HubTaskKind.answerCheckIn => HugeIconsStroke.identityCard,
    HubTaskKind.payOrder => HugeIconsStroke.wallet01,
    HubTaskKind.boardingPass => HugeIconsStroke.qrCode,
    HubTaskKind.checkIn => HugeIconsStroke.qrCode,
    HubTaskKind.confirmOrder => HugeIconsStroke.package,
    HubTaskKind.payBill => HugeIconsStroke.invoice01,
    HubTaskKind.payTab => HugeIconsStroke.restaurant01,
  };

  /// Room for the title and two lines of detail at the reader's own text size.
  /// 84 at the ordinary size; a fixed 84 cut the text off at larger ones.
  static double _cardHeight(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    final body = DefaultTextStyle.of(context).style.height ?? 1.5;
    final lines =
        text.scale(15) * math.max(body, 1.5) + 2 + text.scale(12.5) * 1.25 * 2;
    return math.max(84, (24 + lines).ceilToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return Container(
      key: const ValueKey('hub-needs-you'),
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Needs you',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: _cardHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: tasks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final t = tasks[i];
                return Semantics(
                  button: true,
                  label: '${t.title}. ${t.detail}',
                  excludeSemantics: true,
                  child: ScaleTap(
                    key: ValueKey('hub-task-${t.kind.name}-${t.id ?? i}'),
                    onTap: () => onOpen(t),
                    child: Container(
                      width: 244,
                      padding: const EdgeInsets.all(12),
                      decoration: ShapeDecoration(
                        color: tone.chipFill,
                        shape: activitySquircle(84),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(
                              color: c.textPrimary,
                              shape: activitySquircle(44),
                            ),
                            child: Icon(
                              _icon(t.kind),
                              color: tone.upperFill,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    fontFeatures: AzText.tabular,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  t.detail,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12.5,
                                    height: 1.25,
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
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reservations: stays and tables ──────────────────────────────────────────

/// The two-tone palette for a hub body: the enclosing page's, or the theme's
/// own when the view is used on its own.
AzTwoTone _hubTone(BuildContext context, WidgetRef ref) =>
    AzTwoToneScope.maybeOf(context) ?? AzTwoTone.of(ref.watch(themeProvider));

class MyReservationsView extends ConsumerWidget {
  const MyReservationsView({super.key, this.now});
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = _hubTone(context, ref);
    final colors = tone.lower;
    final list = ref.watch(myReservationsProvider);
    return list.when(
      loading: () => ActivitySkeleton(tone: tone),
      error: (_, _) => _HubMessage(
        tone: tone,
        scene: AzStateScene.error,
        title: 'We could not load your reservations.',
        action: 'Try again',
        onAction: () => ref.invalidate(myReservationsProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return _HubMessage(
            tone: tone,
            scene: AzStateScene.emptyBox,
            title: 'No reservations yet.',
            detail: 'Tables and stays you book appear here.',
          );
        }
        // Upcoming and current first, then the rest as they came.
        final sorted = [...items]
          ..sort((a, b) {
            if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
            final at = a.start ?? DateTime(0);
            final bt = b.start ?? DateTime(0);
            return a.isActive ? at.compareTo(bt) : bt.compareTo(at);
          });
        return RefreshIndicator(
          onRefresh: () => ref.refresh(myReservationsProvider.future),
          child: ListView.separated(
            padding: navBandScrollPadding(
              context,
              base: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            ),
            itemCount: sorted.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _ReservationCard(
              r: sorted[i],
              colors: colors,
              now: now ?? DateTime.now(),
            ),
          ),
        );
      },
    );
  }
}

/// Where a stay or a table booking is, in words.
String reservationStatusWord(String status) => switch (status.toUpperCase()) {
  'PENDING' => 'Requested · waiting for the business',
  'CONFIRMED' => 'Confirmed',
  'CHECKED_IN' => 'Checked in',
  'CHECKED_OUT' || 'COMPLETED' => 'Completed',
  'CANCELLED_CUSTOMER' || 'CANCELLED_BUSINESS' => 'Cancelled',
  'NO_SHOW' => 'Missed',
  _ => status,
};

class _ReservationCard extends ConsumerWidget {
  const _ReservationCard({
    required this.r,
    required this.colors,
    required this.now,
  });
  final ReservationSummary r;
  final AzamanColors colors;
  final DateTime now;

  /// The payment in the stay's own currency (cedis for a cedi stay).
  String? get _money => r.directLine ?? r.paymentLine;

  Future<void> _confirmIdCheck(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(marketplaceBookingServiceProvider)
          .confirmStayIdCheckIn(r.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Thanks. ${r.businessName} is paid now.')),
      );
      ref.invalidate(myReservationsProvider);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is MarketplaceBookingException
                ? e.message
                : e is ApiException
                ? e.message
                : 'Could not confirm. Try again.',
          ),
        ),
      );
    }
  }

  Future<void> _reportIdCheck(BuildContext context, WidgetRef ref) async {
    // The dialog owns its text field; it answers the reason ('' when none),
    // or null when the guest goes back.
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) =>
          _StayReportDialog(reservationId: r.id, businessName: r.businessName),
    );
    if (text == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final already = await ref
          .read(marketplaceBookingServiceProvider)
          .reportStayIdCheckIn(r.id, reason: text);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            already
                ? 'Already reported. The payment stays held for review.'
                : 'Reported. The payment stays held while Azaman reviews it.',
          ),
        ),
      );
      ref.invalidate(myReservationsProvider);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is MarketplaceBookingException
                ? e.message
                : e is ApiException
                ? e.message
                : 'Could not report. Try again.',
          ),
        ),
      );
    }
  }

  /// What cancelling now returns: the stay price, or (inside the hotel's late
  /// window) the price less the hotel's share. The fee is not refunded.
  String get _cancelText {
    final split = r.isPaidHeld ? r.cancellationSplit(now) : null;
    if (split == null) {
      return '${r.businessName} is told you are not coming.';
    }
    final shareBps = r.cancellationShareBps(now);
    final back = split.back?.label;
    final backLine = back == null
        ? 'Nothing comes back to your wallet.'
        : 'You get $back back in your wallet.';
    if (shareBps > 0) {
      final kept = split.kept?.label;
      final pct = (shareBps / 100) == (shareBps / 100).roundToDouble()
          ? '${(shareBps / 100).toInt()}%'
          : '${(shareBps / 100).toStringAsFixed(2)}%';
      final why = r.start != null && !now.isBefore(r.start!)
          ? 'This is on the check-in day'
          : 'This is within ${r.lateCancelHours} hours of the check-in day';
      return '$why, so ${r.businessName} keeps $pct'
          '${kept == null ? '' : ' ($kept)'}. '
          '$backLine '
          'The Azaman fee is not refunded.';
    }
    return '$backLine The Azaman fee is not refunded.';
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.isStay ? 'Cancel this stay?' : 'Cancel this booking?'),
        content: Text(_cancelText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: ValueKey('reservation-cancel-confirm-${r.id}'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel it'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(marketplaceBookingServiceProvider).cancelReservation(r.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            r.isPaidHeld
                ? 'Cancelled. The money is back in your wallet.'
                : 'Cancelled.',
          ),
        ),
      );
      ref.invalidate(myReservationsProvider);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : 'Could not cancel. Try again.',
          ),
        ),
      );
    }
  }

  String get _status => reservationStatusWord(r.status);

  String get _when {
    final s = r.start;
    if (s == null) return '';
    if (r.isStay && r.end != null) {
      final n = r.nights;
      return '${_day(s)} → ${_day(r.end!)} · $n ${n == 1 ? 'night' : 'nights'}';
    }
    return '${_day(s)} · ${_clock(s)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guests = r.isStay
        ? '${r.partySize} ${r.partySize == 1 ? 'guest' : 'guests'}'
        : 'Table for ${r.partySize}';
    return Container(
      key: ValueKey('reservation-${r.id}'),
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: activitySquircle(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NameFace(
                name: r.businessName.isEmpty ? '?' : r.businessName,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  r.businessName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (r.isTesting) ...[
                const SizedBox(width: 8),
                TestingTag(ink: colors.textPrimary),
              ],
            ],
          ),
          if (r.isStay && r.roomLine != null) ...[
            const SizedBox(height: 4),
            Text(
              r.roomLine!,
              key: ValueKey('reservation-room-${r.id}'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            [if (_when.isNotEmpty) _when, guests].join(' · '),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              fontFeatures: AzText.tabular,
            ),
          ),
          if (r.status.toUpperCase() == 'PENDING' && r.expiresAt != null) ...[
            const SizedBox(height: 4),
            ExpiryCountdown(
              expiresAt: r.expiresAt,
              label: 'Held for you for',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
          ],
          if (r.status.toUpperCase().startsWith('CANCELLED') &&
              cancelReasonText(r.cancelReason, booking: true) != null) ...[
            const SizedBox(height: 4),
            Text(
              cancelReasonText(r.cancelReason, booking: true)!,
              key: ValueKey('reservation-cancel-reason-${r.id}'),
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
          ],
          if (_money != null) ...[
            const SizedBox(height: 4),
            Text(
              _money!,
              key: ValueKey('reservation-money-${r.id}'),
              style: TextStyle(
                color: r.isPaidHeld ? colors.textPrimary : colors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: AzText.tabular,
              ),
            ),
          ],
          if (r.awaitsCheckInAnswer) ...[
            const SizedBox(height: 10),
            Container(
              key: ValueKey('reservation-idcheck-${r.id}'),
              padding: const EdgeInsets.all(12),
              decoration: ShapeDecoration(
                color: colors.textPrimary.withValues(alpha: 0.06),
                shape: activitySquircle(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Checked in by ID check',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${r.businessName} checked your ID and checked you in. Was this you?',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilledButton.tonal(
                        key: ValueKey('checkin-yes-${r.id}'),
                        onPressed: () => _confirmIdCheck(context, ref),
                        child: const Text('Yes, it was me'),
                      ),
                      TextButton(
                        key: ValueKey('checkin-not-me-${r.id}'),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.danger,
                        ),
                        onPressed: () => _reportIdCheck(context, ref),
                        child: const Text('Not me'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$_status · ${r.reservationRef}',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
              ),
              if (r.canShowCheckInQr(now))
                FilledButton.icon(
                  key: ValueKey('reservation-qr-${r.id}'),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      context.push('/marketplace/booking/checkin-qr/${r.id}'),
                  icon: const Icon(HugeIconsStroke.qrCode, size: 18),
                  label: const Text('Check-in QR'),
                ),
            ],
          ),
          if (r.canPayDirect) ...[
            const SizedBox(height: 10),
            PayShopButton(
              key: ValueKey('reservation-pay-${r.id}'),
              kind: BillKind.stay,
              id: r.id,
              label: 'Pay ${r.price!.label}',
              colors: colors,
              onBack: () => ref.invalidate(myReservationsProvider),
            ),
          ],
          if (r.canCancel(now) || r.isStay)
            Row(
              children: [
                if (r.canCancel(now))
                  TextButton(
                    key: ValueKey('reservation-cancel-${r.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.danger,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _cancel(context, ref),
                    child: Text(r.isStay ? 'Cancel stay' : 'Cancel booking'),
                  ),
                const Spacer(),
                // The guest's page for this stay: room, dates, QR, money.
                if (r.isStay)
                  TextButton(
                    key: ValueKey('reservation-stay-${r.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.textPrimary,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => context.push('/stays/${r.id}'),
                    child: const Text('Your stay'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ── Bills: invoices, unpaid first ───────────────────────────────────────────

class MyBillsView extends ConsumerWidget {
  const MyBillsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = _hubTone(context, ref);
    final colors = tone.lower;
    final state = ref.watch(myInvoicesProvider);
    // Ready to pay first, then the open ones, newest first within each.
    final tabs =
        [
          ...(ref.watch(myDineInTabsProvider).valueOrNull ??
              const <DineInTab>[]),
        ]..sort((a, b) {
          final ra = a.status == 'FINALIZED';
          final rb = b.status == 'FINALIZED';
          if (ra != rb) return ra ? -1 : 1;
          return b.openedAt.compareTo(a.openedAt);
        });
    if (state.isLoading && state.invoices.isEmpty && tabs.isEmpty) {
      return ActivitySkeleton(tone: tone);
    }
    final bills =
        state.invoices.where((i) => i.status != InvoiceStatus.draft).toList()
          ..sort((a, b) {
            final ua = a.status == InvoiceStatus.sent;
            final ub = b.status == InvoiceStatus.sent;
            if (ua != ub) return ua ? -1 : 1;
            return b.createdAt.compareTo(a.createdAt);
          });
    if (bills.isEmpty && tabs.isEmpty) {
      return _HubMessage(
        tone: tone,
        scene: AzStateScene.receipt,
        title: 'No bills yet.',
        detail: 'When a business sends you a bill, it shows here.',
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(myDineInTabsProvider);
        await ref.read(myInvoicesProvider.notifier).load();
      },
      child: ListView(
        padding: navBandScrollPadding(
          context,
          base: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        ),
        children: [
          if (tabs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'At the table',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final t in tabs) ...[
              _TableTabTile(tab: t, colors: colors),
              const SizedBox(height: 10),
            ],
            if (bills.isNotEmpty) const SizedBox(height: 8),
          ],
          for (final i in bills) ...[
            _BillTile(invoice: i, colors: colors),
            const SizedBox(height: 10),
          ],
          Center(
            child: TextButton(
              onPressed: () => context.push('/business-market/invoices'),
              child: const Text('All invoices'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A table tab: the running total while eating, "Pay" once the bill is
/// ready. Opens the tab itself (order more, see items, pay).
class _TableTabTile extends ConsumerWidget {
  const _TableTabTile({required this.tab, required this.colors});
  final DineInTab tab;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(editionMoneyProvider).tab(tab, tab.grandTotal);
    final ready = tab.status == 'FINALIZED';
    final where = [
      if (tab.businessName.isNotEmpty) tab.businessName,
      if (tab.tableLabel != null) 'Table ${tab.tableLabel}',
    ].join(' · ');
    return Material(
      color: colors.card,
      shape: activitySquircle(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('hub-table-tab-${tab.id}'),
        onTap: () => context.push(AzRoutes.dineInTab(tab.id)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              NameFace(
                name: tab.businessName.isEmpty ? 'Table' : tab.businessName,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      where.isEmpty ? 'Your table' : where,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (tab.isTesting) ...[
                      const SizedBox(height: 4),
                      TestingTag(ink: colors.textPrimary),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      ready
                          ? 'Bill ready · ${tab.items.length} item${tab.items.length == 1 ? '' : 's'}'
                          : 'Open since ${_clock(tab.openedAt)} · ${tab.items.length} item${tab.items.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                ready && !ref.watch(payDirectOnlyProvider)
                    ? 'Pay $total'
                    : total,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillTile extends ConsumerWidget {
  const _BillTile({required this.invoice, required this.colors});
  final BusinessInvoice invoice;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(nativeAmountTextProvider);
    final edition = ref.watch(editionMoneyProvider);
    final unpaid = invoice.status == InvoiceStatus.sent;
    final label = switch (invoice.status) {
      InvoiceStatus.sent => 'Unpaid',
      InvoiceStatus.paid => 'Paid',
      InvoiceStatus.voided => 'Void',
      InvoiceStatus.draft => 'Draft',
    };
    return Material(
      color: colors.card,
      shape: activitySquircle(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('bill-${invoice.id}'),
        onTap: () => context.push('/business-market/invoices/${invoice.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              NameFace(name: invoice.businessName ?? 'Bill', size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoice.businessName ?? 'Bill',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    if (invoice.isTesting) ...[
                      const SizedBox(height: 4),
                      TestingTag(ink: colors.textPrimary),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      [
                        invoice.invoiceRef,
                        if (invoice.tableLabel != null) invoice.tableLabel!,
                      ].join(' · '),
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    invoice.isGhs || edition.cediOnly
                        ? edition.billTotal(invoice)
                        : money(invoice.billTotalUsdc),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyle(
                      color: unpaid ? colors.textPrimary : colors.textTertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubMessage extends StatelessWidget {
  const _HubMessage({
    required this.tone,
    required this.scene,
    required this.title,
    this.detail,
    this.action,
    this.onAction,
  });
  final AzTwoTone tone;
  final AzStateScene scene;
  final String title;
  final String? detail;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: ActivityMessage(
      scene: scene,
      title: title,
      body: detail ?? '',
      tone: tone,
      actionLabel: action,
      onAction: onAction,
    ),
  );
}

/// "This wasn't you?": what happened, optional. Pops the reason ('' when
/// none was given), or null when the guest goes back.
class _StayReportDialog extends StatefulWidget {
  const _StayReportDialog({
    required this.reservationId,
    required this.businessName,
  });
  final String reservationId;
  final String businessName;

  @override
  State<_StayReportDialog> createState() => _StayReportDialogState();
}

class _StayReportDialogState extends State<_StayReportDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('This wasn\'t you?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.businessName} is not paid while Azaman reviews it. '
            'Tell us what happened (optional).',
          ),
          const SizedBox(height: 12),
          TextField(
            key: ValueKey('checkin-report-reason-${widget.reservationId}'),
            controller: _reason,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'For example: I have not arrived yet',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back'),
        ),
        FilledButton(
          key: ValueKey('checkin-report-send-${widget.reservationId}'),
          onPressed: () => Navigator.of(context).pop(_reason.text),
          child: const Text('Report it'),
        ),
      ],
    );
  }
}
