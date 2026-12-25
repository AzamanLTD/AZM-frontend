import 'order_comparison.dart';
import 'owner_routes.dart';

import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/work/ride/ride_live_section.dart' show RideFleetView;
import 'package:azaman/work/ride/ride_live_data.dart';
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
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/merchant_cedi.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/work/stay/stay_confirm.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:azaman/screens/marketplace/ride_crew_screen.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/photo_studio/photo_studio.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';

// KYB document types (Section 13).
const _kKybTypes = <String, String>{
  'BUSINESS_REGISTRATION_CERT': 'Business Registration Certificate',
  'DIRECTOR_ID_FRONT': 'Director ID (Front)',
  'DIRECTOR_ID_BACK': 'Director ID (Back)',
  'TAX_IDENTIFICATION': 'Tax Identification',
  'PROOF_OF_ADDRESS': 'Proof of Address',
  'SELFIE_WITH_ID': 'Selfie with ID',
  'OTHER': 'Other',
};

final ownerDeskProvider = FutureProvider.autoDispose
    .family<FrontDeskDay, String>(
      (ref, id) => HotelStaffService(
        ref.watch(apiClientProvider),
        workplaceId: id,
      ).frontDesk(DateUtils.dateOnly(DateTime.now())),
    );

class BusinessDashboardScreen extends ConsumerStatefulWidget {
  /// Test seam: defaults to the real service; tests inject a subclass
  /// returning DTO-shaped fixtures. Production call sites are unchanged.
  final BusinessService? service;
  const BusinessDashboardScreen({super.key, this.service});

