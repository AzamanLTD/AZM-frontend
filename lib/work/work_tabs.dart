// =============================================================================
// WORK TABS — Today, the role's Work tab, Team, Me, and My Business
//
// Every figure that the server does not send reads "—". Nothing is zero
// because it is unknown, and nothing shows done before the server confirms.
// Money is cedi only (GH₵); staff never see USDC.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/config.dart';
import 'team_chat.dart';
import 'work_directory.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/services/business_service.dart' show StaffAccess;
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/worker/portal_companion_screen.dart';
import 'package:azaman/screens/worker/worker_hub_screen.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/work/eat/work_eat_tab.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/work/shop/delivery_settings.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/work/fuel/work_fuel_tab.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/work/ride/work_ride_tab.dart';
import 'package:azaman/work/ride/my_journeys.dart';
import 'package:azaman/work/ride/ride_live_section.dart'
    show rideStationProvider;
import 'package:azaman/work/stay/work_stay_tab.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_squircle.dart';

class _Page extends StatelessWidget {
  const _Page({
    required this.bottomInset,
    required this.children,
    this.onRefresh,
  });
  final double bottomInset;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 20, 16, bottomInset),
      children: children,
    );
    if (onRefresh == null) return list;
    return RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.colors});
  final String title;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      title.toUpperCase(),
      style: TextStyle(
        color: colors.textTertiary,
        fontSize: 11.5,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.colors,
    required this.tone,
    required this.icon,
    required this.title,
    this.body,
    required this.onTap,
    this.tileKey,
  });

  final AzamanColors colors;
  final WorkTone tone;
  final IconData icon;
  final String title;
  final String? body;
  final VoidCallback onTap;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.border),
        ),
        child: InkWell(
          key: tileKey,
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            AzamanHaptics.toggle();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: ShapeDecoration(
                      color: tone.seed.withValues(alpha: 0.12),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    child: Icon(icon, size: 20, color: tone.seed),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (body != null)
                          Text(
                            body!,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                              height: 1.25,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 18,
                    color: colors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The way to what customers paid this shop directly, for those the server
/// lets answer it.
WorkAction? _paymentsAction(BuildContext context, WidgetRef ref) {
  final shop = ref.watch(staffAccessProvider).asData?.value?.business.id;
  final counts = shop == null
      ? null
      : ref.watch(shopPaymentCountsProvider(shop)).valueOrNull;
  if (counts == null) return null;
  return WorkAction(
    group: 'Money',

    tileKey: const ValueKey('work-payments-to-check'),
    icon: HugeIconsStroke.invoice01,
    title: counts.all == 0 ? 'Payments to check' : counts.title,
    body: counts.words,
    onTap: () => context.push(AzRoutes.paymentsToCheck(shop!)),
  );
}

/// The way to the people of this business, for those who may see them.
WorkAction? _peopleAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('employees.view')) {
    return null;
  }
  return WorkAction(
    group: 'Team management',

    tileKey: const ValueKey('work-people'),
    icon: HugeIconsStroke.userGroup,
    title: 'People',
    body: 'Who works here and what they can do',
    onTap: () => context.push(AzRoutes.businessPeople(access.business.id)),
  );
}

/// The way to what customers wrote, for those who may answer.
WorkAction? _chatsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('customers.messages')) {
    return null;
  }
  return WorkAction(
    group: 'Customers',

    tileKey: const ValueKey('work-chats'),
    icon: HugeIconsStroke.message01,
    title: 'Customer chats',
    body: 'Read what customers write and answer',
    onTap: () => context.push(AzRoutes.businessChats(access.business.id)),
  );
}

/// The way to what came in, for those who may see the money.
WorkAction? _salesAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('finance.view')) {
    return null;
  }
  return WorkAction(
    group: 'Money',

    tileKey: const ValueKey('work-sales'),
    icon: HugeIconsStroke.chartHistogram,
    title: 'Sales',
    body: 'What came in, beside last week',
    onTap: () => context.push(AzRoutes.businessSales(access.business.id)),
  );
}

WorkAction? _moneyAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('finance.view')) return null;
  return WorkAction(
    group: 'Money',
    tileKey: const ValueKey('work-money'),
    icon: HugeIconsStroke.wallet01,
    title: 'Income and expenses',
    body: access.can('finance.ledger.manage')
        ? 'Check the month or record an expense'
        : 'View the monthly breakdown',
    onTap: () => context.push(AzRoutes.businessMoney(access.business.id)),
  );
}

WorkAction? _fuelAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['FUEL']) ||
      !access.can(kFuelBoardRight)) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',
    tileKey: const ValueKey('work-fuel-board'),
    icon: HugeIconsStroke.fuelStation,
    title: 'Fuel and prices',
    body: 'Update station prices and availability',
    onTap: () => context.push(AzRoutes.businessFuel(access.business.id)),
  );
}

/// The way to what people owe, for those who look after the invoices.
WorkAction? _invoicesAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !(access.can('invoices.view') || access.can('invoices.manage'))) {
    return null;
  }
  return WorkAction(
    group: 'Money',

    tileKey: const ValueKey('work-invoices'),
    icon: HugeIconsStroke.invoice01,
    title: 'Invoices',
    body: 'Who still has to pay, and by when',
    onTap: () => context.push(AzRoutes.businessInvoices(access.business.id)),
  );
}

/// The way to what runs low and what is on its way, for a shop's own people.
WorkAction? _stockAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['RETAIL']) ||
      !access.can('retail.manage')) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-stock'),
    icon: HugeIconsStroke.deliveryTruck01,
    title: 'Stock management',
    body: 'What runs low, what is on its way, counting',
    onTap: () => context.push(AzRoutes.businessStock(access.business.id)),
  );
}

/// The way to everybody's shifts, for those who plan them. Whoever only works
/// them has their own above.
WorkAction? _shiftsAction(BuildContext context, WidgetRef ref) {
  const plans = [
    'shifts.create',
    'shifts.publish',
    'shifts.update',
    'shifts.approve_swap',
  ];

  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('shifts.view') || !plans.any(access.can)) {
    return null;
  }
  return WorkAction(
    group: 'Team management',

    tileKey: const ValueKey('work-shifts'),
    icon: HugeIconsStroke.calendar03,
    title: 'Shifts',
    body: 'Who works when',
    onTap: () => context.push(AzRoutes.businessShifts(access.business.id)),
  );
}

/// Whether the place somebody works at is one of [kinds]. A right alone does
/// not say so: whoever holds every right holds those of other trades too.
bool _isA(StaffAccess access, List<String> kinds) =>
    kinds.contains(access.business.category);

