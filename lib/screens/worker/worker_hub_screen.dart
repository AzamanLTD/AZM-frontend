// =============================================================================
// WORKER HUB SCREEN — Entry point for the Employee Sub-Portal
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/work/work_directory.dart';
import 'package:azaman/services/business_service.dart' show StaffAccess;
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/screens/worker/portal_companion_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/photo_studio/product_photos_screen.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/screens/worker/hotel/room_inspections.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/business_goods/goods_screen.dart';
import 'package:azaman/screens/worker/floor/waiter_floor_screen.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class WorkerHubScreen extends ConsumerWidget {
  const WorkerHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AzTwoTone.of(ref.watch(themeProvider)).page;
    final dashAsync = ref.watch(workerDashboardProvider);

    return AzTwoTonePage(
      title: dashAsync.valueOrNull?.employee?.businessName ?? 'Workplace',
      doodles: DoodlePage.settings,
      body: dashAsync.when(
        loading: () => const AzLoadingRows(),
        error: (_, __) => Center(
          child: Text(
            'Unable to load dashboard',
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
        data: (dash) {
          if (dash == null || dash.employee == null) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    HugeIconsStroke.briefcase01,
                    size: 48,
                    color: colors.textTertiary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You are not an active employee',
                    style: TextStyle(color: colors.textSecondary, fontSize: 15),
                  ),
                ],
              ),
            );
          }
          return AzPullToRefresh(
            onRefresh: () async => ref.refresh(workerDashboardProvider),
            color: colors.accent,
            child: ListView(
              padding: navBandScrollPadding(
                context,
                base: const EdgeInsets.all(16),
              ),
              children: [
                WorkplaceSwitcher(colors: colors),
                _SalaryCountdownCard(dash: dash, colors: colors),
                const SizedBox(height: 16),
                if (dash.currentShift != null)
                  _ActiveShiftCard(shift: dash.currentShift!, colors: colors)
                else if (dash.nextShift != null)
                  _NextShiftCard(shift: dash.nextShift!, colors: colors),
                const SizedBox(height: 16),
                _EwaCard(dash: dash, colors: colors),
                const SizedBox(height: 16),
                WorkToolsSection(colors: colors),
                _QuickActionsGrid(colors: colors),
                const SizedBox(height: 16),
                if (dash.teamOnDuty.isNotEmpty)
                  _TeamOnDutyCard(dash: dash, colors: colors),
                if (dash.recentFeedback.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _FeedbackCard(dash: dash, colors: colors),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SalaryCountdownCard extends StatelessWidget {
  final WorkerDashboard dash;
  final dynamic colors;
  const _SalaryCountdownCard({required this.dash, required this.colors});

  @override
  Widget build(BuildContext context) {
    final salary = dash.salaryInfo;
    if (salary == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colors.accent.withValues(alpha: 0.15),
            colors.accent.withValues(alpha: 0.03),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colors.accent.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Salary Countdown',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'GH₵ ${salary.netAccrued.toStringAsFixed(2)}',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4, left: 6),
                child: Text(
                  'accrued',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (salary.monthlySalary != null)
            Text(
              'of GH₵ ${salary.monthlySalary!.toStringAsFixed(0)}/mo',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(HugeIconsStroke.calendar03, size: 14, color: colors.accent),
              const SizedBox(width: 6),
              Text(
                '${salary.daysUntilPayday} days until payday',
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NextShiftCard extends StatelessWidget {
  final Shift shift;
  final dynamic colors;
  const _NextShiftCard({required this.shift, required this.colors});

  @override
  Widget build(BuildContext context) {
    final timeStr = '${_fmtTime(shift.startTime)} - ${_fmtTime(shift.endTime)}';
    final dateStr = _fmtDate(shift.startTime);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              HugeIconsStroke.clock01,
              color: colors.accent,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Next Shift',
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
                Text(
                  dateStr,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
                if (shift.shiftLabel != null)
                  Text(
                    shift.shiftLabel!,
                    style: TextStyle(color: colors.accent, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveShiftCard extends StatelessWidget {
  final Shift shift;
  final dynamic colors;
  const _ActiveShiftCard({required this.shift, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.success.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.success.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(HugeIconsStroke.play, color: colors.success, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CLOCKED IN',
                  style: TextStyle(
                    color: colors.success,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Since ${_fmtTime(shift.startTime)}',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => AzamanHaptics.toggle(),
            child: Text(
              'Clock Out',
              style: TextStyle(
                color: colors.success,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EwaCard extends StatelessWidget {
  final WorkerDashboard dash;
  final dynamic colors;
  const _EwaCard({required this.dash, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.accentSecondary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              HugeIconsStroke.flash,
              color: colors.accentSecondary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'EWA Available',
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
                Text(
                  'GH₵ ${dash.ewaAvailable.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (dash.ewaAvailable > 0)
            TextButton(
              onPressed: () {
                AzamanHaptics.toggle();
                context.push('/worker/ewa');
              },
              child: Text(
                'Withdraw',
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickActionsGrid extends StatelessWidget {
  final dynamic colors;
  const _QuickActionsGrid({required this.colors});

  @override
  Widget build(BuildContext context) {
    final actions = [
      ('My Shifts', HugeIconsStroke.calendar03, '/worker/shifts'),
      ('Payroll', HugeIconsStroke.money01, '/worker/payroll'),
      ('Team', HugeIconsStroke.userGroup, '/worker/team'),
      ('Time Off', HugeIconsStroke.umbrella, '/worker/time-off'),
      ('Feedback', HugeIconsStroke.messageEdit01, '/worker/feedback'),
      (
        'Open Swaps',
        HugeIconsStroke.arrowDataTransferHorizontal,
        '/worker/swaps',
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 1.0,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: actions.length,
      itemBuilder: (context, i) {
        final (label, icon, route) = actions[i];
        return GestureDetector(
          onTap: () {
            AzamanHaptics.toggle();
            context.push(route);
          },
          child: Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.border, width: 1),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: colors.accent, size: 24),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The jobs this staff member can do for the business, by permission (also the
/// Work tab of Work mode). Only
/// jobs with a screen in the app appear (check-in and boarding, a hotel's
/// front desk and a housekeeper's rooms, and product photos, today); the
/// rest are in the business portal.
List<WorkAction> workShortcuts(
  BuildContext context,
  StaffAccess access, {
  required bool hideFloor,
  required bool hideRooms,
  required bool hideDesk,
  bool standalone = false,
}) {
  final category = access.business.category.toUpperCase();
  final ride = const {'TRANSIT', 'LOGISTICS'}.contains(category);
  final goods = const {
    'FOOD_BEVERAGE',
    'RESTAURANT',
    'RETAIL',
  }.contains(category);
  final stay = const {'HOTEL', 'HOSPITALITY'}.contains(category);
  return [
    if ((standalone || ride) && access.canRunTrips)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-crew-trips'),
        icon: HugeIconsStroke.bus01,
        title: 'Today\'s trips',
        body:
            'Passenger lists, boarding by scan, and departed, delayed or arrived for every passenger. Works without a signal.',
        onTap: () => context.push('/marketplace/business/trips'),
      ),
    if ((standalone || stay) && access.canRunFrontDesk && !hideDesk)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-front-desk'),
        icon: HugeIconsStroke.hotelBell,
        title: 'Front desk',
        body: 'Arrivals and departures, check-in by ID, room moves',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const FrontDeskScreen()),
        ),
      ),
    if (access.canInspectRooms)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-inspections'),
        icon: HugeIconsStroke.checkmarkCircle02,
        title: 'Room inspections',
        body: 'Review finished work and send back anything missed',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RoomInspections(businessId: access.business.id),
          ),
        ),
      ),
    if ((standalone || stay) && access.canKeepRooms && !hideRooms)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-my-rooms'),
        icon: HugeIconsStroke.bed,
        title: 'My rooms',
        body: 'Your rooms today, tasks to take, and room problems',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const MyRoomsScreen())),
      ),
    if ((standalone || goods && category != 'RETAIL') &&
        access.canWaitTables &&
        !hideFloor)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-floor'),
        icon: HugeIconsStroke.diningTable,
        title: 'Floor',
        body: 'Your tables: confirm dishes to the kitchen, serve what is ready',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                WaiterFloorScreen(businessName: access.business.businessName),
          ),
        ),
      ),
    if ((standalone || ride || stay) && access.canCheckIn)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-checkin'),
        icon: HugeIconsStroke.qrCodeScan,
        title: stay
            ? 'Guest check-in'
            : ride
            ? 'Board passengers'
            : 'Check in / Board',
        body: stay
            ? 'Scan a guest code or find a guest by AZM-ID'
            : ride
            ? 'Scan a passenger code or find a passenger by AZM-ID'
            : 'Scan a guest or passenger code, or find them by AZM-ID',
        onTap: () => context.push(
          '/marketplace/business/checkin?business=${Uri.encodeQueryComponent(access.business.id)}',
        ),
      ),
    if (category == 'RETAIL' && access.can('retail.manage'))
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-product-sizes'),
        icon: HugeIconsStroke.ruler,
        title: 'Product sizes',
        body: 'Choose a product, then open Sizes and extras',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => GoodsScreen(businessId: access.business.id),
          ),
        ),
      ),
    if ((standalone || goods) && access.canShootProducts)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-product-photos'),
        icon: HugeIconsStroke.cameraAdd01,
        title: 'Product photos',
        body: 'Take a product\'s picture, cut out the background and upload it',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ProductPhotosScreen(workplaceId: access.business.id),
          ),
        ),
      ),
    if ((standalone || goods) && access.canSeeOrders)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-store-orders'),
        icon: HugeIconsStroke.package,
        title: standalone ? 'Store orders' : 'Order handover',
        body: access.canWorkOrders
            ? 'Pack orders and hand them over with the customer’s code'
            : 'See the orders being packed and collected',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ShopStaffOrdersScreen(
              canWork: access.canWorkOrders,
              workplaceId: access.business.id,
              storeName: access.business.businessName,
            ),
          ),
        ),
      ),
    if (access.canPairWithPortal)
      WorkAction(
        group: 'Shift tools',
        tileKey: const ValueKey('work-pair-portal'),
        icon: HugeIconsStroke.smartPhone01,
        title: 'Pair with the portal',
        body: 'Use this phone as the portal\'s scanner for your shift',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const PortalCompanionScreen(),
          ),
        ),
      ),
  ];
}

class WorkToolsSection extends ConsumerWidget {
  final dynamic colors;
  final bool hideRooms;
  final bool hideFloor;
  final bool hideDesk;
  const WorkToolsSection({
    super.key,
    required this.colors,
    this.hideRooms = false,
    this.hideFloor = false,
    this.hideDesk = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(staffAccessProvider).asData?.value;
    if (access == null ||
        !access.hasWorkShortcuts(
          hideRooms: hideRooms,
          hideFloor: hideFloor,
          hideDesk: hideDesk,
        )) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hideFloor && !hideDesk) ...[
            Text(
              'Work at ${access.business.businessName}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
          ],
          // One gap between tiles, however many of the jobs are theirs.
          ...workShortcuts(
                context,
                access,
                hideFloor: hideFloor,
                hideDesk: hideDesk,
                hideRooms: hideRooms,
                standalone: true,
              )
              .map(
                (a) => _WorkTile(
                  tileKey: a.tileKey!,
                  colors: colors,
                  icon: a.icon,
                  title: a.title,
                  body: a.body!,
                  onTap: a.onTap,
                ),
              )
              .expand((tile) => [const SizedBox(height: 10), tile])
              .skip(1),
        ],
      ),
    );
  }
}

class _WorkTile extends StatelessWidget {
  const _WorkTile({
    required this.tileKey,
    required this.colors,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final Key tileKey;
  final dynamic colors;
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        AzamanHaptics.toggle();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border, width: 1),
        ),
        child: Row(
          children: [
            Icon(icon, color: colors.accent, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    body,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(HugeIconsStroke.arrowRight01, color: colors.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _TeamOnDutyCard extends StatelessWidget {
  final WorkerDashboard dash;
  final dynamic colors;
  const _TeamOnDutyCard({required this.dash, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.success,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'On Duty Now',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...dash.teamOnDuty.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        m.name.isNotEmpty ? m.name[0].toUpperCase() : '?',
                        style: TextStyle(
                          color: colors.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    m.name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Spacer(),
                  if (m.shiftLabel != null)
                    Text(
                      m.shiftLabel!,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackCard extends StatelessWidget {
  final WorkerDashboard dash;
  final dynamic colors;
  const _FeedbackCard({required this.dash, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Feedback',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ...dash.recentFeedback.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Row(
                    children: List.generate(
                      5,
                      (i) => Icon(
                        i < f.rating
                            ? HugeIconsSolid.star
                            : HugeIconsStroke.star,
                        size: 14,
                        color: Colors.amber,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    f.giverName ?? 'Anonymous',
                    maxLines: 1,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: f.comment == null
                        ? const SizedBox.shrink()
                        : Text(
                            f.comment!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textTertiary,
                              fontSize: 11,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _fmtTime(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
String _fmtDate(DateTime dt) {
  const months = [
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
  return '${months[dt.month - 1]} ${dt.day}';
}
