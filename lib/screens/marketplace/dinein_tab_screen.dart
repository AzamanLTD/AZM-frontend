// lib/screens/marketplace/dinein_tab_screen.dart
// =============================================================================
// DINE-IN TAB SCREEN — Customer side
// Uses the canonical customer tab endpoint and can return to the same
// restaurant journey with the active table context.
//
// Shared bills (when the admin switch is on): friends at the same table are
// on the same bill. The screen shows who is at the table, what each person
// ordered, and once the bill is ready lets the host split it (by item,
// evenly, custom), each person pay their part, or send their part to a
// friend in chat to pay in their name. With the switch off the shared-bill
// route answers SHARED_BILLS_DISABLED and the screen is the old one.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/dinein_restaurant_ordering_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/marketplace/pay_direct_note.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/shared_bill/dine_in_kitchen_timeline.dart';
import 'package:azaman/widgets/shared_bill/kitchen_state_pill.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';
import 'package:azaman/widgets/shared_bill/table_bill_view.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

export 'package:azaman/widgets/shared_bill/kitchen_state_pill.dart'
    show KitchenStatePill;

class DineInTabScreen extends ConsumerStatefulWidget {
  final String tabId;
  const DineInTabScreen({super.key, required this.tabId});
  @override
  ConsumerState<DineInTabScreen> createState() => _DineInTabScreenState();
}