/// The way to the vehicles, for those who look after them.
WorkAction? _vehiclesAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['LOGISTICS', 'TRANSIT']) ||
      !access.can('transit.fleet.view')) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-vehicles'),
    icon: HugeIconsStroke.bus01,
    title: 'Vehicles',
    body: access.can('transit.fleet.manage')
        ? 'Details, papers, on or off the road'
        : 'View vehicles and their papers',
    onTap: () => context.push(AzRoutes.businessVehicles(access.business.id)),
  );
}

/// The way to the trips of the day, for those who plan, sell or drive.
WorkAction? _tripsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['LOGISTICS', 'TRANSIT']) ||
      !access.canAny(const ['transit.trips.view', 'transit.trips.manage'])) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-trips'),
    icon: HugeIconsStroke.route01,
    title: 'Trip planning',
    body: 'Every day’s trips, seats, crew and parcels',
    onTap: () => context.push(AzRoutes.businessTrips(access.business.id)),
  );
}

/// The way to the rooms and their prices, for those who look after them.
WorkAction? _roomsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['HOSPITALITY', 'HOTEL']) ||
      !access.canAny(const [
        'hotel.rooms.view',
        'hotel.front_desk.manage',
        'hotel.rates.manage',
      ])) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-rooms'),
    icon: HugeIconsStroke.bed,
    title: 'Rooms and prices',
    body: access.can('hotel.rooms.manage') || access.can('hotel.rates.manage')
        ? 'Pictures, prices, closed days'
        : 'View rooms, prices and closed days',
    onTap: () => context.push(AzRoutes.businessRooms(access.business.id)),
  );
}

/// The way to what is sold, for those who look after the products or the menu.
WorkAction? _goodsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null) return null;
  final menu = _isA(access, const ['FOOD_BEVERAGE', 'RESTAURANT']);
  if (!(menu
      ? access.can('restaurant.menu.manage')
      : _isA(access, const ['RETAIL']) && access.can('retail.manage'))) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-goods'),
    icon: menu ? HugeIconsStroke.restaurant01 : HugeIconsStroke.package,
    title: menu ? 'Menu' : 'Products',
    body: 'Prices, pictures, sold out',
    onTap: () => context.push(AzRoutes.businessGoods(access.business.id)),
  );
}

/// The way to the orders customers sent, for those who may see them.
WorkAction? _ordersAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !access.canSeeOrders ||
      !_isA(access, const ['RETAIL', 'FOOD_BEVERAGE', 'RESTAURANT'])) {
    return null;
  }
  return WorkAction(
    group: 'Daily operations',

    tileKey: const ValueKey('work-orders'),
    icon: HugeIconsStroke.shoppingBag01,
    title: 'Store orders',
    body: access.canWorkOrders
        ? 'Manage orders and customer replies'
        : 'Review incoming orders',
    onTap: () => context.push(AzRoutes.businessOrders(access.business.id)),
  );
}

/// The way to what customers said, for those who read or answer it.
WorkAction? _reviewsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !(access.can('reviews.view') ||
          access.can('reviews.respond') ||
          access.can('marketing.view'))) {
    return null;
  }
  return WorkAction(
    group: 'Customers',

    tileKey: const ValueKey('work-reviews'),
    icon: HugeIconsStroke.star,
    title: 'Reviews',
    body: 'Read what customers said and answer',
    onTap: () => context.push(AzRoutes.businessReviews(access.business.id)),
  );
}

/// The way to the news for followers.
WorkAction? _newsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null) return null;
  final events =
      access.business.category == 'HOSPITALITY' &&
      access.can('marketing.publish');
  if (!events &&
      !access.canAny(const ['followers.broadcast', 'marketing.view'])) {
    return null;
  }
  return WorkAction(
    group: 'Storefront',

    tileKey: const ValueKey('work-news'),
    icon: HugeIconsStroke.megaphone01,
    title: events ? 'News and events' : 'News to followers',
    body: events
        ? 'Schedule an event at your hotel'
        : 'Share updates with followers',
    onTap: () => context.push(AzRoutes.businessNews(access.business.id)),
  );
}

/// The way to how the business's own page looks to customers.
WorkAction? _pageAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('storefront.manage')) {
    return null;
  }
  return WorkAction(
    group: 'Storefront',

    tileKey: const ValueKey('work-page'),
    icon: HugeIconsStroke.paintBoard,
    title: 'Your page',
    body: 'Choose how customers see the business',
    onTap: () => context.push(AzRoutes.businessPage(access.business.id)),
  );
}

/// The way to the month's wages, for those who may read them.
WorkAction? _wagesAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('payroll.view')) {
    return null;
  }
  return WorkAction(
    group: 'Team management',

    tileKey: const ValueKey('work-wages'),
    icon: HugeIconsStroke.money01,
    title: 'Wages',
    body: 'What each person earned, and who is paid',
    onTap: () => context.push(AzRoutes.businessWages(access.business.id)),
  );
}

/// The way to a restaurant's guests, for those who look after its tables.
WorkAction? _guestsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null ||
      !_isA(access, const ['FOOD_BEVERAGE', 'RESTAURANT']) ||
      !access.can('restaurant.dinein.manage')) {
    return null;
  }
  return WorkAction(
    group: 'Customers',

    tileKey: const ValueKey('work-guests'),
    icon: HugeIconsStroke.userMultiple,
    title: 'Guest book',
    body: 'Find somebody who has eaten here',
    onTap: () => context.push(AzRoutes.businessGuests(access.business.id)),
  );
}

/// The way to how many saw the page, for those who look after it.
WorkAction? _visitorsAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  if (access == null || !access.can('storefront.manage')) {
    return null;
  }
  return WorkAction(
    group: 'Workplace',

    tileKey: const ValueKey('work-visitors'),
    icon: HugeIconsStroke.view,
    title: 'Visitors',
    body: 'Who opened your page, and what they did',
    onTap: () => context.push(AzRoutes.businessVisitors(access.business.id)),
  );
}

/// The way to the place itself: hours, branches, tables, pictures.
WorkAction? _placeAction(BuildContext context, WidgetRef ref) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  final serves =
      access != null && _isA(access, const ['FOOD_BEVERAGE', 'RESTAURANT']);
  if (access == null ||
      !(access.can('settings.manage') ||
          access.can('locations.manage') ||
          (serves && access.can('restaurant.tables.manage')))) {
    return null;
  }
  return WorkAction(
    group: 'Workplace',

    tileKey: const ValueKey('work-place'),
    icon: HugeIconsStroke.store01,
    title: 'The place',
    body: serves
        ? 'Hours, tables, open or closed'
        : 'Hours, where it is, open or closed',
    onTap: () => context.push(AzRoutes.businessPlace(access.business.id)),
  );
}

