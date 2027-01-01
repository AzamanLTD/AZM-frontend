// =============================================================================
// AZAMAN — THE CART OF THE BOTTOM BAR
//
// One sheet for every kind of place: Shop, Eat, Stay, Ride and Fuel (owner,
// 25 Dec 2026; Agent's Brain 45). It comes up from the cart beside the
// Marketplace pill and goes away with a swipe down.
//
//   Baskets      what is being filled now, then what waits, by store
//   Needs you    the few things waiting on this person
//   On the way   everything bought or booked that is not over
//   Earlier      a shortcut to history, without past purchases in the cart
//
// The baskets are on the phone and show at once. The rest is read when the
// sheet opens. One list that could not be read says so and leaves the others
// where they are.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/cart_records.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// Opens the sheet. Pages are opened from [context], after the sheet left.
Future<void> showCartSheet(BuildContext context) async {
  AzamanHaptics.selection();
  final open = await AzamanSheet.showPanel<void Function(BuildContext)>(
    context,
    floating: true,
    builder: (sheet, scroll) =>
        CartSheet(scroll: scroll, onOpen: (go) => Navigator.of(sheet).pop(go)),
  );
  if (open != null && context.mounted) open(context);
}

class CartSheet extends ConsumerStatefulWidget {
  const CartSheet({super.key, this.scroll, required this.onOpen, this.now});

  final ScrollController? scroll;

  /// Leaves the sheet and does this on the page under it.
  final ValueChanged<void Function(BuildContext)> onOpen;

  /// A fixed clock (tests).
  final DateTime? now;

