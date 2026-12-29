import 'order_comparison.dart';
import 'owner_routes.dart';

import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/business_payments/receiving_account.dart';
import 'package:azaman/business_payments/receiving_account_page.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/widgets/nav_transitions.dart';
// =============================================================================
// BUSINESS DASHBOARD SCREEN — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Owner-only management surface. Requires a registered business; if the user
// has none it redirects to the registration screen. Shows a 2×2 stats grid,
// the most recent orders, quick actions (add product, KYB, reviews, products),
// the owner's product list with edit/delete, and a KYB prompt banner when the
// business is not yet verified.
// =============================================================================

import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_sales/owner_today.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/merchant_cedi.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:azaman/screens/marketplace/ride_crew_screen.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_directory.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/business_place/papers_screen.dart';
import 'package:azaman/business_place/place_data.dart' show Checked, Place;
import 'package:azaman/business_goods/good_screen.dart';
import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/business_stay/desk_data.dart' show waitingProvider;

final ownerDeskProvider = FutureProvider.autoDispose
    .family<FrontDeskDay, String>(
      (ref, id) => HotelStaffService(
        ref.watch(apiClientProvider),
        workplaceId: id,
      ).frontDesk(DateUtils.dateOnly(DateTime.now())),
    );

class BusinessDashboardScreen extends ConsumerWidget {
  /// Test seam: defaults to the real service; tests inject a subclass
  /// returning DTO-shaped fixtures. Production call sites are unchanged.
  final BusinessService? service;
  const BusinessDashboardScreen({super.key, this.service});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The notifier changes on account switches, including a new owner with
    // no loaded profile. Never reuse another desk's figures or menu.
    final owner = ref.watch(myBusinessProvider.notifier);
    final id = ref.watch(
      myBusinessProvider.select((state) => state.profile?.id),
    );
    return _OwnerDesk(key: ValueKey((owner, id)), service: service);
  }

  /// The latest seven dated buckets of the backend revenue series, in
  /// chronological order. Sorting by `date` ('YYYY-MM-DD', so lexicographic
  /// order equals chronological order) makes the selection robust even if
  /// the transport or a cache ever hands the buckets over out of order.
  /// Zero-revenue buckets are preserved — they are part of the truth.
  @visibleForTesting
  static List<DailyRevenue> sevenDayRevenueSeries(BusinessStats? stats) {
    final all = stats?.revenueByDay;
    if (all == null || all.isEmpty) return const [];
    final ordered = [...all]..sort((a, b) => a.date.compareTo(b.date));
    if (ordered.length <= 7) return ordered;
    return ordered.sublist(ordered.length - 7);
  }
}

class _OwnerDesk extends ConsumerStatefulWidget {
  const _OwnerDesk({required super.key, this.service});
  final BusinessService? service;
  @override
  ConsumerState<_OwnerDesk> createState() => _BusinessDashboardScreenState();
}