String _dayLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  const days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  return days[t.weekday - 1];
}

String _initials(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty) return '?';
  final parts = n.split(RegExp(r'\s+'));
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

Future<void> _refresh(WidgetRef ref) async {
  ref.invalidate(staffAccessProvider);
  ref.invalidate(workerDashboardProvider);
  ref.invalidate(myShiftsProvider);
  ref.invalidate(workScheduleProvider);
  ref.invalidate(workTodayProvider);
  ref.invalidate(myWorkplacesProvider);
}

// ── Today ────────────────────────────────────────────────────────────────────

List<WorkAction> _allTools(
  BuildContext context,
  WidgetRef ref,
  Workplace workplace, {
  bool hideFloor = true,
  bool hideRooms = true,
  bool hideDesk = true,
}) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  final actions = <WorkAction>[
    if (access != null)
      ...workShortcuts(
        context,
        access,
        hideFloor: hideFloor,
        hideRooms: hideRooms,
        hideDesk: hideDesk,
      ),

    if (access != null &&
        access.business.id == workplace.id &&
        access.canAdmitStayEvents)
      WorkAction(
        group: 'Daily operations',
        tileKey: const ValueKey('work-event-entry'),
        icon: HugeIconsStroke.qrCode,
        title: 'Event entry',
        body: 'Scan guest passes and check attendance',
        onTap: () => context.push(
          AzRoutes.businessNews(access.business.id, eventEntry: true),
        ),
      ),
    ?_ordersAction(context, ref),
    ?_fuelAction(context, ref),
    ?_tripsAction(context, ref),
    ?_roomsAction(context, ref),
    ?_goodsAction(context, ref),
    ?_stockAction(context, ref),
    ?_vehiclesAction(context, ref),
    ?_chatsAction(context, ref),
    ?_guestsAction(context, ref),
    ?_reviewsAction(context, ref),
    ?_paymentsAction(context, ref),
    ?_salesAction(context, ref),
    ?_moneyAction(context, ref),
    ?_invoicesAction(context, ref),
    ?_peopleAction(context, ref),
    ?_shiftsAction(context, ref),
    ?_wagesAction(context, ref),
    ?_newsAction(context, ref),
    if (access != null &&
        access.business.id == workplace.id &&
        canSetDelivery(access))
      WorkAction(
        group: 'Storefront',
        tileKey: const ValueKey('work-delivery'),
        icon: HugeIconsStroke.packageReceive,
        title: 'Pickup and delivery',
        body: access.business.category == 'FOOD_BEVERAGE'
            ? 'Choose how customers can order ahead'
            : 'Set up store riders and backup couriers',
        onTap: () =>
            context.push(AzRoutes.businessDelivery(access.business.id)),
      ),
    ?_pageAction(context, ref),
    ?_visitorsAction(context, ref),
    ?_placeAction(context, ref),
  ];
  final priority = switch (workplace.roleLabel.toLowerCase().trim()) {
    'accountant' => const [
      'work-money',
      'work-sales',
      'work-invoices',
      'work-wages',
    ],
    'marketer' => const [
      'work-reviews',
      'work-news',
      'work-page',
      'work-visitors',
    ],
    'driver' => const ['work-crew-trips', 'work-trips'],
    _ => const <String>[],
  };
  if (priority.isEmpty) return actions;
  final first = [
    for (final key in priority)
      ...actions.where((a) => a.tileKey == ValueKey(key)),
  ];
  return [...first, ...actions.where((a) => !first.contains(a))];
}

WorkGuideScope? _staffGuide(WidgetRef ref, Workplace workplace) {
  final member = ref.watch(authProvider.select((a) => a.user?.id));
  final access = ref.watch(staffAccessProvider);
  if (member == null ||
      access.isLoading ||
      access.hasError ||
      access.asData?.value?.business.id != workplace.id) {
    return null;
  }
  return WorkGuideScope(
    member: member,
    business: workplace.id,
    name: workplace.businessName,
    role: workplace.roleLabel,
  );
}

// Business and Today use the same permitted stations. Only the controls
// that switch tabs differ. A shortcut never starts a shift or a sale.
WorkAction _shopStationAction(
  WidgetRef ref,
  StaffAccess access,
  ShopView view,
  Key key,
  VoidCallback open,
) => WorkAction(
  group: 'Daily operations',
  tileKey: key,
  icon: switch (view) {
    ShopView.till => HugeIconsStroke.store01,
    ShopView.stock => HugeIconsStroke.package,
    ShopView.pickups => HugeIconsStroke.shoppingBag01,
  },
  title: switch (view) {
    ShopView.till => 'Till',
    ShopView.stock => 'Stock',
    ShopView.pickups => 'Pickups',
  },
  body: switch (view) {
    ShopView.till => 'Record a counter sale',
    ShopView.stock =>
      access.canCountStock
          ? 'Check stock and update counts'
          : 'Review low stock',
    ShopView.pickups =>
      access.canWorkOrders ? 'Pack and hand over orders' : 'View pickup orders',
  },
  onTap: () {
    ref.read(shopStationProvider(access.business.id).notifier).state = view;
    open();
  },
);

WorkAction _rideStationAction(
  WidgetRef ref,
  StaffAccess access,
  RideView view,
  Key key,
  VoidCallback open,
) => WorkAction(
  group: 'Daily operations',
  tileKey: key,
  icon: switch (view) {
    RideView.trip => HugeIconsStroke.bus01,
    RideView.seats => HugeIconsStroke.ticket01,
    RideView.counter => HugeIconsStroke.store01,
    RideView.vehicle => HugeIconsStroke.bus01,
  },
  title: switch (view) {
    RideView.trip => 'Boarding',
    RideView.seats => 'Seats',
    RideView.counter => 'Trip summary',
    RideView.vehicle => 'Fleet',
  },
  body: switch (view) {
    RideView.trip => 'Open the passenger list',
    RideView.seats => 'Choose a departure and seat',
    RideView.counter => 'Check passenger and counter totals',
    RideView.vehicle => 'View vehicles',
  },
  onTap: () {
    ref.read(rideStationProvider(access.business.id).notifier).state =
        rideStationFor(view);
    open();
  },
);