  @override
  ConsumerState<CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends ConsumerState<CartSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final invoices = ref.read(myInvoicesProvider);
      if (invoices.invoices.isEmpty && !invoices.isLoading) {
        ref.read(myInvoicesProvider.notifier).load();
      }
    });
  }

  void _push(String route) => widget.onOpen((c) => c.push(route));

  void _bringBack(String businessId) {
    if (restoreSavedBasket(ref, businessId)) AzamanHaptics.confirm();
    _push(AzRoutes.cart);
  }

  void _readAgain() {
    ref.invalidate(myStoreOrdersProvider);
    ref.invalidate(myTransitBookingsProvider);
    ref.invalidate(myReservationsProvider);
    ref.invalidate(myDineInTabsProvider);
    ref.read(myInvoicesProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final now = widget.now ?? DateTime.now();
    final cart = ref.watch(cartProvider);
    final saved = ref.watch(savedBasketsProvider);
    final orders = ref.watch(myStoreOrdersProvider);
    final trips = ref.watch(myTransitBookingsProvider);
    final stays = ref.watch(myReservationsProvider);
    final tabs = ref.watch(myDineInTabsProvider);
    final bills = ref.watch(myInvoicesProvider);
    final lists = <AsyncValue<Object?>>[orders, trips, stays, tabs];
    final noBills = bills.invoices.isEmpty;
    final reading =
        lists.any((l) => l.isLoading && !l.hasValue) ||
        (noBills && bills.isLoading);
    final unread =
        lists.any((l) => l.hasError && !l.hasValue) ||
        (noBills && bills.error != null);

    final tasks = watchHubTasks(ref, now);
    final asked = {for (final t in tasks) t.id};
    final records = cartRecords(
      orders: orders.valueOrNull ?? const [],
      trips: trips.valueOrNull ?? const [],
      reservations: stays.valueOrNull ?? const [],
      tabs: tabs.valueOrNull ?? const [],
      invoices: bills.invoices,
      money: ref.watch(editionMoneyProvider),
      now: now,
    );
    final coming = [
      for (final r in records)
        if (!r.over && !asked.contains(r.id)) r,
    ];
    final hasHistory = records.any((r) => r.over);
    final baskets = cart.isEmpty && saved.isEmpty;
    final nothing = baskets && tasks.isEmpty && coming.isEmpty;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AzText.label.copyWith(
            color: colors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
    );

    Widget record(CartRecord r) => _Row(
      key: ValueKey('cart-record-${r.id}'),
      colors: colors,
      name: r.name,
      testing: r.testing,
      detail: '${r.what} · ${r.state}',
      problem: r.problem,
      trailing: r.amount,
      muted: r.over,
      onTap: () => r.orderId == null
          ? _push(r.route!)
          : widget.onOpen(
              (c) => Navigator.of(c).push(
                MaterialPageRoute<void>(
                  builder: (_) => ShopOrderScreen(orderId: r.orderId!),
                ),
              ),
            ),
    );

    return ListView(
      key: const ValueKey('cart-sheet'),
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 +
            (widget.scroll == null
                ? MediaQuery.paddingOf(context).bottom
                : 0.0),
      ),
      children: [
        if (widget.scroll != null) const AzSheetHandle(),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Your cart',
                    style: AzText.titleXl.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('cart-see-all'),
              onPressed: () => _push(AzRoutes.ordersBookings),
              child: Text(
                hasHistory ? 'Earlier' : 'See all',
                style: AzText.button.copyWith(color: colors.accent),
              ),
            ),
          ],
        ),
        if (!baskets) heading('Baskets'),
        if (!cart.isEmpty)
          _Row(
            key: const ValueKey('cart-live'),
            colors: colors,
            name: cart.businessName ?? 'A store',
            testing: cart.isTesting,
            detail: _items(cart),
            trailing: cart.totalLabel ?? '—',
            strong: true,
            onTap: () => _push(AzRoutes.cart),
          ),
        for (final b in saved)
          _Row(
            key: ValueKey('cart-kept-${b.businessProfileId}'),
            colors: colors,
            name: b.cart.businessName ?? 'A store',
            testing: b.cart.isTesting,
            detail: '${_items(b.cart)} · kept for later',
            trailing: b.cart.totalLabel ?? '—',
            onTap: () => _bringBack(b.businessProfileId),
          ),
        if (tasks.isNotEmpty) heading('Needs you'),
        for (final t in tasks)
          _Row(
            key: ValueKey('cart-task-${t.kind.name}-${t.id}'),
            colors: colors,
            icon: switch (t.kind) {
              HubTaskKind.boardingPass ||
              HubTaskKind.checkIn => HugeIconsStroke.qrCode,
              HubTaskKind.answerBoarding ||
              HubTaskKind.answerCheckIn => HugeIconsStroke.userQuestion01,
              HubTaskKind.confirmOrder => HugeIconsStroke.packageReceive,
              _ => HugeIconsStroke.invoice01,
            },
            name: t.title,
            detail: t.detail,
            onTap: () =>
                _push(t.route ?? AzRoutes.ordersBookingsTab(t.tab.name)),
          ),
        if (coming.isNotEmpty) heading('On the way'),
        for (final r in coming) record(r),
        if (reading) ...[
          if (nothing) const SizedBox(height: 18),
          for (var i = 0; i < (nothing ? 3 : 1); i++)
            _Waiting(key: ValueKey('cart-reading-$i'), colors: colors),
        ],
        if (unread)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Row(
              key: const ValueKey('cart-unread'),
              children: [
                Expanded(
                  child: Text(
                    'Some of your orders could not be read.',
                    style: AzText.body.copyWith(color: colors.textSecondary),
                  ),
                ),
                TextButton(
                  onPressed: _readAgain,
                  child: Text(
                    'Try again',
                    style: AzText.button.copyWith(color: colors.accent),
                  ),
                ),
              ],
            ),
          ),
        if (nothing && !reading && !unread)
          Padding(
            key: const ValueKey('cart-nothing'),
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
            child: Column(
              children: [
                Icon(
                  HugeIconsStroke.shoppingCart01,
                  size: 40,
                  color: colors.textTertiary,
                ),
                const SizedBox(height: 14),
                Text(
                  hasHistory ? 'Your cart is empty' : 'Nothing here yet',
                  style: AzText.title.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  hasHistory
                      ? 'Find past orders and bookings under Earlier.'
                      : 'Your baskets and active bookings will appear here.',
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _items(CartState cart) =>
      '${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'items'}';
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.colors,
    required this.name,
    required this.detail,
    required this.onTap,
    this.icon,
    this.trailing,
    this.testing = false,
    this.problem = false,
    this.muted = false,
    this.strong = false,
  });

  final AzamanColors colors;
  final String name, detail;
  final VoidCallback onTap;

  /// Set on a thing to do; a business shows its own face instead.
  final IconData? icon;
  final String? trailing;
  final bool testing, problem, muted, strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        label: [name, if (testing) 'testing', detail, ?trailing].join(', '),
        excludeSemantics: true,
        onTap: onTap,
        child: ScaleTap(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 68),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: ShapeDecoration(
              color: strong
                  ? Color.alphaBlend(
                      colors.accent.withValues(alpha: 0.12),
                      colors.softSurface,
                    )
                  : colors.softSurface,
              shape: activitySquircle(22),
            ),
            child: Row(
              children: [
                if (icon == null)
                  NameFace(
                    name: name,
                    size: 42,
                    muted: muted ? colors.textTertiary : null,
                  )
                else
                  Container(
                    width: 42,
                    height: 42,
                    decoration: ShapeDecoration(
                      color: colors.accent.withValues(alpha: 0.14),
                      shape: activitySquircle(42),
                    ),
                    child: Icon(icon, size: 20, color: colors.accent),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NameWithTestingTag(
                        isTesting: testing,
                        ink: colors.textPrimary,
                        name: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.bodyL.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.body.copyWith(
                          color: problem ? colors.danger : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    trailing!,
                    maxLines: 1,
                    style: AzText.body.copyWith(
                      color: muted ? colors.textSecondary : colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row that is still being read: its shape only, never a made-up word.
class _Waiting extends StatelessWidget {
  const _Waiting({super.key, required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Container(
      height: 68,
      decoration: ShapeDecoration(
        color: colors.softSurface.withValues(alpha: 0.6),
        shape: activitySquircle(22),
      ),
    ),
  );
}
