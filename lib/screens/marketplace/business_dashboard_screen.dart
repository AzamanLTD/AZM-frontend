// =============================================================================
// BUSINESS DASHBOARD SCREEN — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Owner-only management surface. Requires a registered business; if the user
// has none it redirects to the registration screen. Shows a 2×2 stats grid,
// the most recent orders, quick actions (add product, KYB, reviews, products),
// the owner's product list with edit/delete, and a KYB prompt banner when the
// business is not yet verified.
// =============================================================================

import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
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
import 'package:azaman/providers/worker_provider.dart';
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
    try {
      final results = await Future.wait([
        _service.getBusinessStats(),
        _service.getMyProducts(),
      ]);
      if (!mounted) return;
      setState(() {
        _stats = results[0] as BusinessStats;
        _products = (results[1] as ProductPage).products;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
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
              icon: Icon(
                Icons.storefront_outlined,
                color: colors.textSecondary,
              ),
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
                      _quickActions(colors, profile),
                      const SizedBox(height: 20),
                      _recentOrders(colors),
                      const SizedBox(height: 20),
                    ],
                    if (_stats != null) _revenueChart(colors),
                    if (_stats != null) const SizedBox(height: 20),
                    _statsGrid(colors),
                    const SizedBox(height: 20),
                    _workerTiles(colors),
                    const SizedBox(height: 20),
                    if (!eat) ...[
                      _quickActions(colors, profile),
                      const SizedBox(height: 20),
                      _recentOrders(colors),
                      const SizedBox(height: 20),
                    ],
                    KeyedSubtree(
                      key: _productsKey,
                      child: _productsManagement(colors),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _workerTiles(AzamanColors colors) {
    return Consumer(
      builder: (context, ref, _) {
        final dashAsync = ref.watch(workerDashboardProvider);
        return dashAsync.when(
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
          data: (dash) {
            if (dash?.employee == null) return const SizedBox.shrink();
            return Row(
              children: [
                Expanded(
                  child: _miniStat(
                    colors,
                    'Accrued',
                    dash!.salaryInfo?.netAccrued.toStringAsFixed(0) ?? "0",
                    Icons.savings,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _miniStat(
                    colors,
                    'EWA',
                    dash.ewaAvailable.toStringAsFixed(0),
                    Icons.bolt,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _miniStat(
                    colors,
                    'Next',
                    dash.nextShift != null
                        ? '${dash.nextShift!.startTime.difference(DateTime.now()).inHours}h'
                        : '—',
                    Icons.schedule,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _miniStat(
    AzamanColors colors,
    String label,
    String value,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.accent, size: 16),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: colors.textTertiary, fontSize: 10),
          ),
        ],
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
          Icon(Icons.shield_outlined, color: colors.warning, size: 22),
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

  Widget _statsGrid(AzamanColors colors) {
    final s = _stats;
    final rate = _rate;
    final revenue = _revenueFigure(s, rate);
    final orderCount = s == null
        ? 0
        : (s.ghsOrders + s.usdcOrders > 0
              ? s.ghsOrders + s.usdcOrders
              : s.completedOrders);
    final average = MerchantCedi.average(revenue, orderCount);
    final cards = [
      _StatData(
        'Total Orders',
        '${s?.totalOrders ?? 0}',
        Icons.shopping_bag_outlined,
        colors.accent,
      ),
      _StatData(
        'Completed',
        '${s?.completedOrders ?? 0}',
        Icons.check_circle_outline,
        colors.success,
      ),
      // Cedis only (owner rule, 7 Dec 2026). The backend sends completed
      // revenue per currency (getBusinessStats `revenue`): the cedi part is
      // real, the USDC part is converted at the server rate and marks the
      // figure ≈; with no usable rate it is a dash, never 0 or USDC.
      _StatData(
        'Revenue',
        revenue.text,
        Icons.account_balance_wallet_outlined,
        colors.success,
        note: revenue.unavailable ? MerchantCedi.rateUnavailable : null,
      ),
      _StatData(
        'Avg Order',
        average.text,
        Icons.show_chart,
        colors.warning,
        note: average.unavailable ? MerchantCedi.rateUnavailable : null,
      ),
    ];
    // Narrow screens need taller cards: at 320dp the two-column card is
    // ~138px wide, and a 1.7 ratio gives ~81px — short of the icon +
    // grouped figure + label stack (it overflowed by 15px). Ratio 1.35
    // keeps the full financial figure visible without clipping.
    final cardWidth = (MediaQuery.of(context).size.width - 32 - 12) / 2;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: cardWidth < 160 ? 1.35 : 1.7,
      children: cards.map((c) => _statCard(colors, c)).toList(),
    );
  }

  Widget _statCard(AzamanColors colors, _StatData data) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(data.icon, color: data.tint, size: 20),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // A fixed-height row: the figure scales down to fit, so a
              // long cedi figure, or the "≈" and "₵" glyphs coming from a
              // fallback font with a taller line, never grow the card. With
              // no rate the dash and "Rate unavailable" share the row.
              SizedBox(
                height: 24,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    data.note == null
                        ? data.value
                        : '${data.value}  ${data.note}',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              Text(
                data.label,
                style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickActions(AzamanColors colors, BusinessProfile profile) {
    final actions = [
      ('Add Product', Icons.add_circle_outline, () => _openProductEditor()),
      (
        'View Reviews',
        Icons.star_outline,
        // NEW-A: canonical business profile route.
        () => context.push(AzRoutes.businessProfile(profile.bizId)),
      ),
      ('Submit KYB', Icons.shield_outlined, _openKybSheet),
      (
        'My Products',
        Icons.storefront_outlined,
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
      (
        'Check-In',
        Icons.qr_code_scanner,
        () => context.push('/marketplace/business/checkin'),
      ),
      if (profile.category == 'TRANSIT' || profile.category == 'LOGISTICS')
        (
          'Today\'s trips',
          Icons.directions_bus_outlined,
          () => context.push('/marketplace/business/trips'),
        ),
    ];
    return Wrap(
      spacing: 4,
      runSpacing: 12,
      children: actions
          .map(
            (a) => SizedBox(
              width: (MediaQuery.of(context).size.width - 48) / 4.5,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AzamanHaptics.nav();
                  a.$3();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.accentSurface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(a.$2, color: colors.accent, size: 22),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        a.$1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _recentOrders(AzamanColors colors) {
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
            InkWell(
              key: const ValueKey('dashboard-store-orders'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ShopStaffOrdersScreen(canWork: true),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                      Icons.chevron_right_rounded,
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
              'No orders yet.',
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
            style: TextStyle(color: colors.textTertiary, fontSize: 11),
          ),
          const SizedBox(height: 16),
          if (unavailable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '${MerchantCedi.dash}  ${MerchantCedi.rateUnavailable}',
                style: TextStyle(color: colors.textTertiary, fontSize: 13),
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
                            color: colors.textTertiary,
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
                              color: colors.textTertiary,
                              fontSize: 9,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                        days[group.x].text,
                        TextStyle(
                          color: colors.isDark ? Colors.black : Colors.white,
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

  Widget _productsManagement(AzamanColors colors) {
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
        if (_products.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: Text(
              'No products yet. Tap “Add” to create one.',
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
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
                  IconButton(
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    onPressed: () => _openProductEditor(existing: p),
                  ),
                  IconButton(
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
            content: Text('Delete failed: $e'),
            backgroundColor: ref.read(themeProvider).colors.danger,
          ),
        );
      }
    }
  }

  Future<void> _openProductEditor({BusinessProduct? existing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ProductEditorSheet(existing: existing),
    );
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

class _StatData {
  final String label;
  final String value;
  final IconData icon;
  final Color tint;

  /// A short note under the label ("Rate unavailable"), or null.
  final String? note;
  _StatData(this.label, this.value, this.icon, this.tint, {this.note});
}

// ─────────────────────────────────────────────────────────────────────────────
// Product editor sheet (create / edit)
// ─────────────────────────────────────────────────────────────────────────────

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
          content: Text('Save failed: $e'),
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
                              image: _imageUrl != null
                                  ? DecorationImage(
                                      image: NetworkImage(_imageUrl!),
                                      fit: BoxFit.cover,
                                    )
                                  : null,
                            ),
                            alignment: Alignment.center,
                            child: _imageUrl == null
                                ? Icon(
                                    Icons.add_a_photo_outlined,
                                    color: colors.accent,
                                    size: 28,
                                  )
                                : null,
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
          content: Text('Submit failed: $e'),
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