class _DineInTabScreenState extends ConsumerState<DineInTabScreen>
    with WidgetsBindingObserver {
  Timer? _refreshTimer;
  late final SocketService _socket;
  DineInTab? _lastTab;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Live kitchen states for this bill while it is open; the socket
    // service rejoins the room after every reconnect.
    _socket = ref.read(socketServiceProvider);
    _socket.joinDineInTabRoom(widget.tabId);
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      _refresh();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _socket.leaveDineInTabRoom(widget.tabId);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refresh();
    }
  }

  void _refresh() {
    final stay = _lastTab?.reservationId;
    if (stay != null) ref.invalidate(roomTabReviewProvider(stay));
    ref.invalidate(dineInTabProvider(widget.tabId));
    ref.invalidate(tableBillProvider(widget.tabId));
  }

  String _refusal(Object e, String fallback) =>
      e is ApiException && e.message.isNotEmpty ? e.message : fallback;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Pay my part of the shared bill from my cedi wallet, with a second
  /// factor. The amount on the button is sent along: if someone changed who
  /// had a line meanwhile, nothing is charged and the bill reloads.
  Future<void> _payMyShare(TableBill table) async {
    final theme = ref.read(themeProvider);
    final service = ref.read(sharedBillServiceProvider);
    final mine = table.myShare;
    final amount = mine?.amountGhs ?? table.totalGhs;
    try {
      final receipt = await withSecondFactor<BillReceipt>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: (table.bill?.shares.length ?? 0) > 1
            ? 'Pay your share'
            : 'Pay the bill',
        actionLabel: 'Pay ${ghs(amount)}',
        detail: table.businessName,
        attempt: (factor) => service.payMyShare(
          widget.tabId,
          shareId: mine?.id,
          expectedAmountGhs: mine?.amountGhs,
          secondFactor: factor,
        ),
      );
      _refresh();
      if (receipt == null || !mounted) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipt,
        viewerId: table.viewerId,
      );
    } catch (e) {
      _refresh();
      _say(_refusal(e, 'Payment failed. Nothing was charged.'));
    }
  }

  /// "I'll get this": pay everything still owed, each part in its person's
  /// name, from my cedi wallet, with a second factor.
  Future<void> _payRest(TableBill table) async {
    final theme = ref.read(themeProvider);
    final service = ref.read(sharedBillServiceProvider);
    final rest = table.restGhs;
    try {
      final receipts = await withSecondFactor<List<BillReceipt>>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: 'Pay the rest',
        actionLabel: 'Pay ${ghs(rest)}',
        detail: table.businessName == null
            ? 'Everything still owed at the table'
            : 'Everything still owed at ${table.businessName}',
        attempt: (factor) => service.payRest(
          widget.tabId,
          expectedAmountGhs: rest,
          secondFactor: factor,
        ),
      );
      _refresh();
      if (receipts == null || receipts.isEmpty || !mounted) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipts.last,
        viewerId: table.viewerId,
      );
    } catch (e) {
      _refresh();
      _say(_refusal(e, 'Payment failed. Nothing was charged.'));
    }
  }

  /// The host changes how the whole bill is split; everyone is told.
  Future<void> _split(TableBill table) async {
    final choice = await showSplitSheet(
      context,
      theme: ref.read(themeProvider),
      bill: table,
    );
    if (choice == null) return;
    try {
      await ref
          .read(sharedBillServiceProvider)
          .setSplit(widget.tabId, mode: choice.mode, amounts: choice.amounts);
      _say('Split changed. Everyone at the table has been told.');
    } catch (e) {
      _say(_refusal(e, 'Could not change the split.'));
    }
    _refresh();
  }

  /// Anyone at the table says who had a line.
  Future<void> _changeLine(TableBill table, BillLine line) async {
    final action = await showLineSheet(
      context,
      theme: ref.read(themeProvider),
      line: line,
      nameOf: (p) => p == null
          ? 'Someone'
          : (p.id == table.viewerId ? 'You' : p.firstName),
    );
    if (action == null) return;
    try {
      await ref
          .read(sharedBillServiceProvider)
          .setLine(widget.tabId, itemId: line.id, action: action);
    } catch (e) {
      _say(_refusal(e, 'Could not change this line.'));
    }
    _refresh();
  }

  Future<void> _askFriend(TableBill table) async {
    final service = ref.read(sharedBillServiceProvider);
    final amount = table.myShare?.amountGhs ?? table.totalGhs ?? '0.00';
    final friend = await showAskFriendSheet(
      context,
      theme: ref.read(themeProvider),
      friends: service.friends(),
      amountGhs: amount,
      businessName: table.businessName,
    );
    if (friend == null) return;
    try {
      await service.askFriend(
        widget.tabId,
        friendUserId: friend.userId,
        shareId: table.myShare?.id,
      );
      _say('Sent to ${friend.name} in chat. You will be told when they pay.');
    } catch (e) {
      _say(_refusal(e, 'Could not send the bill.'));
    }
    _refresh();
  }

  Future<void> _takeBack(String requestId) async {
    try {
      await ref.read(sharedBillServiceProvider).cancel(requestId);
    } catch (e) {
      _say(_refusal(e, 'Could not take it back.'));
    }
    _refresh();
  }

  Future<void> _removeGuest(BillPerson guest) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Take ${guest.firstName} off this bill?'),
        content: const Text(
          "They leave the table's bill. What they ordered stays on it.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(sharedBillServiceProvider)
          .removeGuest(widget.tabId, guest.id);
    } catch (e) {
      _say(_refusal(e, 'Could not remove this guest.'));
    }
    _refresh();
  }

  Future<void> _openReceipt(String paymentId, String? viewerId) async {
    final theme = ref.read(themeProvider);
    try {
      final receipt = await ref
          .read(sharedBillServiceProvider)
          .receipt(paymentId);
      if (!mounted) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipt,
        viewerId: viewerId,
      );
    } catch (e) {
      _say(_refusal(e, 'Receipt not found.'));
    }
  }

  /// The payment is with the server; the page holds until it answers.
  bool _paying = false;

  Future<void> _confirmAndPay() async {
    try {
      // The pay route requires a second factor; ask once and follow the
      // server if the account needs the other one. Cancel pays nothing.
      final paid = await withSecondFactor<bool>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: 'Pay this tab',
        actionLabel: 'Pay',
        attempt: (factor) async {
          if (mounted) setState(() => _paying = true);
          try {
            await ref
                .read(dineInTabProvider(widget.tabId).notifier)
                .payTab(widget.tabId, secondFactor: factor);
          } finally {
            if (mounted) setState(() => _paying = false);
          }
          return true;
        },
      );
      if (paid != true) return;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment confirmed! Thank you.')),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(moneyOutFailureText(e, action: 'payment'))),
        );
      }
    }
  }

  Future<void> _browseMenu() async {
    final state = ref.read(dineInTabProvider(widget.tabId));
    final tab = state.valueOrNull;
    if (tab == null ||
        tab.businessBizId == null ||
        tab.businessBizId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Restaurant menu context is unavailable.'),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DineInRestaurantOrderingScreen(tab: tab),
      ),
    );
    if (mounted) _refresh();
  }

  /// Asks the restaurant for the bill; the waiter's screen shows the table.
  Future<void> _requestBill() async {
    final messenger = ScaffoldMessenger.of(context);
    final refused = await ref
        .read(dineInTabProvider(widget.tabId).notifier)
        .requestBill(widget.tabId);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          refused ?? 'Asked for the bill. Your waiter is bringing it.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: _paying,
    sendingMessage: 'Still paying. Wait a moment for the answer.',
    child: _page(context),
  );

  // Reading a room tab as a companion does not grant authority to pay the
  // whole room. The hotel, shared bill and current tab must agree first.
  bool _roomAllowsActions(DineInTab tab, RoomBill? room, TableBill? shared) {
    if (room == null ||
        !room.enabled ||
        room.settled ||
        room.reservationId != tab.reservationId ||
        room.reservationStatus != 'CHECKED_IN' ||
        room.tabId != widget.tabId ||
        room.status != tab.status ||
        (!room.isHost && !room.isCompanion)) {
      return false;
    }
    if (shared != null) {
      final viewer = shared.viewerId;
      if (shared.tabId != tab.id ||
          shared.status != tab.status ||
          viewer == null ||
          (shared.totalGhs == null && shared.bill == null)) {
        return false;
      }
      if (room.isHost) {
        if (!shared.isHost || room.host?.id != viewer) return false;
      } else if (shared.viewerRole != 'GUEST' ||
          !room.companions.any((person) => person.id == viewer)) {
        return false;
      }
    }
    if (tab.status == 'OPEN') return room.canOrder;
    return room.canPay && (shared != null || room.isHost);
  }

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final asyncTab = ref.watch(dineInTabProvider(widget.tabId));
    final latestTab = asyncTab.valueOrNull;
    if (latestTab != null) _lastTab = latestTab;
    final sharedRead = ref.watch(tableBillProvider(widget.tabId));
    final shared = sharedRead.valueOrNull;
    final tabForShared =
        latestTab ?? (_lastTab?.isRoomBill == true ? null : _lastTab);
    var readOnlyRoom = false;
    final stay = latestTab?.reservationId;
    if (latestTab != null &&
        stay != null &&
        (latestTab.status == 'OPEN' || latestTab.status == 'FINALIZED')) {
      final review = stay.trim().isEmpty
          ? null
          : ref.watch(roomTabReviewProvider(stay));
      readOnlyRoom =
          review == null ||
          review.isLoading ||
          review.hasError ||
          sharedRead.isLoading ||
          sharedRead.hasError ||
          !_roomAllowsActions(latestTab, review.valueOrNull, shared);
    }
    if (!readOnlyRoom &&
        shared != null &&
        tabForShared != null &&
        (shared.totalGhs != null || shared.bill != null)) {
      return _sharedScaffold(tabForShared, shared);
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: Text(
          latestTab?.isRoomBill == true ? 'Room bill' : 'Dine-In Tab',
          style: TextStyle(color: colors.textPrimary),
        ),
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(HugeIconsStroke.cancel01, color: colors.textSecondary),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
      body: asyncTab.when(
        loading: () => const SkeletonList(itemHeight: 100, count: 4),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              plainError(error),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        ),
        data: (tab) {
          if (tab == null) {
            return Center(
              child: Text(
                'Dine-in tab not found.',
                style: TextStyle(color: colors.textSecondary),
              ),
            );
          }
          final tableLabel = tab.tableLabel;
          final money = ref.watch(editionMoneyProvider);
          final directRoom = tab.isRoomBill && ref.watch(payDirectOnlyProvider);
          final showTimeline =
              !tab.isRoomBill &&
              tab.items.any((item) => item.kitchenState != null);
          return Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                color: colors.surface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          HugeIconsStroke.restaurant01,
                          color: colors.accent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tab.businessName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (tab.isTesting) ...[
                          TestingTag(ink: colors.textPrimary),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.success.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tab.status,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (tableLabel != null && tableLabel.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            HugeIconsStroke.restaurantTable,
                            size: 16,
                            color: colors.textTertiary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            tableLabel,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: tab.items.length + (showTimeline ? 1 : 0),
                  itemBuilder: (_, index) {
                    if (showTimeline && index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DineInKitchenTimeline(
                          states: [
                            for (final item in tab.items) item.kitchenState,
                          ],
                          colors: colors,
                        ),
                      );
                    }
                    final item = tab.items[showTimeline ? index - 1 : index];
                    final elapsed = showTimeline && tab.status == 'OPEN'
                        ? addedAgeLabel(item, DateTime.now())
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Text(
                            '${item.quantity}x',
                            style: TextStyle(
                              fontSize: 14,
                              color: colors.textTertiary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                if (elapsed != null)
                                  Text(
                                    elapsed,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (item.kitchenState != null) ...[
                            KitchenStatePill(
                              key: ValueKey('kitchen-state-${item.id}'),
                              state: item.kitchenState!,
                              colors: colors,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            money.tab(tab, item.lineTotal),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(
                    top: BorderSide(color: colors.divider, width: 0.5),
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    children: [
                      if (!readOnlyRoom &&
                          tab.status == 'OPEN' &&
                          tab.businessBizId != null &&
                          tab.businessBizId!.isNotEmpty)
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _browseMenu,
                            icon: const Icon(HugeIconsStroke.menuRestaurant),
                            label: Text(
                              tableLabel == null || tableLabel.isEmpty
                                  ? 'Browse menu'
                                  : 'Browse menu for $tableLabel',
                            ),
                          ),
                        ),
                      if (!readOnlyRoom &&
                          tab.status == 'OPEN' &&
                          tab.businessBizId != null &&
                          tab.businessBizId!.isNotEmpty)
                        const SizedBox(height: 10),
                      if (!readOnlyRoom &&
                          tab.status == 'OPEN' &&
                          !directRoom) ...[
                        SizedBox(
                          width: double.infinity,
                          child: tab.billRequestedAt == null
                              ? OutlinedButton.icon(
                                  key: const ValueKey('dinein-request-bill'),
                                  onPressed: _requestBill,
                                  icon: const Icon(HugeIconsStroke.invoice01),
                                  label: const Text('Request bill'),
                                )
                              : Container(
                                  key: const ValueKey('dinein-bill-requested'),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.card,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    'You asked for the bill. Your waiter is bringing it.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            money.tab(tab, tab.grandTotal),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: colors.accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (readOnlyRoom)
                        const Text('Check with the front desk before paying.')
                      else if (directRoom && tab.status == 'OPEN')
                        const Text('Review with the front desk at checkout.')
                      else if (tab.status == 'FINALIZED' &&
                          ref.watch(payDirectOnlyProvider))
                        _payAtTable(
                          colors,
                          room: tab.isRoomBill,
                          pay: tab.isGhs
                              ? (BillKind.table, widget.tabId)
                              : null,
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: tab.status == 'FINALIZED'
                                ? _confirmAndPay
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.accent,
                              foregroundColor: colors.isDark
                                  ? Colors.black
                                  : Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Text(
                              tab.status == 'FINALIZED'
                                  ? 'Confirm & Pay'
                                  : (tab.status == 'OPEN'
                                        ? 'Waiting for final bill'
                                        : 'Tab Closed'),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The app takes no payment from a balance: the shop is paid itself. [pay]
  /// is what this person can pay by MoMo or bank and show for it here.
  Widget _payAtTable(
    AzamanColors c, {
    required bool room,
    (BillKind, String)? pay,
  }) => PayDirectNote(
    key: const ValueKey('dinein-pay-at-table'),
    title: room ? 'Pay the hotel directly' : 'Pay at the table',
    text: switch ((room, pay == null)) {
      (true, true) => 'Check your room bill with the front desk before paying.',
      (true, false) =>
        'Use your own MoMo or bank. The front desk checks your '
            'payment before marking the bill paid.',
      (false, true) =>
        'Pay your waiter in cash or by MoMo. Azaman does not take this '
            'payment.',
      (false, false) =>
        'Pay your waiter in cash. Or pay the shop from your own MoMo or '
            'bank and show them here that you did.',
    },
    colors: c,
    action: pay == null
        ? null
        : PayShopButton(
            key: const ValueKey('dinein-pay-shop'),
            kind: pay.$1,
            id: pay.$2,
            label: 'Pay by MoMo or bank',
            colors: c,
            onBack: _refresh,
          ),
  );

  // ── Shared table bill ─────────────────────────────────────────────────────

  Widget _sharedScaffold(DineInTab tab, TableBill table) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final tableLabel = table.tableLabel ?? tab.tableLabel;
    return Scaffold(
      key: const Key('dinein-shared-bill'),
      backgroundColor: homeLowerFill(dark, theme.cardVariant),
      appBar: AppBar(
        backgroundColor: homePanelFill(dark),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(HugeIconsStroke.cancel01, color: panel.textSecondary),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              table.businessName ?? tab.businessName,
              style: TextStyle(
                color: panel.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (tableLabel != null && tableLabel.isNotEmpty)
              Text(
                tableLabel,
                style: TextStyle(
                  color: panel.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: panel.softSurface,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  switch (table.status) {
                    'OPEN' => tab.isRoomBill ? 'Open' : 'Eating',
                    'FINALIZED' =>
                      (table.bill?.isPaid ?? false) ? 'Paid' : 'Bill ready',
                    'CLOSED' => 'Paid',
                    _ => table.status,
                  },
                  style: TextStyle(
                    color: panel.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => _refresh(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ToneTide(
                    upper: homePanelFill(dark),
                    lower: homeLowerFill(dark, theme.cardVariant),
                    fromTop: 0,
                    anchor: true,
                  ),
                  TableBillView(
                    bill: table,
                    roomBill: tab.isRoomBill,
                    colors: lower,
                    onRemoveGuest: _removeGuest,
                    onOpenReceipt: (id) => _openReceipt(id, table.viewerId),
                    onLineTap: (line) => _changeLine(table, line),
                    onChangeSplit: () => _split(table),
                    kitchenByLine: {
                      for (final item in tab.items) item.id: item.kitchenState,
                    },
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            decoration: BoxDecoration(
              color: homePanelFill(dark),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: SafeArea(
              top: false,
              child: _sharedActions(tab, table, panel),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sharedActions(DineInTab tab, TableBill table, AzamanColors c) {
    final bill = table.bill;
    final mine = table.myShare;
    final hasMenu = tab.businessBizId != null && tab.businessBizId!.isNotEmpty;
    Widget note(String text, {Key? key, Color? ink}) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: ink ?? c.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    Widget secondary(
      String label,
      IconData icon,
      VoidCallback? onTap,
      Key key,
    ) => Expanded(
      child: OutlinedButton.icon(
        key: key,
        style: billSecondaryButton(context, c),
        onPressed: onTap,
        icon: Icon(icon, size: 17),
        label: Text(label),
      ),
    );

    if (table.status == 'OPEN') {
      final directRoom = tab.isRoomBill && ref.watch(payDirectOnlyProvider);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (hasMenu) ...[
                secondary(
                  'Menu',
                  HugeIconsStroke.menuRestaurant,
                  _browseMenu,
                  const ValueKey('dinein-browse-menu'),
                ),
                const SizedBox(width: 8),
              ],
              if (directRoom)
                const Expanded(child: Text('Review at the front desk'))
              else if (tab.billRequestedAt == null)
                secondary(
                  'Request bill',
                  HugeIconsStroke.invoice01,
                  _requestBill,
                  const ValueKey('dinein-request-bill'),
                )
              else
                Expanded(
                  child: Container(
                    key: const ValueKey('dinein-bill-requested'),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: c.softSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'Bill on its way',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                'Running total',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
              const Spacer(),
              Text(
                ghs(table.totalGhs),
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (bill?.isPaid == true || table.status == 'CLOSED') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          note('The bill is settled. Thank you.', ink: c.success),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: billPrimaryButton(context, c),
              onPressed: () => context.pop(),
              child: const Text('Done'),
            ),
          ),
        ],
      );
    }

    if (!table.billReady) return const SizedBox.shrink();

    if (ref.watch(payDirectOnlyProvider)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                mine == null ? 'Bill total' : 'Your part',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
              const Spacer(),
              Text(
                ghs(mine == null ? table.totalGhs : mine.amountGhs),
                key: const ValueKey('dinein-my-part'),
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (mine?.isPaid ?? false)
            note(
              tab.isRoomBill
                  ? 'Your part is paid. ${ghs(table.restGhs)} left on the room bill.'
                  : 'Your part is paid. ${ghs(table.restGhs)} left on the table.',
              key: const ValueKey('dinein-my-part-paid'),
              ink: c.success,
            )
          else if (tab.isRoomBill && table.isHost && bill == null)
            _payAtTable(
              c,
              room: true,
              pay: tab.isGhs ? (BillKind.table, widget.tabId) : null,
            )
          else if (tab.isRoomBill &&
              (mine == null ||
                  mine.id.trim().isEmpty ||
                  mine.status != 'UNPAID' ||
                  bill?.status != 'OPEN'))
            note('Check with the front desk before paying.')
          else
            // A part of a shared bill is paid as that part. A bill nobody
            // shares yet has no part of its own: it is paid whole.
            _payAtTable(
              c,
              room: tab.isRoomBill,
              pay: mine == null || !tab.isGhs
                  ? null
                  : mine.id.isEmpty
                  ? (BillKind.table, widget.tabId)
                  : (BillKind.tableShare, mine.id),
            ),
        ],
      );
    }

    // The bill is ready. Nobody waits for a split: each person's part is
    // what they ordered unless the host chose otherwise.
    final rest = table.restGhs;
    final restLeft = pesewas(rest) > 0;
    final onlyPart = (bill?.shares.length ?? 0) <= 1;
    final children = <Widget>[];
    Widget payRest({bool primary = false}) => SizedBox(
      width: double.infinity,
      child: primary
          ? ElevatedButton(
              key: const Key('bill-pay-rest'),
              style: billPrimaryButton(context, c),
              onPressed: () => _payRest(table),
              child: Text('Pay the rest · ${ghs(rest)}'),
            )
          : OutlinedButton.icon(
              key: const Key('bill-pay-rest'),
              style: billSecondaryButton(context, c),
              onPressed: () => _payRest(table),
              icon: const Icon(HugeIconsStroke.wallet01, size: 17),
              label: Text('Pay the rest · ${ghs(rest)}'),
            ),
    );

    if (mine != null && mine.isPaid) {
      children.add(
        note(
          mine.paidByFriend && mine.paidBy != null
              ? '${mine.paidBy!.firstName} paid your share. ${ghs(rest)} left on the table.'
              : 'You paid your share. ${ghs(rest)} left on the table.',
          ink: c.success,
        ),
      );
      children.add(
        Row(
          children: [
            if (mine.paymentId != null)
              secondary(
                'Receipt',
                HugeIconsStroke.invoice03,
                () => _openReceipt(mine.paymentId!, table.viewerId),
                const Key('bill-my-receipt'),
              ),
            if (mine.paymentId != null && table.canPayRest && restLeft)
              const SizedBox(width: 8),
            if (table.canPayRest && restLeft)
              secondary(
                'Pay the rest',
                HugeIconsStroke.wallet01,
                () => _payRest(table),
                const Key('bill-pay-rest'),
              ),
          ],
        ),
      );
      return Column(mainAxisSize: MainAxisSize.min, children: children);
    }
    if (mine == null) {
      children.add(
        note(
          'Nothing on this bill is yours to pay.',
          key: const Key('bill-nothing-mine'),
        ),
      );
      if (table.canPayRest && restLeft) children.add(payRest(primary: true));
      return Column(mainAxisSize: MainAxisSize.min, children: children);
    }

    final pendingId = mine.pendingRequestId;
    if (pendingId != null) {
      children.add(
        Row(
          children: [
            Expanded(
              child: Text(
                'Sent to ${mine.pendingPayer?.firstName ?? 'a friend'} to pay.',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              key: const Key('bill-take-back'),
              onPressed: () => _takeBack(pendingId),
              child: const Text('Take it back'),
            ),
          ],
        ),
      );
    }
    // The host's "Change split" sits on the bill card itself.
    final showRest =
        table.canPayRest &&
        !onlyPart &&
        pesewas(rest) > pesewas(mine.amountGhs);
    children.add(
      Row(
        children: [
          secondary(
            'Ask a friend',
            HugeIconsStroke.sent,
            pendingId == null ? () => _askFriend(table) : null,
            const Key('bill-ask-friend'),
          ),
          if (showRest) ...[
            const SizedBox(width: 8),
            secondary(
              'Pay the rest',
              HugeIconsStroke.wallet01,
              () => _payRest(table),
              const Key('bill-pay-rest'),
            ),
          ],
        ],
      ),
    );
    children.add(const SizedBox(height: 10));
    children.add(
      SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          key: const Key('bill-pay-mine'),
          style: billPrimaryButton(context, c),
          onPressed: () => _payMyShare(table),
          child: Text(
            onlyPart
                ? 'Pay the bill · ${ghs(mine.amountGhs)}'
                : 'Pay my share · ${ghs(mine.amountGhs)}',
          ),
        ),
      ),
    );
    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}