List<WorkAction> _todayStations(
  WidgetRef ref,
  StaffAccess access,
  Workplace workplace,
  VoidCallback open,
) {
  final id = access.business.id;
  if (id != workplace.id &&
      !(AppConfig.demoMode && id == 'biz-${workplace.id}')) {
    return const [];
  }
  Key key(String name, bool first) =>
      ValueKey(first ? 'today-station' : 'today-$name');
  switch (workplace.vertical.toLowerCase()) {
    case 'shop':
      final views = shopViewsFor(access);
      final picked = ref.watch(shopStationProvider(id));
      if (picked != null && views.remove(picked)) views.insert(0, picked);
      return [
        for (final view in views)
          _shopStationAction(
            ref,
            access,
            view,
            key(view.name, view == views.first),
            open,
          ),
      ];
    case 'ride':
      final views = rideViewsFor(access);
      final picked = ref.watch(rideStationProvider(id));
      final chosen = views
          .where((v) => rideStationFor(v) == picked)
          .firstOrNull;
      if (chosen != null) {
        views.remove(chosen);
        views.insert(0, chosen);
      }
      return [
        for (final view in views)
          _rideStationAction(
            ref,
            access,
            view,
            key(view.name, view == views.first),
            open,
          ),
      ];
    case 'stay':
      final views = liveStayViewsFor(access);
      final picked = stayStation(access, ref);
      if (picked != null && views.remove(picked)) views.insert(0, picked);
      return [
        for (final view in views)
          WorkAction(
            group: 'Daily operations',
            tileKey: key(view.name, view == views.first),
            title: view == StayView.rooms ? 'My rooms' : 'Front desk',
            icon: view == StayView.rooms
                ? HugeIconsStroke.bedSingle01
                : HugeIconsStroke.key01,
            body: view == StayView.rooms
                ? 'Open housekeeping'
                : 'Open arrivals and departures',
            onTap: () {
              ref.read(stayStationProvider(id).notifier).state = view;
              open();
            },
          ),
      ];
    default:
      return const [];
  }
}

/// The dock draws from the same actions as Today. A role title can
/// prioritise a tool, but only the workplace's rights can make it available.
List<WorkAction> workTodayActions(
  BuildContext context,
  WidgetRef ref,
  Workplace workplace,
  WorkTabItem? station,
  VoidCallback openStation,
) {
  final access = ref.watch(staffAccessProvider).asData?.value;
  final restaurant =
      workplace.vertical.toLowerCase() == 'eat' && access != null;
  final views = restaurant ? eatViewsFor(access) : <EatView>[];
  // A job title can reorder existing permissions, never grant a station.
  final preferred = switch (workplace.roleLabel.toLowerCase().trim()) {
    'cashier' => EatView.till,
    'chef' || 'kitchen lead' => EatView.kitchen,
    'waiter' || 'server' => EatView.floor,
    _ => null,
  };
  if (preferred != null && views.remove(preferred)) {
    views.insert(0, preferred);
  }
  return [
    if (restaurant)
      for (final view in views)
        WorkAction(
          group: 'Daily operations',
          tileKey: view == views.first
              ? const ValueKey('today-station')
              : ValueKey('today-${view.name}'),
          title: view.label,
          icon: switch (view) {
            EatView.floor => HugeIconsStroke.diningTable,
            EatView.kitchen => HugeIconsStroke.chefHat,
            EatView.bookings => HugeIconsStroke.calendar03,
            EatView.till => HugeIconsStroke.cashier,
          },
          body: switch (view) {
            EatView.floor => 'Open your tables',
            EatView.kitchen => 'See kitchen tickets',
            EatView.bookings => 'Check table reservations',
            EatView.till => 'Start a takeaway order',
          },
          onTap: () {
            ref.read(eatViewChoice(access.business.id).notifier).state = view;
            openStation();
          },
        )
    else if (station != null &&
        access != null &&
        const {
          'shop',
          'ride',
          'stay',
        }.contains(workplace.vertical.toLowerCase()))
      ..._todayStations(ref, access, workplace, openStation)
    else if (station != null)
      WorkAction(
        group: 'Daily operations',
        tileKey: const ValueKey('today-station'),
        title: station.label,
        icon: station.icon,
        body: 'Open your station',
        onTap: openStation,
      ),
    ..._allTools(context, ref, workplace),
    WorkAction(
      group: 'My schedule',
      title: 'My shifts',
      icon: HugeIconsStroke.calendar03,
      body: 'See your week',
      onTap: () => context.push('/worker/shifts'),
    ),
    WorkAction(
      group: 'My schedule',
      title: 'Find cover',
      icon: HugeIconsStroke.arrowDataTransferHorizontal,
      body: 'See available shift swaps',
      onTap: () => context.push('/worker/swaps'),
    ),
  ];
}

class WorkTodayTab extends ConsumerWidget {
  const WorkTodayTab({
    required this.station,
    required this.openStation,
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
    required this.onStartShift,
    required this.onEndShift,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;
  final VoidCallback onStartShift;
  final WorkTabItem? station;
  final VoidCallback openStation;
  final VoidCallback onEndShift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final session = ref.watch(workSessionProvider);
    final brief = session.workplace?.id == workplace.id
        ? ref.watch(workTodayProvider)
        : null;
    final today = brief?.asData?.value ?? WorkToday.none;
    final employee =
        !AppConfig.demoMode && workplace.vertical.toLowerCase() == 'ride'
        ? ref.watch(workerDashboardProvider).asData?.value?.employee
        : null;
    final job = employee != null && ridesAt(employee, workplace.id)
        ? (businessId: workplace.id, employeeId: employee.id)
        : null;
    final roster = ref.watch(myShiftsProvider);
    final shifts = roster.asData?.value ?? const <Shift>[];
    final schedule = ref.watch(workScheduleProvider);
    final selected = AppConfig.demoMode ? 'biz-${workplace.id}' : workplace.id;
    final now = DateTime.now();
    final upcoming =
        shifts
            .where(
              (s) =>
                  // The server lists every job's shifts together.
                  s.businessProfileId == selected &&
                  s.status == ShiftStatus.scheduled &&
                  s.startTime.isAfter(now),
            )
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));