  @override
  ConsumerState<BusinessDashboardScreen> createState() =>
      _BusinessDashboardScreenState();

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

class _BusinessDashboardScreenState
    extends ConsumerState<BusinessDashboardScreen> {
  late final _service = widget.service ?? BusinessService();
  final _productsKey = GlobalKey();
  BusinessStats? _stats;
  List<BusinessProduct> _products = const [];
  bool _loading = true;
  bool _productsFailed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!ref.read(myBusinessProvider).hasLoaded) {
        await ref.read(myBusinessProvider.notifier).load();
      }
      _loadDashboard();
    });
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    final request = ++_request;
    final profile = ref.read(myBusinessProvider).profile;
    if (profile?.category == 'HOSPITALITY' || profile?.category == 'HOTEL') {
      ref.invalidate(ownerDeskProvider(profile!.id));
    }
    if (profile != null) ref.invalidate(shopPaymentCountsProvider(profile.id));
    BusinessStats? stats;
    ProductPage? page;
    await Future.wait<void>([
      _service.getBusinessStats().then<void>((value) {
        stats = value;
      }, onError: (Object _) {}),
      _service.getMyProducts().then<void>((value) {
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

    // Redirect to register if no business once loaded.
    if (myBiz.hasLoaded && myBiz.profile == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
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
                      KeyedSubtree(
                        key: _productsKey,
                        child: _productsManagement(colors, eat: eat),
                      ),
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
              desk.hasError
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
                  builder: (_) => ProviderScope(
                    overrides: [
                      stayConfirmServiceProvider.overrideWith(
                        (ref) => StayConfirmService(
                          ref.watch(apiClientProvider),
                          workplaceId: id,
                        ),
                      ),
                      hotelStaffServiceProvider.overrideWith(
                        (ref) => HotelStaffService(
                          ref.watch(apiClientProvider),
                          workplaceId: id,
                        ),
                      ),
                    ],
                    child: const FrontDeskScreen(),
                  ),
                ),
              );
              if (mounted) ref.invalidate(ownerDeskProvider(id));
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
                  'Get verified',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Submit KYB documents to earn the verified badge.',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _openKybSheet,
            child: Text(
              'Submit',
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
    final actions = [
      if (profile.category == 'LOGISTICS' || profile.category == 'TRANSIT')
        (
          'Routes',
          HugeIconsStroke.location05,
          () => showOwnerRoutes(context, profile.id),
        ),
      if (profile.category == 'LOGISTICS' || profile.category == 'TRANSIT')
        (
          'Fleet',
          HugeIconsStroke.wrench01,
          () => AzamanSheet.showPanel<void>(
            context,
            builder: (_, scroll) => ProviderScope(
              overrides: [
                rideLiveServiceProvider.overrideWith(
                  (ref) => RideLiveService(
                    ref.watch(apiClientProvider),
                    workplaceId: profile.id,
                  ),
                ),
                rideFleetProvider.overrideWith(
                  (ref) => ref.watch(rideLiveServiceProvider).fleet(),
                ),
              ],
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Fleet \u00b7 ${profile.businessName}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const RideFleetView(mayMaintain: true),
                ],
              ),
            ),
          ),
        ),
      if (!serviceDesk)
        (
          'My Products',
          HugeIconsStroke.store01,
          () {
            final target = _productsKey.currentContext;
            if (target != null) {
              Scrollable.ensureVisible(
                target,
                duration: serviceDuration(azTierOf(context, ref)),
                curve: Curves.easeOutCubic,
              );
            }
          },
        ),
      if (!serviceDesk)
        ('Add Product', HugeIconsStroke.add01, () => _openProductEditor()),
      (
        'People',
        HugeIconsStroke.userGroup,
        () => context.push(AzRoutes.businessPeople(profile.id)),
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
      (
        'View Reviews',
        HugeIconsStroke.star,
        // NEW-A: canonical business profile route.
        () => context.push(AzRoutes.businessProfile(profile.bizId)),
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
      if (!profile.isKybVerified)
        ('Submit KYB', HugeIconsStroke.shield01, _openKybSheet),
      if (profile.category != 'RETAIL' && profile.category != 'FUEL')
        (
          'Check-In',
          HugeIconsStroke.qrCode,
          () => context.push('/marketplace/business/checkin'),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final width =
            box.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(14) > 19
            ? box.maxWidth
            : (box.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final a in actions)
              SizedBox(
                width: actions.length.isOdd && a == actions.last
                    ? box.maxWidth
                    : width,
                child: Material(
                  color: colors.accentSurface,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      AzamanHaptics.nav();
                      a.$3();
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(a.$2, size: 20, color: colors.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                a.$1,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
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
          ],
        );
      },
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

  Widget _productsManagement(AzamanColors colors, {required bool eat}) {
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
              onTap: () => _openProductEditor(),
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
              onTap: () => _openProductEditor(),
            ),
          )
        else
          ..._products.map(
            (p) => Container(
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
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        // The owner prices in cedis (owner rule, 7 Dec
                        // 2026): priceGhs is the server-confirmed cedi
                        // price, an exact 2dp string shown verbatim. A USDC
                        // figure the server may still hold for an older
                        // item is never shown. With no cedi price yet the
                        // row says so and offers to set one.
                        if (p.priceGhs != null)
                          Text(
                            'GH₵${p.priceGhs}',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        else
                          GestureDetector(
                            key: ValueKey('product-${p.id}-set-cedi-price'),
                            onTap: () => _openProductEditor(existing: p),
                            child: Text(
                              'No cedi price yet · Set a price',
                              style: TextStyle(
                                color: colors.warning,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (ref.watch(storySellerProvider) case final seller?)
                    IconButton(
                      key: ValueKey('product-${p.id}-to-story'),
                      tooltip: 'Sell ${p.name} from a story',
                      icon: Icon(
                        HugeIconsStroke.megaphone01,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => StoreStoryScreen(
                            business: seller,
                            items: [storySaleProduct(p)],
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Edit ${p.name}',
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    onPressed: () => _openProductEditor(existing: p),
                  ),
                  IconButton(
                    tooltip: 'Delete ${p.name}',
                    icon: Icon(
                      Icons.delete_forever_outlined,
                      size: 18,
                      color: colors.danger,
                    ),
                    onPressed: () => _deleteProduct(p),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _deleteProduct(BusinessProduct p) async {
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Delete Product',
      message: 'Remove "${p.name}" from your catalogue?',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (ok != true) return;
    try {
      await _service.deleteProduct(p.id);
      if (mounted) {
        setState(
          () => _products = _products.where((x) => x.id != p.id).toList(),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Not deleted. ${plainError(e)}'),
            backgroundColor: ref.read(themeProvider).colors.danger,
          ),
        );
      }
    }
  }

  Future<void> _openProductEditor({BusinessProduct? existing}) async {
    final saved = await showProductEditor(context, existing: existing);
    if (saved == true) _loadDashboard();
  }

  Future<void> _openKybSheet() async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KybSubmitSheet(),
    );
    if (submitted == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('KYB documents submitted for review.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Product editor sheet (create / edit)
// ─────────────────────────────────────────────────────────────────────────────

/// Adds a product to the signed-in owner's business, or changes [existing].
/// True once the server has it.
Future<bool?> showProductEditor(
  BuildContext context, {
  BusinessProduct? existing,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _ProductEditorSheet(existing: existing),
);

class _ProductEditorSheet extends ConsumerStatefulWidget {
  final BusinessProduct? existing;
  const _ProductEditorSheet({this.existing});

  @override
  ConsumerState<_ProductEditorSheet> createState() =>
      _ProductEditorSheetState();
}

class _ProductEditorSheetState extends ConsumerState<_ProductEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _deliveryCtrl;
  String? _imageUrl;
  // Set when the picture was made in the Photo Studio this time: its cut-out
  // and the record of the edit, saved beside the picture.
  Map<String, dynamic>? _media;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    // Cedis only: the confirmed cedi price, or empty when there is none yet.
    _priceCtrl = TextEditingController(text: e?.priceGhs ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _deliveryCtrl = TextEditingController(text: e?.estimatedDelivery ?? '');
    _imageUrl = e?.primaryImage;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _descCtrl.dispose();
    _deliveryCtrl.dispose();
    super.dispose();
  }

  /// Camera or gallery, then the Photo Studio. The studio uploads the
  /// finished picture itself and only closes once that worked.
  Future<void> _pickImage() async {
    final photo = await openProductPhotoStudio(
      context,
      accent: ref.read(themeProvider).colors.accent,
    );
    if (photo == null || !mounted) return;
    setState(() {
      _imageUrl = photo.imageUrl;
      _media = photo.media;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    // The owner's price is in cedis: priceGhs, an exact 2dp string, which
    // the server saves as the owner's confirmed price in the same write.
    // No USDC figure is sent. An unchanged price is not sent again.
    final data = <String, dynamic>{
      'name': _nameCtrl.text.trim(),
      ...ownerCediPriceField(_priceCtrl.text, widget.existing?.priceGhs),
      if (_descCtrl.text.trim().isNotEmpty)
        'description': _descCtrl.text.trim(),
      if (_deliveryCtrl.text.trim().isNotEmpty)
        'estimatedDelivery': _deliveryCtrl.text.trim(),
      // The new picture goes first; the product's other pictures are kept.
      if (_imageUrl != null)
        'imageUrls': [
          _imageUrl,
          ...?widget.existing?.imageUrls.where((u) => u != _imageUrl),
        ].take(10).toList(),
      if (_media != null) 'media': _media,
    };
    try {
      final svc = BusinessService();
      if (widget.existing != null) {
        await svc.updateProduct(widget.existing!.id, data);
      } else {
        await svc.createProduct(data);
      }
      if (!mounted) return;
      AzamanHaptics.commit();
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Not saved. ${plainError(e)}'),
          backgroundColor: ref.read(themeProvider).colors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.divider,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.existing == null ? 'Add Product' : 'Edit Product',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Semantics(
                    button: true,
                    label: _imageUrl == null
                        ? 'Add a product photo'
                        : 'Change the product photo',
                    child: GestureDetector(
                      key: const ValueKey('product-editor-photo'),
                      onTap: _saving ? null : _pickImage,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: colors.border),
                            ),
                            alignment: Alignment.center,
                            child: _imageUrl == null
                                ? Icon(
                                    Icons.add_a_photo_outlined,
                                    color: colors.accent,
                                    size: 28,
                                  )
                                : AzamanNetworkImage(
                                    imageUrl: _imageUrl,
                                    width: 102,
                                    height: 102,
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _imageUrl == null ? 'Add a photo' : 'Change photo',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.existing != null &&
                    widget.existing!.priceGhs == null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('product-editor-no-cedi-price'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'No cedi price yet. Give this item its price in GH₵ '
                      'to sell it at the till and to customers paying in '
                      'cedis.',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  style: TextStyle(color: colors.textPrimary),
                  decoration: _dec(colors, 'Product name'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  style: TextStyle(color: colors.textPrimary),
                  decoration: _dec(colors, 'Price (GH₵)'),
                  validator: (v) => ownerCediPriceText(v ?? '') == null
                      ? 'Enter the price in cedis, above 0'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 3,
                  style: TextStyle(color: colors.textPrimary),
                  decoration: _dec(colors, 'Description (optional)'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _deliveryCtrl,
                  style: TextStyle(color: colors.textPrimary),
                  decoration: _dec(colors, 'Estimated delivery (optional)'),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.isDark
                          ? Colors.black
                          : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            widget.existing == null
                                ? 'Create Product'
                                : 'Save Changes',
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

  InputDecoration _dec(AzamanColors colors, String label) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: colors.textTertiary, fontSize: 14),
    filled: true,
    fillColor: colors.card,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );
}

/// The owner's cedi price as the server takes it: an exact 2dp string
/// ("25" → "25.00", "25.5" → "25.50"), or null when [input] is not an
/// amount above zero with at most two decimals. Never a binary fraction.
String? ownerCediPriceText(String input) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(input.trim());
  if (m == null) return null;
  final whole = int.tryParse(m.group(1)!);
  if (whole == null) return null;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  if (whole == 0 && frac == '00') return null;
  return '$whole.$frac';
}

/// The `priceGhs` entry of a product write: present when the typed price is
/// new or differs from [current] (each one sent is a new confirmed price on
/// the server), empty otherwise. Never a USDC figure.
@visibleForTesting
Map<String, dynamic> ownerCediPriceField(String input, String? current) {
  final text = ownerCediPriceText(input);
  if (text == null || text == current) return const {};
  return {'priceGhs': text};
}

// ─────────────────────────────────────────────────────────────────────────────
// KYB submission sheet
// ─────────────────────────────────────────────────────────────────────────────

class _KybSubmitSheet extends ConsumerStatefulWidget {
  const _KybSubmitSheet();

  @override
  ConsumerState<_KybSubmitSheet> createState() => _KybSubmitSheetState();
}

class _KybSubmitSheetState extends ConsumerState<_KybSubmitSheet> {
  final _service = BusinessService();
  final Map<String, String> _uploaded = {}; // documentType -> url
  String? _uploadingType;
  bool _submitting = false;

  Future<void> _pick(String type) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() => _uploadingType = type);
    try {
      final url = await BusinessService().uploadBusinessImage(
        File(picked.path),
        folder: 'kyb',
      );
      if (mounted) {
        setState(() {
          _uploaded[type] = url;
          _uploadingType = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _uploadingType = null);
    }
  }

  Future<void> _submit() async {
    if (_uploaded.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final docs = _uploaded.entries
          .map((e) => {'documentType': e.key, 'documentUrl': e.value})
          .toList();
      await _service.submitKybDocuments(docs);
      if (!mounted) return;
      AzamanHaptics.commit();
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Not sent. ${plainError(e)}'),
          backgroundColor: ref.read(themeProvider).colors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Submit KYB Documents',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Upload at least one document. Add more for faster review.',
              style: TextStyle(color: colors.textTertiary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            ..._kKybTypes.entries.map((e) {
              final done = _uploaded.containsKey(e.key);
              final busy = _uploadingType == e.key;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GestureDetector(
                  onTap: busy ? null : () => _pick(e.key),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: done
                            ? colors.success.withValues(alpha: 0.5)
                            : colors.divider,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          done
                              ? Icons.check_circle_outline
                              : Icons.insert_drive_file_outlined,
                          color: done ? colors.success : colors.textTertiary,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            e.value,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (busy)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Text(
                            done ? 'Replace' : 'Upload',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _submitting || _uploaded.isEmpty ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.isDark ? Colors.black : Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text('Submit ${_uploaded.length} document(s)'),
              ),
            ),
          ],
        ),
      ),
    );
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