class _BusinessDashboardScreenState extends ConsumerState<_OwnerDesk> {
  BusinessStats? _stats;
  List<BusinessProduct> _products = const [];
  bool _loading = true;
  bool _productsFailed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(myBusinessProvider).profile == null) {
        // Loading a profile mounts a new desk keyed by the returned id.
        unawaited(ref.read(myBusinessProvider.notifier).loadOnce());
        return;
      }
      unawaited(_loadDashboard());
    });
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    final request = ++_request;
    final profile = ref.read(myBusinessProvider).profile;
    if (profile == null) return;
    final service =
        widget.service ?? BusinessService(catalogueWorkplace: profile.id);
    if (profile.category == 'HOSPITALITY' || profile.category == 'HOTEL') {
      ref.invalidate(ownerDeskProvider(profile.id));
      ref.invalidate(waitingProvider(profile.id));
    }
    ref.invalidate(shopPaymentCountsProvider(profile.id));
    ref.invalidate(ownerDayProvider(profile.id));
    BusinessStats? stats;
    ProductPage? page;
    await Future.wait<void>([
      service.getBusinessStats().then<void>((value) {
        stats = value;
      }, onError: (Object _) {}),
      service.getMyProducts().then<void>((value) {
        page = value;
      }, onError: (Object _) {}),
    ]);
    if (!mounted || request != _request) return;
    setState(() {
      _stats = stats;
      _products = page?.products ?? const [];
      _productsFailed = page == null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final myBiz = ref.watch(myBusinessProvider);

    if (myBiz.profile == null && myBiz.error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My Business')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load your business.'),
              FilledButton(
                onPressed: () => ref.read(myBusinessProvider.notifier).load(),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    // Redirect only after a confirmed absence of ownership.
    if (myBiz.hasLoaded && !myBiz.isLoading && myBiz.profile == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(myBiz, ref.read(myBusinessProvider))) {
          // NEW-A: canonical /business/register route; deep-linkable and
          // swap-safe via the router.
          context.pushReplacement(AzRoutes.businessRegister);
        }
      });
      return Scaffold(
        backgroundColor: colors.background,
        body: _DashboardSkeleton(colors: colors),
      );
    }

    final profile = myBiz.profile;
    final stay =
        profile?.category == "HOSPITALITY" || profile?.category == "HOTEL";
    final ride =
        profile?.category == 'LOGISTICS' || profile?.category == 'TRANSIT';
    final shop = profile?.category == 'RETAIL';
    final eat =
        profile?.category == 'FOOD_BEVERAGE' ||
        profile?.category == 'RESTAURANT';

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.textPrimary),
        title: Text(
          profile?.businessName ?? 'My Business',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (profile != null)
            IconButton(
              tooltip: 'See your public page',
              icon: Icon(HugeIconsStroke.store01, color: colors.textSecondary),
              // NEW-A: canonical business profile route.
              onPressed: () =>
                  context.push(AzRoutes.businessProfile(profile.bizId)),
            ),
        ],
      ),
      body: _loading || profile == null
          ? const SkeletonList(itemHeight: 90, count: 5)
          : AzPullToRefresh(
              onRefresh: _loadDashboard,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!profile.isKybVerified) _kybBanner(colors, profile),
                    _unpaidBanner(colors, profile),
                    _paymentsBanner(colors, profile),
                    if (!profile.isSuspended)
                      OwnerToday(business: profile.id, owner: profile.userId),
                    if (ride || shop) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: ride
                              ? const Color(0xff123856)
                              : const Color(0xff533651),
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: WorkHeaderArt(
                          title: ride ? 'Departures' : 'Shop floor',
                          caption: ride
                              ? 'Trip operations'
                              : 'Pickup and delivery',
                          compact: true,
                          asset: ride
                              ? 'assets/visual/vehicles/ride_station.webp'
                              : 'assets/render/shop/store.webp',
                          motifs: ride
                              ? const [
                                  HugeIconsStroke.bus01,
                                  HugeIconsStroke.ticket01,
                                ]
                              : const [
                                  HugeIconsStroke.store01,
                                  HugeIconsStroke.shoppingBag01,
                                  HugeIconsStroke.package,
                                ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      _ownerOperations(colors, profile, ride: ride),
                      const SizedBox(height: 16),
                    ],
                    if (stay) ...[
                      _ownerDesk(colors, profile),
                      const SizedBox(height: 20),
                    ],
                    if (eat) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xff9d4326),
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: WorkHeaderArt(
                          title: 'Service',
                          caption: profile.businessName,
                          asset: 'dining_room',
                          compact: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (profile.category == 'FUEL') ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xff142133),
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: WorkHeaderArt(
                          title: 'Station',
                          caption: profile.businessName,
                          asset: 'assets/visual/vehicles/fuel_station.webp',
                          compact: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _quickActions(colors, profile),
                    const SizedBox(height: 16),
                    if (eat) _recentOrders(colors, profile),
                    if (_stats != null) ...[
                      const SizedBox(height: 12),
                      _orderReport(colors, _stats!, profile.id),
                      const SizedBox(height: 16),
                    ],
                    if (!eat) _recentOrders(colors, profile),
                    const SizedBox(height: 20),
                    if (!(stay || ride || profile.category == 'FUEL') ||
                        _products.isNotEmpty)
                      _productsManagement(colors, eat: eat, id: profile.id),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _ownerOperations(
    AzamanColors colors,
    BusinessProfile profile, {
    required bool ride,
  }) {
    final stats = _stats;
    final detail = ride
        ? 'Passenger lists and boarding'
        : stats == null
        ? 'Pickup and delivery'
        : '${stats.pendingOrders} pending / ${stats.disputedOrders} disputed';
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(20),
      child: ListTile(
        key: ValueKey(ride ? 'dashboard-trips' : 'dashboard-store-orders'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        leading: Icon(
          ride ? HugeIconsStroke.bus01 : HugeIconsStroke.shoppingBag01,
          color: colors.textPrimary,
        ),
        title: Text(
          ride ? "Today's trips" : 'Store orders',
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(detail, style: TextStyle(color: colors.textSecondary)),
        trailing: Icon(HugeIconsStroke.arrowRight01, color: colors.textPrimary),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ride
                  ? ProviderScope(
                      overrides: [
                        rideWorkplaceProvider.overrideWithValue(profile.id),
                        rideCrewServiceProvider.overrideWith(
                          (ref) => RideCrewService(
                            ref.watch(apiClientProvider),
                            workplaceId: profile.id,
                          ),
                        ),
                      ],
                      child: const RideCrewScreen(),
                    )
                  : ShopStaffOrdersScreen(
                      canWork: true,
                      workplaceId: profile.id,
                      storeName: profile.businessName,
                    ),
            ),
          );
          if (mounted && !ride) await _loadDashboard();
        },
      ),
    );
  }

  Widget _ownerDesk(AzamanColors colors, BusinessProfile profile) {
    final id = profile.id;
    final desk = ref.watch(ownerDeskProvider(id));
    final day = desk.asData?.value;
    // Requests nobody answered come before the rooms.
    final waits = (ref.watch(waitingProvider(id)).valueOrNull ?? const [])
        .where((r) => !r.forGuest)
        .length;
    final blocked = day?.arrivals
        .where((s) => s.room?.status != 'AVAILABLE')
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xff102f34),
            borderRadius: BorderRadius.circular(26),
          ),
          child: WorkHeaderArt(
            title: 'Front desk',
            caption: day == null
                ? profile.businessName
                : '${day.arrivals.length} arriving / ${day.departures.length} leaving',
            asset: 'facade',
            hotel: true,
            compact: true,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: colors.card,
          borderRadius: BorderRadius.circular(20),
          child: ListTile(
            key: const ValueKey('owner-front-desk'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            leading: Icon(HugeIconsStroke.hotel01, color: colors.textPrimary),
            title: Text(
              'Arrivals and departures',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              waits > 0
                  ? waits == 1
                        ? '1 request waits for your answer'
                        : '$waits requests wait for your answer'
                  : desk.hasError
                  ? 'Could not load the desk. Open to retry.'
                  : day == null
                  ? 'Checking rooms...'
                  : blocked == 0
                  ? 'Ready rooms: ${day.freeRooms ?? "\u2014"}'
                  : 'Check room readiness for $blocked ${blocked == 1 ? "arrival" : "arrivals"}',
              style: TextStyle(color: colors.textSecondary),
            ),
            trailing: Icon(
              HugeIconsStroke.arrowRight01,
              color: colors.textPrimary,
            ),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FrontDeskOf(businessId: id),
                ),
              );
              if (mounted) {
                ref.invalidate(ownerDeskProvider(id));
                ref.invalidate(waitingProvider(id));
              }
            },
          ),
        ),
      ],
    );
  }

  void _openPaymentDetails(BusinessProfile profile) => unawaited(
    pushWithHorizontalTransition<void>(
      context,
      ReceivingAccountPage(
        businessId: profile.id,
        name: profile.businessName,
        logoUrl: profile.logoUrl,
        accent: profile.brandAccentColor ?? profile.adAccentColor,
      ),
    ),
  );

  /// Shown only once the server said that nothing is saved: customers cannot
  /// pay this shop directly until there is.
  Widget _unpaidBanner(AzamanColors colors, BusinessProfile profile) {
    final saved = ref.watch(receivingStateProvider(profile.id)).valueOrNull;
    if (saved == null || !saved.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.accentSurface,
        borderRadius: BorderRadius.circular(20),
        child: ListTile(
          key: const ValueKey('dashboard-no-account'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          leading: Icon(HugeIconsStroke.moneyReceive01, color: colors.accent),
          title: Text(
            'Say where customers pay you',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            'Add your mobile money or bank account.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Icon(
            HugeIconsStroke.arrowRight01,
            color: colors.textPrimary,
          ),
          onTap: () => _openPaymentDetails(profile),
        ),
      ),
    );
  }

  /// Shown while customers wait for an answer, or for money back.
  Widget _paymentsBanner(AzamanColors colors, BusinessProfile profile) {
    final counts = ref.watch(shopPaymentCountsProvider(profile.id)).valueOrNull;
    if (counts == null || counts.all == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.accentSurface,
        borderRadius: BorderRadius.circular(20),
        child: ListTile(
          key: const ValueKey('dashboard-payments-to-check'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          leading: Icon(HugeIconsStroke.invoice01, color: colors.accent),
          title: Text(
            counts.title,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            counts.words,
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Icon(
            HugeIconsStroke.arrowRight01,
            color: colors.textPrimary,
          ),
          onTap: () => context.push(AzRoutes.paymentsToCheck(profile.id)),
        ),
      ),
    );
  }

  Widget _kybBanner(AzamanColors colors, BusinessProfile profile) {
    final state = Place.checkedOf(profile.kybStatus);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.warning.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(HugeIconsStroke.shield01, color: colors.warning, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  switch (state) {
                    Checked.looking => 'We are checking your papers',
                    Checked.refused => 'A paper needs another look',
                    _ => 'Get verified',
                  },
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(switch (state) {
                  Checked.looking => 'You are told as soon as we are done.',
                  Checked.refused => 'See what was wrong and send it again.',
                  _ => 'Show customers that your business is real.',
                }, style: TextStyle(color: colors.textTertiary, fontSize: 12)),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _openPlace(profile.id, papers: true),
            child: Text(
              state == Checked.notSent ? 'Start' : 'See',
              style: TextStyle(
                color: colors.warning,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// An order's amount in cedis: a cedi order's own amount as it is; a
  /// USDC (or legacy) order as its cedi value at the rate, marked ≈; a dash
  /// when the amount cannot be read or there is no rate. Never USDC.
  String _orderCedis(BusinessOrder o) {
    final a = o.amount;
    if (a == null) return StoreOrderAmount.unknown;
    if (a.isGhs) return a.label((_) => StoreOrderAmount.unknown);
    return MerchantCedi.of(usdc: a.usdc, rate: _rate).text;
  }

  /// The cedis per USDC to convert USDC-only figures with, or null.
  double? get _rate =>
      MerchantCedi.usableRate(ref.watch(fxRateProvider).asData?.value);

  /// Completed-order revenue in cedis: the real cedi part plus the USDC part
  /// converted at the rate (≈ when there is one). An older stats answer with
  /// no per-currency split is USDC only.
  CediFigure _revenueFigure(BusinessStats? s, double? rate) {
    if (s == null) return CediFigure.none;
    return MerchantCedi.of(
      ghs: s.revenueGhs,
      usdc: s.revenueUsdc ?? s.totalRevenue,
      rate: rate,
    );
  }

  bool _compare = false;
  bool _reportOpen = false;
  Widget _orderReport(AzamanColors colors, BusinessStats s, String businessId) {
    final rate = _rate;
    final revenue = _revenueFigure(s, rate);
    final orderCount = (s.ghsOrders + s.usdcOrders > 0
        ? s.ghsOrders + s.usdcOrders
        : s.completedOrders);
    final average = MerchantCedi.average(revenue, orderCount);
    Widget amount(String label, CediFigure figure) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        runSpacing: 6,
        children: [
          Text(label, style: TextStyle(color: colors.textSecondary)),
          Text(
            figure.unavailable
                ? '${figure.text}  ${MerchantCedi.rateUnavailable}'
                : figure.text,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
    final ratio = s.totalOrders > 0
        ? (s.completedOrders / s.totalOrders).clamp(0.0, 1.0)
        : null;
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _reportOpen,
            button: true,
            child: InkWell(
              key: const ValueKey('order-report'),
              onTap: () => setState(() => _reportOpen = !_reportOpen),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Order report',
                            style: TextStyle(
                              fontSize: 16,
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Icon(
                          _reportOpen
                              ? HugeIconsStroke.arrowUp01
                              : HugeIconsStroke.arrowDown01,
                          color: colors.textPrimary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${s.completedOrders} of ${s.totalOrders} orders completed',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    if (ratio != null) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: ratio,
                          color: colors.accent,
                          backgroundColor: colors.divider,
                          minHeight: 6,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          _reportTransition(
            !_reportOpen
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Divider(color: colors.divider, height: 1),
                            amount('Revenue', revenue),
                            amount('Per order', average),
                            if (_compare)
                              OrderComparison(businessId)
                            else
                              TextButton(
                                onPressed: () =>
                                    setState(() => _compare = true),
                                child: const Text('Compare dates'),
                              ),
                          ],
                        ),
                      ),
                      _revenueChart(colors),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _reportTransition(Widget child) {
    final duration = serviceDuration(azTierOf(context, ref));
    // A zero-length AnimatedSize can invalidate its own layout on expansion.
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      duration: duration,
      alignment: Alignment.topCenter,
      curve: Curves.easeOutCubic,
      child: child,
    );
  }

  Widget _quickActions(AzamanColors colors, BusinessProfile profile) {
    // Room and trip inventory have their own tools. The catalogue remains
    // available below for a hotel or operator selling additional products.
    final serviceDesk = const {
      'HOSPITALITY',
      'HOTEL',
      'LOGISTICS',
      'TRANSIT',
      'FUEL',
    }.contains(profile.category);
    final eat =
        profile.category == 'FOOD_BEVERAGE' || profile.category == 'RESTAURANT';
    final actions = [
      if (profile.category == 'FUEL')
        (
          'Fuel and prices',
          HugeIconsStroke.fuelStation,
          () => context.push(AzRoutes.businessFuel(profile.id)),
        ),
      (
        'Sales',
        HugeIconsStroke.chartHistogram,
        () => context.push(AzRoutes.businessSales(profile.id)),
      ),
      (
        'Money',
        HugeIconsStroke.coins01,
        () => context.push(AzRoutes.businessMoney(profile.id)),
      ),
      (
        'Customer chats',
        HugeIconsStroke.message01,
        () => context.push(AzRoutes.businessChats(profile.id)),
      ),
      if (eat)
        (
          'Tables and kitchen',
          HugeIconsStroke.restaurantTable,
          () => context.push(AzRoutes.businessService(profile.id)),
        ),
      if (eat)
        (
          'Guest book',
          HugeIconsStroke.userMultiple,
          () => context.push(AzRoutes.businessGuests(profile.id)),
        ),
      if (profile.category == 'LOGISTICS' || profile.category == 'TRANSIT')
        (
          'Routes',
          HugeIconsStroke.location05,
          () => showOwnerRoutes(context, profile.id),
        ),
      if (profile.category == 'LOGISTICS' || profile.category == 'TRANSIT')
        (
          'Trips',
          HugeIconsStroke.ticket01,
          () => context.push(AzRoutes.businessTrips(profile.id)),
        ),
      if (profile.category == 'LOGISTICS' || profile.category == 'TRANSIT')
        (
          'Vehicles',
          HugeIconsStroke.bus01,
          () => context.push(AzRoutes.businessVehicles(profile.id)),
        ),
      if (profile.category == 'HOSPITALITY' || profile.category == 'HOTEL')
        (
          'Rooms',
          HugeIconsStroke.bed,
          () => context.push(AzRoutes.businessRooms(profile.id)),
        ),
      if (!serviceDesk)
        (
          eat ? 'Menu' : 'Products',
          eat ? HugeIconsStroke.restaurant01 : HugeIconsStroke.package,
          _openGoods,
        ),
      if (!serviceDesk)
        (
          eat ? 'Add a dish' : 'Add a product',
          HugeIconsStroke.add01,
          () => _openGoods(then: GoodSteps.add(businessId: profile.id)),
        ),
      if (profile.category == 'RETAIL')
        (
          'Stock',
          HugeIconsStroke.deliveryTruck01,
          () => context.push(AzRoutes.businessStock(profile.id)),
        ),
      if (profile.category == 'RETAIL')
        (
          'Stock history',
          HugeIconsStroke.package,
          () => AzamanSheet.showPanel<void>(
            context,
            builder: (_, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Stock history',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(profile.businessName),
                const SizedBox(height: 16),
                WorkStockHistory(
                  tone: WorkTone.of(null),
                  workplaceId: profile.id,
                ),
              ],
            ),
          ),
        ),
      (
        'View Reviews',
        HugeIconsStroke.star,
        () => context.push(AzRoutes.businessReviews(profile.id)),
      ),
      (
        profile.category == 'HOSPITALITY'
            ? 'News and events'
            : 'News to followers',
        HugeIconsStroke.megaphone01,
        () => context.push(AzRoutes.businessNews(profile.id)),
      ),
      (
        'Your page',
        HugeIconsStroke.paintBoard,
        () => context.push(AzRoutes.businessPage(profile.id)),
      ),
      (
        'Visitors',
        HugeIconsStroke.view,
        () => context.push(AzRoutes.businessVisitors(profile.id)),
      ),
      (
        'Invoices',
        HugeIconsStroke.invoice01,
        () => context.push(AzRoutes.businessInvoices(profile.id)),
      ),
      ('Your place', HugeIconsStroke.location01, () => _openPlace(profile.id)),
      (
        'People',
        HugeIconsStroke.userGroup,
        () => context.push(AzRoutes.businessPeople(profile.id)),
      ),
      (
        'Wages',
        HugeIconsStroke.money01,
        () => context.push(AzRoutes.businessWages(profile.id)),
      ),
      (
        'Shifts',
        HugeIconsStroke.calendar03,
        () => context.push(AzRoutes.businessShifts(profile.id)),
      ),
      (
        'Payments to check',
        HugeIconsStroke.invoice01,
        () => context.push(AzRoutes.paymentsToCheck(profile.id)),
      ),
      (
        'Payment details',
        HugeIconsStroke.moneyReceive01,
        () => _openPaymentDetails(profile),
      ),
      // A restaurant's guests are let in from its bookings.
      if (!eat && profile.category != 'RETAIL' && profile.category != 'FUEL')
        (
          'Check-In',
          HugeIconsStroke.qrCode,
          () => context.push(
            '/marketplace/business/checkin?business=${Uri.encodeQueryComponent(profile.id)}',
          ),
        ),
    ];
    final priority = switch (profile.category) {
      'FUEL' => [
        'Fuel and prices',
        'Sales',
        'Customer chats',
        'People',
        'Shifts',
      ],
      'HOTEL' || 'HOSPITALITY' => [
        'Rooms',
        'Check-In',
        'Customer chats',
        'People',
        'Shifts',
      ],
      'LOGISTICS' || 'TRANSIT' => [
        'Trips',
        'Routes',
        'Vehicles',
        'Check-In',
        'Customer chats',
      ],
      'RESTAURANT' || 'FOOD_BEVERAGE' => [
        'Tables and kitchen',
        'Menu',
        'Add a dish',
        'Guest book',
        'Customer chats',
      ],
      _ => [
        'Products',
        'Add a product',
        'Stock',
        'Stock history',
        'View Reviews',
      ],
    };
    return WorkDirectory(
      guide: WorkGuideScope(
        member: ref.watch(authProvider.select((a) => a.user?.id)) ?? '',
        business: profile.id,
        name: profile.businessName,
        role: 'Owner',
        owner: true,
      ),
      key: ValueKey(profile.id),
      colors: colors,
      vertical: profile.category,
      actions: [
        for (final a in [
          ...priority.expand((name) => actions.where((a) => a.$1 == name)),
          ...actions.where((a) => !priority.contains(a.$1)),
        ])
          WorkAction(
            title: a.$1,
            icon: a.$2,
            onTap: a.$3,
            group: switch (a.$1) {
              'Sales' ||
              'Money' ||
              'Invoices' ||
              'Payments to check' ||
              'Payment details' => 'Finances',
              'People' || 'Shifts' || 'Wages' => 'Team management',
              'View Reviews' || 'Customer chats' || 'Guest book' => 'Customers',
              'News to followers' ||
              'News and events' ||
              'Your page' ||
              'Visitors' => 'Storefront',
              _ => 'Daily operations',
            },
          ),
      ],
    );
  }

  Widget _recentOrders(AzamanColors colors, BusinessProfile profile) {
    final orders = _stats?.recentOrders ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'RECENT ORDERS',
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            // Pickup and delivery: pack, hand over with the customer's code.
            if (profile.category != 'RETAIL' &&
                profile.category != 'HOSPITALITY' &&
                profile.category != 'HOTEL' &&
                profile.category != 'LOGISTICS' &&
                profile.category != 'TRANSIT' &&
                profile.category != 'FUEL')
              InkWell(
                key: const ValueKey('dashboard-store-orders'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ShopStaffOrdersScreen(
                      canWork: true,
                      workplaceId: profile.id,
                      storeName: profile.businessName,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Store orders',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        HugeIconsStroke.arrowRight01,
                        size: 18,
                        color: colors.textPrimary,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (orders.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: Text(
              _stats == null
                  ? 'Orders unavailable. Pull down to retry.'
                  : _stats!.totalOrders > 0
                  ? 'No recent orders to display.'
                  : 'No orders yet.',
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          )
        else
          ...orders
              .take(5)
              .map(
                (o) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              o.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              o.orderRef,
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        _orderCedis(o),
                        style: TextStyle(
                          color: colors.accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ],
    );
  }

  // 7-day order-revenue bar chart (Marketplace Premium Upgrade, 2026-06-21).
  //
  // Source of truth: BusinessStats.revenueByDay — the backend's
  // completed-order daily aggregation (status = COMPLETED, zero-filled,
  // one bucket per UTC day). recentOrders must never be summed here: it is
  // the five most recent orders of ANY status, so it would admit pending,
  // disputed and refunded money into a revenue report and would collapse
  // same-weekday dates into the wrong bar.
  Widget _revenueChart(AzamanColors colors) {
    final series = BusinessDashboardScreen.sevenDayRevenueSeries(_stats);
    if (series.isEmpty) return const SizedBox.shrink();
    // Each day in cedis: its real cedi takings plus its USDC takings
    // converted at the server rate. A day that needs converting with no
    // usable rate cannot be drawn honestly: the chart says so instead.
    final rate = _rate;
    final days = [
      for (final d in series)
        MerchantCedi.of(ghs: d.ghs, usdc: d.usdc, rate: rate),
    ];
    final unavailable = days.any((d) => d.unavailable);
    final approx = days.any((d) => d.approx);
    final values = [for (final d in days) d.amount ?? 0.0];
    final peak = values.fold<double>(0, (max, v) => v > max ? v : max);
    final bars = values.asMap().entries.map((entry) {
      return BarChartGroupData(
        x: entry.key,
        barRods: [
          BarChartRodData(
            toY: entry.value,
            color: colors.accent,
            width: 18,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            backDrawRodData: BackgroundBarChartRodData(
              show: true,
              toY: peak * 1.2,
              color: colors.softSurface,
            ),
          ),
        ],
      );
    }).toList();
    final maxY = (peak * 1.3).clamp(1.0, double.infinity);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '7-Day Order Revenue',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${approx ? '${MerchantCedi.approxSign} ' : ''}GH₵  ·  completed orders, last 7 days',
            style: TextStyle(color: colors.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 16),
          if (unavailable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '${MerchantCedi.dash}  ${MerchantCedi.rateUnavailable}',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            )
          else
            SizedBox(
              height: 140,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  barGroups: bars,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: maxY / 4,
                    getDrawingHorizontalLine: (_) =>
                        FlLine(color: colors.divider, strokeWidth: 1),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        getTitlesWidget: (value, meta) => Text(
                          AzMoney.amount(value, decimals: 0),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 30,
                        getTitlesWidget: (value, _) {
                          final i = value.toInt();
                          if (i < 0 || i >= series.length) {
                            return const SizedBox.shrink();
                          }
                          // Backend-rendered bucket label ('Oct 21'), not a
                          // local weekday guess: the dated series is authoritative.
                          return Text(
                            series[i].label,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 9,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => colors.textPrimary,
                      getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                        days[group.x].text,
                        TextStyle(
                          color: colors.background,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The newest few of what is sold; the page behind it has them all.
  Widget _productsManagement(
    AzamanColors colors, {
    required bool eat,
    required String id,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'MY PRODUCTS',
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: () => _openGoods(then: GoodSteps.add(businessId: id)),
              child: Text(
                '+ Add',
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_products.isEmpty && _productsFailed)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: Text(
              'Products unavailable. Pull down to retry.',
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          )
        else if (_products.isEmpty)
          // The first thing a new business needs, as one large button.
          Material(
            color: colors.card,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(40),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('first-product'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: Icon(HugeIconsStroke.add01, color: colors.textPrimary),
              title: Text(
                eat ? 'Add your first dish' : 'Add your first product',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'A picture, a name and a price are enough. Customers can find '
                'you once something is for sale.',
                style: TextStyle(color: colors.textSecondary),
              ),
              onTap: () => _openGoods(then: GoodSteps.add(businessId: id)),
            ),
          )
        else ...[
          ..._products
              .take(5)
              .map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: colors.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: colors.divider),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('dashboard-good-${p.id}'),
                      onTap: () => _openGoods(
                        then: GoodScreen(businessId: id, goodId: p.id),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  // Cedis only, exactly as the server confirmed
                                  // them. An older item without a cedi price says
                                  // so; its USDC figure is never shown.
                                  Text(
                                    p.priceGhs != null
                                        ? 'GH₵${p.priceGhs}'
                                        : 'No cedi price yet · Set a price',
                                    style: TextStyle(
                                      color: p.priceGhs != null
                                          ? colors.accent
                                          : colors.warning,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              HugeIconsStroke.arrowRight01,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              key: const ValueKey('dashboard-goods-all'),
              onPressed: _openGoods,
              child: Text(eat ? 'The whole menu' : 'All products'),
            ),
          ),
        ],
      ],
    );
  }

  /// The page of what is sold, with [then] on top of it when one thing was
  /// tapped. Whatever was changed there shows here on the way back.
  Future<void> _openGoods({Widget? then}) async {
    final id = ref.read(myBusinessProvider).profile!.id;
    if (then == null) {
      await context.push(AzRoutes.businessGoods(id));
    } else {
      await pushWithHorizontalTransition<void>(context, then);
    }
    if (mounted) unawaited(_loadDashboard());
  }

  /// The place itself, or its papers. The name, the pictures and the state of
  /// the papers may have changed when this page shows again.
  Future<void> _openPlace(String id, {bool papers = false}) async {
    if (papers) {
      await pushWithHorizontalTransition<void>(
        context,
        PapersScreen(businessId: id),
      );
    } else {
      await context.push(AzRoutes.businessPlace(id));
    }
    if (mounted) unawaited(ref.read(myBusinessProvider.notifier).load());
  }
}

class _DashboardSkeleton extends StatelessWidget {
  final AzamanColors colors;
  const _DashboardSkeleton({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          // Header skeleton
          SkeletonBlock(
            width: 200,
            height: 28,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 20),
          // Stats row skeleton
          Row(
            children: [
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 90,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 90,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 90,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Chart skeleton
          SkeletonBlock(
            width: double.infinity,
            height: 180,
            borderRadius: BorderRadius.circular(16),
          ),
          const SizedBox(height: 24),
          // List items skeleton
          ...List.generate(
            4,
            (i) => Padding(
              padding: EdgeInsets.only(bottom: i == 3 ? 0 : 12),
              child: SkeletonBlock(
                width: double.infinity,
                height: 56,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