    return _Page(
      bottomInset: bottomInset,
      onRefresh: () {
        if (job != null) {
          ref.invalidate(driverJourneysProvider(job));
        }
        return _refresh(ref);
      },
      children: [
        if (!session.isOnShift)
          _offShift(colors, schedule)
        else
          _onShift(colors, session),
        if (session.isOnShift) ...[
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('work-end-shift'),
            label: 'End shift',
            kind: WorkButtonKind.dangerOutline,
            icon: HugeIconsStroke.shutDown,
            onTap: onEndShift,
          ),
        ],
        const SizedBox(height: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkDirectory(
              guide: _staffGuide(ref, workplace),
              compact: true,
              key: ValueKey(workplace.id),
              vertical: workplace.vertical,
              colors: colors,
              actions: workTodayActions(
                context,
                ref,
                workplace,
                station,
                openStation,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Section('My schedule', colors: colors),
                if (upcoming.isEmpty)
                  _Plain(
                    colors: colors,
                    child: Text(
                      roster.hasError
                          ? 'Your schedule could not be read. Pull down to try again.'
                          : roster.isLoading || schedule.isLoading
                          ? 'Reading your schedule...'
                          : (schedule.valueOrNull?.known == true
                                ? 'Nothing scheduled yet.'
                                : 'Your schedule could not be read. Pull down to try again.'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  )
                else
                  _Plain(
                    colors: colors,
                    child: Column(
                      children: [
                        for (var i = 0; i < upcoming.take(3).length; i++) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _dayLabel(upcoming[i].startTime),
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '${workClock(upcoming[i].startTime)} to ${workClock(upcoming[i].endTime)}',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          if (i < upcoming.take(3).length - 1)
                            Divider(height: 20, color: colors.divider),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (session.isOnShift &&
            brief != null &&
            (!AppConfig.demoMode || today.metrics.isNotEmpty)) ...[
          const SizedBox(height: 12),
          _ShiftBrief(colors: colors, today: today, loading: brief.isLoading),
        ],
        if (today.announcement != null) ...[
          _Section('Manager announcement', colors: colors),
          _Announcement(a: today.announcement!, colors: colors, tone: tone),
        ],
        if (today.target != null) ...[
          _Section('My target', colors: colors),
          _Target(t: today.target!, colors: colors, tone: tone),
        ],
        if (job != null) ...[
          if (drivesAt(employee, workplace.id)) const SizedBox(height: 14),
          MyJourneys(
            key: ValueKey(job),
            job: job,
            onlyWhenAny: !drivesAt(employee, workplace.id),
          ),
        ],
      ],
    );
  }

  Widget _offShift(AzamanColors colors, AsyncValue<WorkSchedule> schedule) {
    final planned = schedule.valueOrNull?.startableAt(
      workplace.id,
      DateTime.now(),
    );
    final hint = workplace.todayShift;
    final upcoming = hint != null && hint.end.isAfter(DateTime.now())
        ? hint
        : null;
    final start = planned?.startTime ?? upcoming?.start;
    final end = planned?.endTime ?? upcoming?.end;
    final String plan;
    if (start != null && end != null) {
      plan =
          'Your shift today is ${workClock(start)} to ${workClock(end)}. Clock in when you arrive.';
    } else if (schedule.isLoading) {
      plan = 'Reading your schedule...';
    } else if (schedule.valueOrNull?.known == true) {
      plan = hint == null
          ? 'No shift scheduled today'
          : 'Your scheduled shift has ended.';
    } else {
      plan =
          'Your schedule could not be read, so today\'s shift is unknown. Pull down to try again.';
    }
    final noDevice = workplace.hasPresenceDevice == false;
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'You are off shift',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          plan,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            height: 1.3,
          ),
        ),
        if (noDevice)
          Text(
            'No clock-in device needed.',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
      ],
    );
    final startButton = WorkButton(
      key: const ValueKey('work-start-shift'),
      label: 'Start shift',
      tone: tone,
      onTap: onStartShift,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(14) > 16) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [status, const SizedBox(height: 10), startButton],
            );
          }
          return Row(
            children: [
              Expanded(child: status),
              const SizedBox(width: 10),
              SizedBox(width: 128, child: startButton),
            ],
          );
        },
      ),
    );
  }

  Widget _onShift(AzamanColors colors, WorkSession session) {
    final at = session.confirmedAt;
    return Column(
      children: [
        WorkNote(
          kind: session.phase == WorkPhase.clockOutQueued
              ? WorkNoteKind.warning
              : WorkNoteKind.confirmed,
          icon: session.phase == WorkPhase.clockOutQueued
              ? HugeIconsStroke.wifiOff01
              : HugeIconsStroke.checkmarkCircle02,
          text: session.phase == WorkPhase.clockOutQueued
              ? 'Clock-out not sent. Waiting for network.'
              : (at == null
                    ? 'On shift, confirmed by ${workplace.businessName}'
                    : 'Confirmed by ${workplace.businessName} at ${workClockSeconds(at)}'),
        ),
        if (session.message != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: session.message!,
          ),
        ],
      ],
    );
  }
}

/// A shared queue and a worker's own activity can both be present. Keep all
/// figures visible and let them wrap instead of clipping later duties.
class _ShiftBrief extends ConsumerWidget {
  const _ShiftBrief({
    required this.colors,
    required this.today,
    required this.loading,
  });
  final AzamanColors colors;
  final WorkToday today;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = today.scheduleLink;
    bool sameShift(WorkSession session, String? business) =>
        link != null &&
        session.isOnShift &&
        session.shiftId == link.shift &&
        session.workplace?.id == link.business &&
        business == link.business;
    final review =
        !loading &&
        today.known &&
        link != null &&
        sameShift(
          ref.watch(workSessionProvider),
          ref.watch(scheduleBusinessIdProvider),
        );
    return _Plain(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading)
            Text(
              'Checking your shift...',
              style: TextStyle(color: colors.textSecondary),
            )
          else if (!today.known || today.metrics.isEmpty)
            Text(
              today.known
                  ? 'No shift totals were reported.'
                  : 'Your shift totals could not be checked.',
              style: TextStyle(color: colors.textSecondary),
            )
          else
            LayoutBuilder(
              builder: (context, size) {
                final unit = MediaQuery.textScalerOf(context).scale(14);
                final columns = (size.maxWidth / (unit * 6.5)).floor().clamp(
                  1,
                  3,
                );
                return Wrap(
                  runSpacing: 12,
                  children: [
                    for (final (label, value) in today.metrics)
                      SizedBox(
                        width: size.maxWidth / columns,
                        child: Column(
                          children: [
                            Text(
                              value ?? '—',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 19,
                              ),
                            ),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          if (!loading &&
              (!today.known || today.metrics.any((m) => m.$2 == null)) &&
              !AppConfig.demoMode)
            TextButton(
              key: const ValueKey('work-brief-retry'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => ref.invalidate(workTodayProvider),
              child: const Text('Check again'),
            ),
          if (review)
            TextButton(
              key: const ValueKey('work-brief-schedule'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () async {
                if (!sameShift(
                  ref.read(workSessionProvider),
                  ref.read(scheduleBusinessIdProvider),
                )) {
                  return;
                }
                await context.push(AzRoutes.workerShifts);
                if (context.mounted &&
                    sameShift(
                      ref.read(workSessionProvider),
                      ref.read(scheduleBusinessIdProvider),
                    )) {
                  ref.invalidate(workTodayProvider);
                }
              },
              child: const Text('Review my shifts'),
            ),
        ],
      ),
    );
  }
}

class _Plain extends StatelessWidget {
  const _Plain({required this.colors, required this.child});
  final AzamanColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: colors.border),
    ),
    child: child,
  );
}

class _Announcement extends StatelessWidget {
  const _Announcement({
    required this.a,
    required this.colors,
    required this.tone,
  });
  final WorkAnnouncement a;
  final AzamanColors colors;
  final WorkTone tone;

  @override
  Widget build(BuildContext context) => _Plain(
    colors: colors,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: ShapeDecoration(
            color: tone.seed,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            _initials(a.by),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${a.by} · ${a.role}',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                a.text,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Target extends StatelessWidget {
  const _Target({required this.t, required this.colors, required this.tone});
  final WorkTarget t;
  final AzamanColors colors;
  final WorkTone tone;

  @override
  Widget build(BuildContext context) => _Plain(
    colors: colors,
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              t.label,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            Text(
              '${t.done} of ${t.of}',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: t.of == 0 ? 0 : (t.done / t.of).clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: colors.softSurface,
            valueColor: AlwaysStoppedAnimation(tone.seed),
          ),
        ),
      ],
    ),
  );
}

// ── Work tab ─────────────────────────────────────────────────────────────────

class WorkToolsTab extends ConsumerWidget {
  const WorkToolsTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final rights = ref.watch(staffAccessProvider);
    if (rights.isLoading || rights.hasError) {
      return _Page(
        bottomInset: bottomInset,
        children: [
          if (rights.isLoading)
            const LinearProgressIndicator(
              semanticsLabel: 'Checking work permissions',
            )
          else
            _Plain(
              colors: colors,
              child: Column(
                children: [
                  const Text(
                    'Could not check your permissions for this workplace.',
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => ref.invalidate(staffAccessProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    final access = rights.asData?.value;
    final eatTools =
        workplace.vertical.toLowerCase() == 'eat' &&
        access != null &&
        eatViewsFor(access).isNotEmpty;
    final shopTools =
        workplace.vertical.toLowerCase() == 'shop' &&
        access != null &&
        shopViewsFor(access).isNotEmpty;
    final fuelTools =
        workplace.vertical.toLowerCase() == 'fuel' && access != null;
    final rideTools =
        workplace.vertical.toLowerCase() == 'ride' &&
        access != null &&
        rideViewsFor(access).isNotEmpty;
    final stayTools =
        workplace.vertical.toLowerCase() == 'stay' &&
        access != null &&
        (AppConfig.demoMode ? stayViewsFor(access) : liveStayViewsFor(access))
            .isNotEmpty;
    final hasTask =
        eatTools || shopTools || rideTools || stayTools || fuelTools;
    final inlineRooms = stayTools && access.canKeepRooms;
    final showingRooms =
        stayTools && stayStation(access, ref) == StayView.rooms;
    final extras = _allTools(
      context,
      ref,
      workplace,
      hideRooms: inlineRooms,
      hideFloor: eatTools,
      hideDesk: stayTools,
    );
    final hasExtras = extras.isNotEmpty;
    return _Page(
      bottomInset: bottomInset,
      onRefresh:
          shopTools || (eatTools && eatViewOf(access, ref) == EatView.till)
          ? () => refreshShopWork(context, access)
          : fuelTools &&
                !access.permissions.contains('fuel.pumps.attend') &&
                !access.permissions.contains('fuel.shifts.manage')
          ? () async {
              ref.invalidate(fuelBoardProvider(access.business.id));
              try {
                final _ = await ref.refresh(
                  stationsProvider((
                    businessId: access.business.id,
                    bizId: access.business.bizId,
                    manage: access.can('locations.manage'),
                  )).future,
                );
              } catch (_) {
                // The station shows the failed refresh and preserves the last read.
              }
            }
          : stayTools
          ? () async {
              final now = DateTime.now();
              final day = frontDeskDayProvider(
                DateTime(now.year, now.month, now.day),
              );
              // Refresh only the station currently mounted by this worker.
              try {
                if (showingRooms) {
                  ref.invalidate(myRoomsProvider);
                  await ref.read(myRoomsProvider.future);
                } else if (access.canViewFrontDesk) {
                  ref.invalidate(day);
                  await ref.read(day.future);
                }
              } catch (_) {
                // Each station renders its own retry state.
              }
            }
          : null,
      children: [
        if (eatTools) ...[
          WorkEatSection(access: access, tone: tone),
        ] else if (fuelTools) ...[
          WorkFuelSection(access: access, tone: tone),
        ] else if (rideTools) ...[
          WorkRideSection(access: access, tone: tone),
        ] else if (stayTools) ...[
          WorkStaySection(
            inShell: true,
            demo: AppConfig.demoMode,
            access: access,
            tone: tone,
          ),
        ] else if (shopTools) ...[
          WorkShopSection(access: access, tone: tone),
        ] else
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              workTabLabel(workplace, access: access),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (hasTask && hasExtras) _Section('More tools', colors: colors),
        WorkDirectory(
          key: ValueKey(workplace.id),
          vertical: workplace.vertical,
          colors: colors,
          featured: false,
          actions: extras,
        ),
        if (!hasTask && !hasExtras)
          _Plain(
            colors: colors,
            child: Text(
              access == null
                  ? 'No tools for your role are available here. Check your workplace or ask your manager about access.'
                  : 'Open Team for shift swaps and messages. Find your schedule and pay in Me.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

// ── Team ─────────────────────────────────────────────────────────────────────

class WorkTeamTab extends ConsumerWidget {
  const WorkTeamTab({
    super.key,
    this.openCover,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;
  final VoidCallback? openCover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final directory = ref.watch(colleaguesProvider(workplace.id));
    final people = directory.asData?.value ?? const <Colleague>[];
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () async {
        ref.invalidate(workerDashboardProvider);
        try {
          ref.invalidate(colleaguesProvider(workplace.id));
          await ref.read(colleaguesProvider(workplace.id).future);
        } catch (_) {
          /* Error state below. */
        }
      },
      children: [
        _RowTile(
          colors: colors,
          tone: tone,
          icon: HugeIconsStroke.arrowDataTransferHorizontal,
          title: 'Shift swaps',
          body: 'See shifts available for cover',
          tileKey: const ValueKey('work-open-swaps'),
          onTap: openCover ?? () => context.push('/worker/swaps'),
        ),
        WorkDirectory(
          key: ValueKey(workplace.id),
          vertical: workplace.vertical,
          colors: colors,
          featured: false,
          actions: [
            ?_chatsAction(context, ref),
            ?_salesAction(context, ref),
            ?_moneyAction(context, ref),
            ?_invoicesAction(context, ref),
            ?_peopleAction(context, ref),
            ?_wagesAction(context, ref),
            ?_shiftsAction(context, ref),
          ],
        ),
        if (people.isNotEmpty && !people.first.canChat)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Clock in here to message your team.'),
          ),
        if (directory.hasError) ...[
          TextButton(
            onPressed: () => ref.invalidate(colleaguesProvider(workplace.id)),
            child: const Text('Could not load team. Retry'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.userMultiple,
            title: 'On duty',
            body: 'View the shift list',
            tileKey: const ValueKey('work-open-team'),
            onTap: () => context.push('/worker/team'),
          ),
        ] else if (directory.isLoading && people.isEmpty)
          const LinearProgressIndicator()
        else if (people.isEmpty)
          const Text('No teammates to message yet.')
        else
          for (final duty in <bool?>[true, false, null])
            if (people.any((p) => p.onDuty == duty)) ...[
              _Section(
                duty == null
                    ? 'Duty unknown'
                    : duty
                    ? 'On duty now'
                    : 'Off duty',
                colors: colors,
              ),
              _Plain(
                colors: colors,
                child: Column(
                  children: [
                    for (final p in people.where((p) => p.onDuty == duty))
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          key: ValueKey('message-${p.id}'),
                          contentPadding: EdgeInsets.zero,
                          leading: p.avatar != null
                              ? ChatAvatar(
                                  name: p.name,
                                  imageUrl: p.avatar,
                                  size: 40,
                                )
                              : Container(
                                  width: 40,
                                  height: 40,
                                  decoration: ShapeDecoration(
                                    color: colors.accent.withValues(alpha: .12),
                                    shape: ContinuousRectangleBorder(
                                      borderRadius: BorderRadius.circular(26),
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    _initials(p.name),
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                          title: Text(
                            p.name,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            p.role.isEmpty
                                ? '\u2014'
                                : '${p.role[0].toUpperCase()}${p.role.substring(1)}',
                            style: TextStyle(color: colors.textSecondary),
                          ),
                          trailing: !p.canChat
                              ? null
                              : (p.unreadCount ?? 0) > 0
                              ? ChatUnreadBadge(
                                  count: p.unreadCount!,
                                  glow: false,
                                  entrance: false,
                                )
                              : Icon(
                                  HugeIconsStroke.message01,
                                  semanticLabel: 'Message ${p.name}',
                                  color: colors.textPrimary,
                                ),
                          onTap: !p.canChat
                              ? null
                              : () => openTeamChat(context, workplace, p),
                        ),
                      ),
                  ],
                ),
              ),
            ],
      ],
    );
  }
}

// ── Me ───────────────────────────────────────────────────────────────────────

class WorkMeTab extends ConsumerWidget {
  const WorkMeTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final emp = dash?.employee;
    final salary = dash?.salaryInfo;
    final access = ref.watch(staffAccessProvider).asData?.value;
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        if (const {'eat', 'stay'}.contains(workplace.vertical.toLowerCase()))
          _ServiceLinks(
            tone: tone,
            links: const [
              (
                'My shifts',
                HugeIconsStroke.calendar03,
                '/worker/shifts',
                'work-me-shifts',
              ),
              (
                'Payroll',
                HugeIconsStroke.wallet01,
                '/worker/payroll',
                'work-me-payroll',
              ),
              (
                'Time off',
                HugeIconsStroke.sun03,
                '/worker/time-off',
                'work-me-time-off',
              ),
            ],
          )
        else
          _Plain(
            colors: colors,
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: ShapeDecoration(
                    color: tone.seed,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(36),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initials(emp?.username),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        emp?.username == null ? '—' : '@${emp!.username}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        '${workplace.roleLabel} · ${workplace.businessName}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        _Section('Pay', colors: colors),
        _Plain(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Accrued this month',
                style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 4),
              Text(
                salary == null || !salary.inCedis
                    ? 'GH₵ —'
                    : AzMoney.ghs(salary.netAccrued),
                key: const ValueKey('work-me-accrued'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (salary != null && salary.hasPayday)
                Text(
                  '${salary.daysUntilPayday} days until payday'
                  '${!salary.inCedis || salary.monthlySalary == null ? '' : ' · of ${AzMoney.ghs(salary.monthlySalary!, decimals: 0)} a month'}',
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
            ],
          ),
        ),
        if (!const {
          'eat',
          'stay',
        }.contains(workplace.vertical.toLowerCase())) ...[
          _Section('My work', colors: colors),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.calendar03,
            title: 'My shifts',
            body: 'Your week and past shifts',
            tileKey: const ValueKey('work-me-shifts'),
            onTap: () => context.push('/worker/shifts'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.wallet01,
            title: 'Payroll',
            body: 'Pay slips and deductions',
            tileKey: const ValueKey('work-me-payroll'),
            onTap: () => context.push('/worker/payroll'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.sun03,
            title: 'Time off',
            body: 'Ask for leave and see answers',
            tileKey: const ValueKey('work-me-time-off'),
            onTap: () => context.push('/worker/time-off'),
          ),
        ] else
          const SizedBox(height: 14),
        _RowTile(
          colors: colors,
          tone: tone,
          icon: HugeIconsStroke.starCircle,
          title: 'Feedback',
          body: 'What your team said about you',
          tileKey: const ValueKey('work-me-feedback'),
          onTap: () => context.push('/worker/feedback'),
        ),
        if (access?.canPairWithPortal ?? false)
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.smartPhone01,
            title: 'Pair with the portal',
            body: 'Use this phone as the portal\'s scanner',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PortalCompanionScreen(),
              ),
            ),
          ),
        if (dash != null && dash.recentFeedback.isNotEmpty) ...[
          _Section('Recent feedback', colors: colors),
          _Plain(
            colors: colors,
            child: Column(
              children: [
                for (final f in dash.recentFeedback.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          Icon(
                            i < f.rating
                                ? HugeIconsSolid.star
                                : HugeIconsStroke.star,
                            size: 14,
                            color: const Color(0xFFE8A33D),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            f.comment ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ── My Business (highest role) ───────────────────────────────────────────────

enum WorkStation { floor, kitchen, desk, rooms, tools }

class WorkMyBusinessTab extends ConsumerWidget {
  const WorkMyBusinessTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
    required this.onStartShift,
    required this.openStation,
    required this.openTeam,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;
  final VoidCallback onStartShift;
  final ValueChanged<WorkStation> openStation;
  final VoidCallback openTeam;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final session = ref.watch(workSessionProvider);
    final schedule = ref.watch(workScheduleProvider);
    final shift = schedule.valueOrNull?.startableAt(
      workplace.id,
      DateTime.now(),
    );
    final hint = workplace.todayShift;
    final time = hint != null && hint.end.isAfter(DateTime.now()) ? hint : null;
    final team = dash?.teamOnDuty ?? const <TeamMember>[];
    final eat = workplace.vertical.toLowerCase() == 'eat';
    final access = ref.watch(staffAccessProvider).asData?.value;
    final stay = workplace.vertical.toLowerCase() == 'stay';
    final shop = workplace.vertical.toLowerCase() == 'shop';
    final ride = workplace.vertical.toLowerCase() == 'ride';
    final day = stay && access?.canViewFrontDesk == true
        ? ref
              .watch(frontDeskDayProvider(DateUtils.dateOnly(DateTime.now())))
              .valueOrNull
        : null;
    final rooms = stay && access?.canKeepRooms == true
        ? ref.watch(myRoomsProvider).valueOrNull
        : null;
    final ready = eat && access?.canWaitTables == true
        ? ref.watch(floorControllerProvider).asData?.value.readyForMe
        : null;
    final board = eat && access?.canViewKitchen == true
        ? ref.watch(kitchenBoardProvider)
        : null;
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        WorkDirectory(
          guide: _staffGuide(ref, workplace),
          key: ValueKey(workplace.id),
          colors: colors,
          vertical: workplace.vertical,
          actions: [
            if (shop && access != null) ...[
              for (final view in shopViewsFor(access))
                _shopStationAction(
                  ref,
                  access,
                  view,
                  ValueKey('manage-shop-${view.name}'),
                  () => openStation(WorkStation.tools),
                ),
            ] else if (ride && access != null) ...[
              for (final view in rideViewsFor(access))
                _rideStationAction(
                  ref,
                  access,
                  view,
                  ValueKey('manage-ride-${view.name}'),
                  () => openStation(WorkStation.tools),
                ),
            ] else if (stay) ...[
              if (access?.canViewFrontDesk == true)
                WorkAction(
                  group: 'Daily operations',
                  icon: HugeIconsStroke.key01,
                  title: 'Front desk',
                  body: day == null
                      ? 'Open arrivals and departures'
                      : '${day.arrivals.length} arriving  /  ${day.departures.length} leaving',
                  onTap: () => openStation(WorkStation.desk),
                ),
              if (access?.canKeepRooms == true)
                WorkAction(
                  group: 'Daily operations',
                  icon: HugeIconsStroke.bedSingle01,
                  title: 'My rooms',
                  body: rooms == null
                      ? 'Open housekeeping'
                      : '${rooms.mine.length} assigned to you  /  ${rooms.open.length} to take',
                  onTap: () => openStation(WorkStation.rooms),
                ),
            ] else if (eat) ...[
              if (access?.canWaitTables == true)
                WorkAction(
                  group: 'Daily operations',
                  icon: HugeIconsStroke.diningTable,
                  title: 'Floor',
                  body: ready == null
                      ? 'Open the table map'
                      : ready == 0
                      ? 'No dishes waiting'
                      : '$ready ready to serve',
                  onTap: () => openStation(WorkStation.floor),
                ),
              if (board != null)
                WorkAction(
                  group: 'Daily operations',
                  icon: HugeIconsStroke.chefHat,
                  title: 'Kitchen',
                  body: !board.tickets.hasValue
                      ? 'Open tickets'
                      : '${board.inStatus("NEW").length} new  /  ${board.inStatus("PREPARING").length} cooking',
                  onTap: () => openStation(WorkStation.kitchen),
                ),
              if (access != null)
                for (final view in eatViewsFor(
                  access,
                ).where((v) => v == EatView.bookings || v == EatView.till))
                  WorkAction(
                    group: 'Daily operations',
                    title: view.label,
                    icon: view == EatView.till
                        ? HugeIconsStroke.cashier
                        : HugeIconsStroke.calendar03,
                    body: view == EatView.till
                        ? 'Start a takeaway order'
                        : 'Check table reservations',
                    onTap: () {
                      ref
                              .read(eatViewChoice(access.business.id).notifier)
                              .state =
                          view;
                      openStation(WorkStation.tools);
                    },
                  ),
            ],
            if (workplace.vertical.toLowerCase() == 'fuel' && access != null)
              WorkAction(
                group: 'Daily operations',
                icon: workTabIcon(workplace, access: access),
                title: workTabLabel(workplace, access: access),
                body: 'Open station tools',
                onTap: () => openStation(WorkStation.tools),
              ),
            WorkAction(
              group: 'Daily operations',
              icon: HugeIconsStroke.clock01,
              title: session.isOnShift ? 'You are on shift' : 'Start a shift',
              body: session.isOnShift
                  ? 'Open Today and the tools'
                  : shift != null
                  ? '${workClock(shift.startTime)} to ${workClock(shift.endTime)}'
                  : time != null
                  ? '${workClock(time.start)} to ${workClock(time.end)}'
                  : schedule.isLoading
                  ? 'Reading your schedule...'
                  : schedule.valueOrNull?.known == true
                  ? 'No shift scheduled for the rest of today'
                  : 'Schedule unavailable',
              showDetail: true,
              tileKey: const ValueKey('work-business-start-shift'),
              onTap: onStartShift,
            ),

            WorkAction(
              group: 'Daily operations',
              icon: HugeIconsStroke.userMultiple,
              title: 'Team and shifts',
              body: team.isEmpty
                  ? 'Message a teammate or find cover'
                  : '${team.length} on duty now',
              onTap: openTeam,
            ),
            ..._allTools(context, ref, workplace),
          ],
        ),
        if (!eat && !stay && !shop && !ride) ...[
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.calendar03,
            title: 'My shifts',
            body: 'Your own week',
            onTap: () => context.push('/worker/shifts'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.sun03,
            title: 'Time off',
            body: 'Your leave requests',
            onTap: () => context.push('/worker/time-off'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.wallet01,
            title: 'My pay',
            body: 'Pay slips and deductions',
            onTap: () => context.push('/worker/payroll'),
          ),
        ],
      ],
    );
  }
}

class _ServiceLinks extends ConsumerWidget {
  const _ServiceLinks({required this.tone, required this.links});
  final WorkTone tone;
  final List<(String, IconData, String, String)> links;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(26),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final link in links)
            Expanded(
              child: InkWell(
                key: ValueKey(link.$4),
                onTap: () => context.push(link.$3),
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 3,
                  ),
                  child: Column(
                    children: [
                      AzSquircle(
                        side: 46,
                        color: tone.seed.withValues(alpha: .14),
                        child: Icon(
                          link.$2,
                          size: 23,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        link.$1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
